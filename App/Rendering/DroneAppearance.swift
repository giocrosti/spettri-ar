import RealityKit
import UIKit
import simd
import VectorARCore

/// Keeps references into a single drone model so frame updates never search its hierarchy.
@MainActor
final class DroneAppearance {
    private weak var model: Entity?
    private let rotors: [Entity]
    private let details: [Entity]
    private let trails: [Entity]
    private let smoke: Entity?
    private let sparks: Entity?
    private let shield: Entity?
    private let ripple: Entity?
    private let radius: Float
    private let tuning: GameplayTuning
    private let marks: DroneDamageMarks?
    private var fragments: [ModelEntity] = []
    private var fragmentAxis = SIMD3<Float>(0, 0, 1)
    private var fragmentRemaining: Float = 0
    private let fragmentDuration: Float = 0.38
    private var detachedRotor: Entity?
    private var detachedTrail: Entity?
    var isRotorDetached: Bool { detachedRotor != nil }
    private var showingDetails = true
    private var emittingTrails = false
    private var emittingSmoke = false
    private var emittingSparks = false
    private var rippleRemaining: Float = 0
    private let rippleDuration: Float = 0.32

    init(model: Entity, radius: Float? = nil, tuning: GameplayTuning = GameplayTuning()) {
        self.model = model
        self.radius = radius ?? 0.33
        self.tuning = tuning
        rotors = model.children.filter { $0.name.hasPrefix("rotor") }
        details = model.children.filter { $0.name == "detail" }
        trails = model.children.filter { $0.name.hasPrefix("motorTrail") }
        smoke = model.findEntity(named: "damageSmoke")
        sparks = model.findEntity(named: "damageSparks")
        shield = model.findEntity(named: "shield")
        ripple = model.findEntity(named: "shieldRipple")
        if radius != nil {
            marks = DroneDamageMarks(model: model, radius: tuning.damageMarkSize, coolingDuration: tuning.scorchDuration,
                                     originalHullBounds: DroneVisual.hullBounds(for: model))
        } else {
            marks = nil
        }
        if radius != nil, shield != nil {
            let mesh = MeshResource.generateBox(size: [0.026, 0.012, 0.004], cornerRadius: 0.001)
            let material = UnlitMaterial(color: .systemTeal)
            for _ in 0..<6 {
                let fragment = ModelEntity(mesh: mesh, materials: [material])
                fragment.isEnabled = false
                model.addChild(fragment)
                fragments.append(fragment)
            }
        }
    }

    func update(elapsed: Float, deltaTime: Float, distance: Float, health: Float, detailed: Bool, reduced: Bool) {
        let close = distance < 5.5
        let fullDetail = detailed && close && !reduced
        if fullDetail != showingDetails {
            showingDetails = fullDetail
            for detail in details { detail.isEnabled = fullDetail }
        }
        animateRotors(elapsed: elapsed, active: !reduced && distance < 7)

        let trailEnabled = fullDetail
        if trailEnabled != emittingTrails {
            emittingTrails = trailEnabled
            for trail in trails where trail !== detachedTrail { setEmitter(trail, enabled: trailEnabled) }
        }
        let smokeEnabled = health.isFinite && health < tuning.smokeHealth && health > 0 && distance < 7 && !reduced
        if smokeEnabled != emittingSmoke {
            emittingSmoke = smokeEnabled
            if let smoke { setEmitter(smoke, enabled: smokeEnabled) }
        }
        let sparksEnabled = health.isFinite && health < tuning.sparkHealth && health > 0 && distance < 7 && !reduced
        if sparksEnabled != emittingSparks {
            emittingSparks = sparksEnabled
            if let sparks { setEmitter(sparks, enabled: sparksEnabled) }
        }
        if health.isFinite, health <= tuning.criticalHealth, health > 0, !isRotorDetached {
            detachRotor(reduced: reduced)
        }
    }

    func advanceDamageVisuals(deltaTime: Float, reduced: Bool) {
        marks?.update(deltaTime: deltaTime)
        updateFragments(deltaTime: deltaTime)
        if rippleRemaining > 0, let ripple {
            rippleRemaining = max(0, rippleRemaining - max(0, deltaTime))
            let progress = 1 - rippleRemaining / rippleDuration
            ripple.scale = SIMD3(repeating: reduced ? 1 : 0.38 + progress * 1.85)
            ripple.components.set(OpacityComponent(opacity: 1 - progress))
            ripple.isEnabled = rippleRemaining > 0
        }
    }

    func animateRotors(elapsed: Float, active: Bool) {
        guard active else { return }
        for (index, rotor) in rotors.enumerated() where rotor !== detachedRotor {
            rotor.orientation = simd_quatf(angle: elapsed * (index.isMultiple(of: 2) ? 52 : -52), axis: [0, 1, 0])
        }
    }

    func setShield(active: Bool) {
        if shield?.isEnabled != active { shield?.isEnabled = active }
    }

    func hullHit(at worldPoint: SIMD3<Float>, laser: Bool) -> SIMD3<Float> {
        guard let model else { return .zero }
        let local = model.convert(position: worldPoint, from: nil)
        return marks?.add(at: local, laser: laser) ?? local
    }

    func shieldHit(at worldPoint: SIMD3<Float>, broken: Bool = false, reduced: Bool = false) {
        guard let model, let ripple else { return }
        let point = model.convert(position: worldPoint, from: nil)
        let lengthSquared = simd_length_squared(point)
        guard lengthSquared.isFinite else { return }
        let outward = lengthSquared > 0.000001 ? simd_normalize(point) : SIMD3<Float>(0, 0, -1)
        ripple.position = outward * (radius * 1.07)
        ripple.orientation = simd_quatf(from: SIMD3<Float>(0, 0, 1), to: outward)
        ripple.scale = SIMD3(repeating: 0.38)
        ripple.components.set(OpacityComponent(opacity: 1))
        ripple.isEnabled = true
        rippleRemaining = rippleDuration
        if broken {
            setShield(active: false)
            if !reduced {
                fragmentAxis = outward
                fragmentRemaining = fragmentDuration
                for fragment in fragments { fragment.isEnabled = true }
                updateFragments(deltaTime: 0)
            }
        }
    }

    private func updateFragments(deltaTime: Float) {
        guard fragmentRemaining > 0 else { return }
        fragmentRemaining = max(0, fragmentRemaining - max(0, deltaTime))
        let progress = 1 - fragmentRemaining / fragmentDuration
        let orientation = simd_quatf(from: SIMD3<Float>(0, 0, 1), to: fragmentAxis)
        for (index, fragment) in fragments.enumerated() {
            let angle = Float(index) * 2 * .pi / Float(fragments.count)
            let radial = orientation.act(SIMD3<Float>(cos(angle), sin(angle), 0.35))
            fragment.position = fragmentAxis * radius + radial * (0.025 + progress * 0.22)
            fragment.orientation = orientation * simd_quatf(angle: angle + progress * 4, axis: [0, 0, 1])
            fragment.components.set(OpacityComponent(opacity: 1 - progress))
            fragment.isEnabled = fragmentRemaining > 0
        }
    }

    private func detachRotor(reduced: Bool) {
        guard let model, let rotor = rotors.last else { return }
        detachedRotor = rotor
        let suffix = rotor.name.dropFirst("rotor".count)
        detachedTrail = trails.first { $0.name == "motorTrail" + String(suffix) }
        if let detachedTrail { setEmitter(detachedTrail, enabled: false) }
        if !reduced, let anchor = model.parent {
            let debris = ModelEntity()
            let copy = rotor.clone(recursive: true)
            copy.transform = Transform()
            debris.addChild(copy)
            anchor.addChild(debris)
            debris.setPosition(rotor.position(relativeTo: nil), relativeTo: nil)
            debris.orientation = model.orientation * rotor.orientation
            let shape = ShapeResource.generateSphere(radius: radius * 0.19)
            let material = PhysicsMaterialResource.generate(friction: 0.6, restitution: 0.3)
            var body = PhysicsBodyComponent(shapes: [shape], mass: 0.025, material: material, mode: .dynamic)
            body.isContinuousCollisionDetectionEnabled = true
            let filter = CollisionFilter(group: CollisionGroup(rawValue: 1 << 21), mask: .sceneUnderstanding)
            debris.components.set(CollisionComponent(shapes: [shape], filter: filter))
            debris.physicsBody = body
            debris.physicsMotion = PhysicsMotionComponent()
            let outward = rotor.position * SIMD3<Float>(1, 0, 1)
            let direction = simd_length_squared(outward) > 0.000001 ? simd_normalize(outward) : SIMD3<Float>(1, 0, 0)
            debris.applyLinearImpulse(model.orientation.act(direction + SIMD3(0, 0.25, 0)) * 0.02, relativeTo: nil)
            debris.applyAngularImpulse([0.00002, 0.00005, 0.00003], relativeTo: nil)
            Task { @MainActor [weak debris] in
                try? await Task.sleep(for: .seconds(3))
                debris?.removeFromParent()
            }
        }
        rotor.isEnabled = false
    }

    private func setEmitter(_ entity: Entity, enabled: Bool) {
        guard var emitter = entity.components[ParticleEmitterComponent.self], emitter.isEmitting != enabled else { return }
        emitter.isEmitting = enabled
        entity.components.set(emitter)
    }
}
