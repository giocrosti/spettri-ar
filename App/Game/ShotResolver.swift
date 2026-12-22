import RealityKit
import simd
import VectorARCore

/// Adapts scene queries to the ballistics rules shared with the reticle.
@MainActor
struct ShotResolver {
    struct RayImpact {
        let direction: SIMD3<Float>
        let endpoint: SIMD3<Float>
        let contact: Ballistics.Contact

        var result: ShotResult {
            contact.targetID != nil ? .hit : contact.distance != nil ? .blocked : .miss
        }
    }

    struct Resolution {
        let rays: [RayImpact]
        let impacts: [ShotImpact]
        let probe: GameplayMetrics.ShotProbe

        var result: ShotResult {
            if !impacts.isEmpty { return .hit }
            return rays.contains { $0.result == .blocked } ? .blocked : .miss
        }
    }

    private let scene: RealityKit.Scene
    private let world: any WorldQueries
    private let tuning: GameplayTuning
    private let targets: [Ballistics.Target]
    private let targetIDs: [Entity.ID: Int]
    private let bullet: ShapeResource
    private static var cachedBullet: (radius: Float, shape: ShapeResource)?

    init(view: ARView, world: any WorldQueries, drones: [ActiveDrone], tuning: GameplayTuning) {
        scene = view.scene
        self.world = world
        self.tuning = tuning
        targets = drones.map {
            Ballistics.Target(id: $0.id, center: $0.hitbox.position(relativeTo: nil),
                              radius: $0.radius, visible: $0.visible)
        }
        targetIDs = Dictionary(uniqueKeysWithValues: drones.map { ($0.hitbox.id, $0.id) })
        if let cached = Self.cachedBullet, cached.radius == tuning.bulletRadius {
            bullet = cached.shape
        } else {
            let shape = ShapeResource.generateSphere(radius: tuning.bulletRadius)
            Self.cachedBullet = (tuning.bulletRadius, shape)
            bullet = shape
        }
    }

    func contact(origin: SIMD3<Float>, direction: SIMD3<Float>, range: Float,
                 probe: inout GameplayMetrics.ShotProbe, excluding: Set<Int> = []) -> Ballistics.Contact {
        let surface = world.cameraSurface(origin: origin, direction: direction, length: range)
        let identity = simd_quatf(angle: 0, axis: [0, 1, 0])
        let hits = scene.convexCast(convexShape: bullet, fromPosition: origin, fromOrientation: identity,
            toPosition: origin + direction * range, toOrientation: identity, query: .all,
            mask: ActiveDrone.targetGroup, relativeTo: nil)
        var distances: [Int: Float] = [:]
        for hit in hits {
            guard let id = targetIDs[hit.entity.id], hit.distance.isFinite, hit.distance >= 0 else { continue }
            distances[id] = min(distances[id] ?? .infinity, hit.distance)
        }
        return Ballistics.contact(origin: origin, direction: direction, range: range,
            targets: excluding.isEmpty ? targets : targets.filter { !excluding.contains($0.id) }, castDistances: distances, surface: surface, tuning: tuning, solidCover: true, probe: &probe)
    }

    func aimDirection(origin: SIMD3<Float>, forward: SIMD3<Float>, weapon: WeaponKind,
                      aiming: Bool) -> SIMD3<Float> {
        guard tuning.aimAssistDegrees > 0 else { return forward }
        var probe = GameplayMetrics.ShotProbe()
        let range = tuning.spec(weapon).range
        if contact(origin: origin, direction: forward, range: range, probe: &probe).targetID != nil {
            return forward
        }
        var best = Float.infinity
        var direction = forward
        for target in targets where target.visible {
            let offset = target.center - origin
            guard simd_length(offset) <= range,
                  let angle = Ballistics.assistAngle(to: offset, forward: forward,
                    tuning: tuning, weapon: weapon, aiming: aiming), angle < best,
                  world.unobstructed(from: origin, to: target.center) else { continue }
            best = angle
            direction = simd_normalize(offset)
        }
        return direction
    }

    func resolve(origin: SIMD3<Float>, forward: SIMD3<Float>, spec: WeaponSpec,
                 aiming: Bool, right: SIMD3<Float>, up: SIMD3<Float>, spread: SIMD2<Float>) -> Resolution {
        let aim = aimDirection(origin: origin, forward: forward, weapon: spec.id, aiming: aiming)
        let direction = Ballistics.direction(aim, right: right, up: up, angles: spread)
        var rays: [RayImpact] = []
        var impacts: [ShotImpact] = []
        var probe = GameplayMetrics.ShotProbe()
        var excluded = Set<Int>()
        for _ in 0..<spec.penetration {
            let contact = self.contact(origin: origin, direction: direction, range: spec.range,
                                       probe: &probe, excluding: excluded)
            let distance = contact.distance ?? spec.range
            let end = origin + direction * distance
            rays.append(RayImpact(direction: direction, endpoint: end, contact: contact))
            guard let id = contact.targetID else { break }
            impacts.append(ShotImpact(targetID: id, damage: spec.damage * spec.damageMultiplier(at: distance),
                                      distance: distance))
            excluded.insert(id)
        }
        return Resolution(rays: rays, impacts: impacts, probe: probe)
    }
}
