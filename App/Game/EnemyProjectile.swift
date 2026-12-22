import Foundation
import RealityKit
import UIKit
import simd
import VectorARCore

enum ProjectileStepResult {
    case flying, hit, blocked, expired
}

/// A fixed-direction enemy bolt. Each frame sweeps to the nearest surface.
@MainActor
final class EnemyProjectile {
    private struct Style: Hashable {
        let kind: DroneKind
        let radius: Float
    }
    private static var pool: [Style: [(Entity, Entity)]] = [:]
    private let style: Style
    private var returned = false
    let id: Int
    let damage: Float
    let origin: SIMD3<Float>
    let anchor: AnchorEntity
    private let visual: Entity
    private let halo: Entity
    private weak var view: ARView?
    private var flight: ProjectileFlight
    private var nearMiss: SIMD3<Float>?
    private var reportedNearMiss = false
    var position: SIMD3<Float> { flight.position }
    var direction: SIMD3<Float> { flight.direction }
    var radius: Float { flight.radius }
    var remainingDistance: Float { flight.remainingDistance }

    init?(id: Int, origin: SIMD3<Float>, direction: SIMD3<Float>, speed: Float,
          maxDistance: Float, damage: Float, view: ARView, kind: DroneKind = .scout,
          radius: Float? = nil) {
        let projectileRadius = radius ?? (kind == .titan ? 0.075 : 0.035)
        guard damage.isFinite, damage > 0 else { return nil }
        guard let flight = ProjectileFlight(origin: origin, direction: direction, speed: speed,
                                           maxDistance: maxDistance, radius: projectileRadius) else { return nil }
        self.id = id
        self.damage = damage
        self.origin = origin
        self.view = view
        self.flight = flight
        anchor = AnchorEntity(world: origin)
        let key = Style(kind: kind, radius: projectileRadius)
        style = key
        if let pair = Self.pool[key]?.popLast() {
            visual = pair.0
            halo = pair.1
        } else {
            visual = Self.makeVisual(radius: projectileRadius, kind: kind)
            halo = Self.makeHalo(radius: projectileRadius, kind: kind)
        }
        visual.orientation = simd_quatf(from: SIMD3(0, 0, -1), to: flight.direction)
        anchor.addChild(visual)
        anchor.addChild(halo)
        view.scene.addAnchor(anchor)
        updateVisual()
    }

    func step(deltaTime: Float, playerFrom: SIMD3<Float>, playerTo: SIMD3<Float>, world: any WorldQueries) -> ProjectileStepResult {
        let start = position
        guard let proposed = flight.nextPosition(deltaTime: deltaTime) else { return .expired }
        let length = simd_distance(start, proposed)
        guard length > 0.000001 else { return .expired }
        // A reconstruction triangle can face the camera only. Test the
        // reverse segment as well when the forward cast missed it.
        var wall: Float? = world.raycast(origin: start, direction: direction, length: length)
            .flatMap { $0.isFinite && $0 >= 0 && $0 <= length ? $0 : nil }
        if wall == nil, let reverse = world.raycast(origin: proposed, direction: -direction, length: length),
           reverse >= 0, reverse <= length { wall = length - reverse }
        if let grid = (world as? ARWorldQueries)?.observations,
           !grid.hasNoKnownBarrier(from: start, to: proposed) { return .blocked }
        if let depth = (world as? ARWorldQueries)?.depth {
            let behind = depth.hides(start, margin: 0)
            anchor.isEnabled = !behind
            if behind && !depth.hides(proposed, margin: radius) { return .blocked }
        } else { anchor.isEnabled = true }
        if wall == 0 { return .blocked }
        let fraction = min(1, (wall ?? length) / length)
        let next = start + (proposed - start) * fraction
        let durationFraction = min(1, length / (flight.speed * deltaTime))
        let playerEnd = playerFrom + (playerTo - playerFrom) * (fraction * durationFraction)
        if let contact = PlayerCapsule.contactFraction(from: start, to: next, projectileRadius: radius,
            playerFrom: playerFrom, playerTo: playerEnd), wall == nil || contact < 0.999999 {
            // A capsule may protrude through a thin wall. Verify the last
            // stretch to the camera before applying any damage.
            let eye = (world as? ARWorldQueries)?.cameraPosition ?? playerTo
            guard world.unobstructed(from: eye, to: start) else { return .blocked }
            let point = start + (next - start) * contact
            if point != start { _ = flight.advance(to: point) }
            updateVisual()
            return .hit
        }
        if !reportedNearMiss, let closest = PlayerCapsule.closestApproach(from: start, to: next,
            projectileRadius: radius, playerFrom: playerFrom, playerTo: playerEnd),
            closest.clearance > 0, closest.clearance <= 0.45, closest.fraction < 0.999999 {
            reportedNearMiss = true
            nearMiss = start + (next - start) * closest.fraction
        }
        if next != start { guard flight.advance(to: next) else { return .blocked } }
        updateVisual()
        if wall != nil { return .blocked }
        return flight.isFinished ? .expired : .flying
    }

    /// Once per flight, after the projectile has passed the closest point.
    func takeNearMiss() -> SIMD3<Float>? {
        defer { nearMiss = nil }
        return nearMiss
    }

    func remove() {
        guard !returned else { return }
        returned = true
        anchor.removeFromParent()
        visual.removeFromParent()
        halo.removeFromParent()
        if Self.pool[style, default: []].count < 12 {
            Self.pool[style, default: []].append((visual, halo))
        }
    }

    private func updateVisual() {
        visual.setPosition(position, relativeTo: nil)
        halo.setPosition(position, relativeTo: nil)
        guard let view else { return }
        let facing = view.cameraTransform.translation - position
        guard simd_length_squared(facing) > 0.000001 else { return }
        // A flattened glow always presents its broad surface to the camera,
        // including a bolt coming straight down the view axis.
        halo.setOrientation(simd_quatf(from: SIMD3<Float>(0, 0, 1), to: simd_normalize(facing)), relativeTo: nil)
    }

    private static func color(for kind: DroneKind) -> UIColor {
        switch kind {
        case .phantom: UIColor(red: 0.68, green: 0.22, blue: 1, alpha: 1)
        case .titan: UIColor(red: 1, green: 0.12, blue: 0.08, alpha: 1)
        default: UIColor(red: 1, green: 0.32, blue: 0.035, alpha: 1)
        }
    }

    private static func makeVisual(radius: Float, kind: DroneKind) -> Entity {
        let root = Entity()
        let tint = color(for: kind)
        let shell = ModelEntity(mesh: .generateSphere(radius: radius), materials: [UnlitMaterial(color: tint)])
        root.addChild(shell)
        let coreColor = kind == .phantom ? UIColor(red: 0.94, green: 0.82, blue: 1, alpha: 1)
                                        : UIColor(red: 1, green: 0.93, blue: 0.57, alpha: 1)
        let core = ModelEntity(mesh: .generateSphere(radius: radius * 0.72), materials: [UnlitMaterial(color: coreColor)])
        core.position = [0, 0, -radius * 0.48]
        root.addChild(core)
        for index in 0..<3 {
            let tailMaterialOpacity = 0.85 - Float(index) * 0.22
            var tailMaterial = UnlitMaterial(color: tint)
            tailMaterial.blending = .transparent(opacity: .init(floatLiteral: tailMaterialOpacity))
            let length = radius * (2.1 + Float(index) * 0.25)
            let tail = ModelEntity(mesh: .generateCylinder(height: length, radius: radius * (0.50 - Float(index) * 0.12)),
                                   materials: [tailMaterial])
            tail.position = [0, 0, radius * (1.45 + Float(index) * 1.65)]
            tail.orientation = simd_quatf(angle: .pi / 2, axis: [1, 0, 0])
            root.addChild(tail)
        }
        return root
    }

    private static func makeHalo(radius: Float, kind: DroneKind) -> Entity {
        let root = Entity()
        let tint = color(for: kind)
        for (size, opacity) in [(2.8 as Float, 0.19 as Float), (1.8, 0.38)] {
            var material = UnlitMaterial(color: tint)
            material.blending = .transparent(opacity: .init(floatLiteral: opacity))
            let glow = ModelEntity(mesh: .generateSphere(radius: radius), materials: [material])
            glow.scale = [size, size, 0.20]
            root.addChild(glow)
        }
        return root
    }
}
