import Foundation
import RealityKit
import UIKit
import simd
import VectorARCore

@MainActor
final class ActiveDrone {
    let id: Int
    let kind: DroneKind
    let radius: Float
    let anchor: AnchorEntity
    let model: Entity
    let hitbox = Entity()
    private let phantomOpacity: Float
    private let tuning: GameplayTuning
    static let targetGroup = CollisionGroup(rawValue: 1 << 20)
    private let hitFlash: ModelEntity
    let appearance: DroneAppearance
    private let shadow = Entity()
    private var flashRemaining: Float = 0
    private var tiltRemaining: Float = 0
    private var tiltDirection: Float = 1
    var steering: DroneSteering
    var position: SIMD3<Float> { steering.position }
    var avoidance = SIMD3<Float>.zero
    var floor: Float?
    var justBlinked = false
    var wasStopped = false
    var autonomy = DroneAutonomy()
    var isPlanning = false
    var recovery = CoverRecovery()
    var attackAllowedAt = 0.0
    var corridor = MotionCorridor()
    var nextSight = -Double.infinity
    var canAttack = false
    var nextAvoidance: Double?
    private let coverMask = DroneCoverMask()
    private(set) var visible = true
    private(set) var hasSight = true

    var nextMask = -Double.infinity
    private(set) var partialCover = false

    func updateCover(camera: SIMD3<Float>, world: any WorldQueries) {
        hasSight = world.unobstructed(from: camera, to: position)
        var exposed = hasSight
        let depth = (world as? ARWorldQueries)?.depth
        partialCover = false
        let delta = position - camera
        if (!hasSight || depth != nil) && simd_length_squared(delta) > 0.000001 {
            let side = simd_cross(delta, SIMD3<Float>(0, 1, 0))
            let right = simd_length_squared(side) > 0.000001 ? simd_normalize(side) : SIMD3<Float>(1,0,0)
            let up = simd_normalize(simd_cross(right, delta))
            for axis in [up, -up, right, -right] {
                let edge = position + axis * radius
                if hasSight {
                    if depth?.hides(edge, margin: radius) == true { partialCover = true; break }
                } else if world.unobstructed(from: camera, to: edge) {
                    exposed = true
                    partialCover = depth != nil
                    break
                }
            }
        }
        if !partialCover { coverMask.hide() }
        if visible != exposed {
            visible = exposed
            anchor.isEnabled = exposed
        }
    }

    func updateMask(depth: DepthCoverFrame?) {
        coverMask.update(depth: depth, center: position, radius: radius, parent: anchor)
    }
    var attackDeadline: Double?
    private var warningStart = 0.0
    private let warning = ModelEntity(mesh: .generateSphere(radius: 0.032), materials: [UnlitMaterial(color: .systemOrange)])

    init(logical: MatchDrone, position: SIMD3<Float>, view: ARView, tuning: GameplayTuning = GameplayTuning()) {
        id = logical.id
        kind = logical.kind
        radius = logical.radius
        phantomOpacity = tuning.phantomOpacity
        self.tuning = tuning
        steering = DroneSteering(kind: logical.kind, id: logical.id, position: position, tuning: tuning)
        anchor = AnchorEntity(world: SIMD3<Float>.zero)
        model = DroneVisual.make(logical.kind)
        appearance = DroneAppearance(model: model, radius: radius, tuning: tuning)
        var flashMaterial = UnlitMaterial(color: .white)
        flashMaterial.blending = .transparent(opacity: .init(floatLiteral: 0.55))
        hitFlash = ModelEntity(mesh: .generateSphere(radius: radius * 0.34), materials: [flashMaterial])
        model.name = "target-\(logical.id)"
        hitbox.name = "hitbox-\(logical.id)"
        hitbox.components.set(CollisionComponent(shapes: [.generateSphere(radius: radius * tuning.hitboxScale)],
            mode: .trigger, filter: CollisionFilter(group: Self.targetGroup, mask: [])))
        model.addChild(hitbox)
        hitFlash.isEnabled = false
        model.addChild(hitFlash)
        anchor.addChild(model)
        anchor.addChild(shadow)
        shadow.isEnabled = false
        for layer in 0..<3 {
            var material = UnlitMaterial(color: .black)
            material.blending = .transparent(opacity: .init(floatLiteral: 0.075))
            let disc = ModelEntity(mesh: .generateCylinder(height: 0.001, radius: radius * (1.25 - Float(layer) * 0.23)),
                                   materials: [material])
            disc.position.y = Float(layer) * 0.001
            shadow.addChild(disc)
        }
        view.scene.addAnchor(anchor)
        model.setPosition(position, relativeTo: nil)
        var halo = UnlitMaterial(color: .systemOrange)
        halo.blending = .transparent(opacity: .init(floatLiteral: 0.27))
        warning.addChild(ModelEntity(mesh: .generateSphere(radius: 0.073), materials: [halo]))
        warning.position = [0, 0, -logical.radius]
        warning.isEnabled = false
        model.addChild(warning)
        autonomy.updateHealth(logical.health / max(1, logical.maxHealth))
    }

    func flashHit(at worldPoint: SIMD3<Float>, laser: Bool, shield: Bool, brokeShield: Bool,
                  reduced: Bool, hullDamaged: Bool = false) {
        let local = model.convert(position: worldPoint, from: nil)
        if shield || brokeShield {
            appearance.shieldHit(at: worldPoint, broken: brokeShield, reduced: reduced)
            let axis = simd_length_squared(local) > 0.000001 ? simd_normalize(local) : SIMD3<Float>(0, 0, -1)
            hitFlash.position = hullDamaged ? appearance.hullHit(at: worldPoint, laser: laser) : axis * (radius * 1.07)
        } else {
            hitFlash.position = appearance.hullHit(at: worldPoint, laser: laser)
        }
        flashRemaining = tuning.flashDuration
        tiltRemaining = reduced ? 0 : tuning.tiltDuration
        tiltDirection = local.x >= 0 ? -1 : 1
        hitFlash.components.set(OpacityComponent(opacity: 1))
        hitFlash.isEnabled = true
        if !reduced {
            let flare = ParticleVisuals.sparks(color: .white, size: radius * 0.42, speed: 0,
                                               lifetime: Double(tuning.flashDuration))
            ParticleVisuals.burst(flare, count: 1, on: hitFlash)
        } else {
            hitFlash.components.remove(ParticleEmitterComponent.self)
        }
    }

    func flashHit() {
        flashHit(at: model.position(relativeTo: nil), laser: false, shield: false, brokeShield: false, reduced: false)
    }

    func remove() { anchor.removeFromParent() }

    func beginAttack(at now: Double, duration: Double) {
        guard attackDeadline == nil else { return }
        warningStart = now
        attackDeadline = now + duration
        warning.isEnabled = true
    }

    func clearAttack() {
        attackDeadline = nil
        warning.isEnabled = false
    }

    func advanceDamageVisuals(deltaTime: Float, reduced: Bool) {
        if flashRemaining > 0 {
            flashRemaining = max(0, flashRemaining - deltaTime)
            hitFlash.components.set(OpacityComponent(opacity: flashRemaining / tuning.flashDuration))
            if flashRemaining <= 0 {
                hitFlash.isEnabled = false
                hitFlash.components.remove(ParticleEmitterComponent.self)
            }
        }
        tiltRemaining = max(0, tiltRemaining - deltaTime)
        appearance.advanceDamageVisuals(deltaTime: deltaTime, reduced: reduced)
    }

    func renderFrame(deltaTime: Float, camera: SIMD3<Float>, elapsed: Float, now: Double, detailed: Bool, reduced: Bool) {
        advanceDamageVisuals(deltaTime: deltaTime, reduced: reduced)
        let previous = position - steering.velocity * deltaTime
        orient(toward: camera, previous: previous, deltaTime: deltaTime, elapsed: elapsed, reduced: reduced)
        appearance.update(elapsed: elapsed, deltaTime: deltaTime, distance: simd_distance(camera, position),
                          health: autonomy.health, detailed: detailed, reduced: reduced)
        if kind == .phantom && camouflaged {
            let flicker: Float = reduced ? 1 : 0.8 + 0.2 * sin(elapsed * 31 + Float(id))
            model.components.set(OpacityComponent(opacity: phantomOpacity * flicker))
        }
        if let floor, visible, floor < position.y {
            shadow.isEnabled = true
            shadow.position = [position.x, floor + 0.008, position.z]
            shadow.scale = SIMD3(repeating: min(1.5, 0.8 + (position.y - floor) * 0.22))
        } else { shadow.isEnabled = false }
        if let deadline = attackDeadline {
            let progress = Float(min(1, max(0, (now - warningStart) / max(0.01, deadline - warningStart))))
            warning.scale = SIMD3(repeating: (reduced ? 1 : 0.9 + progress * 0.9))
        }
    }

    private var camouflaged = false

    func updateVisibility(camouflaged: Bool) {
        guard self.camouflaged != camouflaged else { return }
        self.camouflaged = camouflaged
        model.components.set(OpacityComponent(opacity: camouflaged ? phantomOpacity : 1))
    }

    func orient(toward camera: SIMD3<Float>, previous: SIMD3<Float>, deltaTime: Float,
                elapsed: Float = 0, reduced: Bool = false) {
        model.setPosition(position, relativeTo: nil)
        let velocity = (position - previous) / max(1.0 / 240, deltaTime)
        let horizontalTravel = SIMD3<Float>(velocity.x, 0, velocity.z)
        let cameraFacing = SIMD3<Float>(camera.x - position.x, 0, camera.z - position.z)
        let followingRoute = attackDeadline == nil && [.patrol, .search].contains(autonomy.state)
        let facing = followingRoute && simd_length_squared(horizontalTravel) > 0.04 ? horizontalTravel : cameraFacing
        guard simd_length_squared(facing) > 0.001 else { return }
        let axis = simd_normalize(facing)
        let yaw = atan2(-axis.x, -axis.z)
        let sideways = SIMD3<Float>(-axis.z, 0, axis.x)
        let tilt = tiltRemaining / tuning.tiltDuration
        let impactRoll = tiltDirection * 0.24 * tilt * cos((1 - tilt) * 3 * .pi)
        let unstableRoll: Float = appearance.isRotorDetached && !reduced ? sin(elapsed * 12) * 0.13 : 0
        let unstablePitch: Float = appearance.isRotorDetached && !reduced ? cos(elapsed * 9) * 0.08 : 0
        let roll = max(-0.38, min(0.38, -simd_dot(steering.acceleration, sideways) * 0.065 + impactRoll + unstableRoll))
        let pitch = max(-0.26, min(0.26, -simd_dot(horizontalTravel, axis) * 0.22 + velocity.y * 0.10 + unstablePitch))
        let desired = simd_quatf(angle: yaw, axis: SIMD3(0, 1, 0)) *
            simd_quatf(angle: pitch, axis: SIMD3(1, 0, 0)) * simd_quatf(angle: roll, axis: SIMD3(0, 0, 1))
        model.orientation = simd_slerp(model.orientation, desired, 1 - exp(-deltaTime * 6))
    }

    var label: String {
        switch autonomy.state {
        case .spawn: "Generazione"
        case .patrol: "Pattuglia"
        case .search: "Ricerca"
        case .engage: "Attacco"
        case .evade: "Evasione"
        case .reposition: "Riposizionamento"
        case .reload: "Ricarica"
        case .damaged: "Danneggiato"
        case .destroyed: "Distrutto"
        }
    }
}
