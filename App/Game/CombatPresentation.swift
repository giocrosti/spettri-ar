import RealityKit
import simd
import VectorARCore

struct DroneDamageIndicator: Identifiable, Equatable {
    let id: Int
    let x, y: Double
    let health, shield, trail: Float
    let hullDamage, shieldDamage: Int
    let critical: Bool
    let age: Float
    let showBar: Bool
}

@MainActor
final class CombatPresentation {
    private struct Hit {
        let feedback: DamageFeedback
        let time: Double
        let point: SIMD3<Float>
    }
    private var hits: [Int: Hit] = [:]
    private var falling: [Int: (drone: ActiveDrone, time: Double)] = [:]

    func record(id: Int, feedback: DamageFeedback, time: Double, point: SIMD3<Float>) {
        hits[id] = Hit(feedback: feedback, time: time, point: point)
    }

    func retire(_ drone: ActiveDrone, now: Double) {
        drone.hitbox.isEnabled = false
        drone.clearAttack()
        falling[drone.id] = (drone, now)
    }

    func advance(now: Double, dt: Float, world: any WorldQueries, tuning: GameplayTuning,
                 effects: GameEffects, audio: GameAudio) {
        for (id, item) in falling {
            let drone = item.drone

            drone.advanceDamageVisuals(deltaTime: dt, reduced: effects.reduced)
            let age = Float(now - item.time)
            let next = drone.position - SIMD3<Float>(0, 9.81 * age * dt, 0)
            if age >= tuning.fallDuration || world.blocked(from: drone.position, to: next, radius: drone.radius) {
                effects.impact(at: drone.position, destroyed: true)
                audio.play(.destroyed, at: drone.position)
                drone.remove()
                falling[id] = nil
            } else {
                drone.steering.commit(to: next, deltaTime: dt)
                drone.model.setPosition(next, relativeTo: nil)
                if !effects.reduced {
                    drone.model.orientation *= simd_quatf(angle: .pi * dt / tuning.fallDuration, axis: [1,0,0])
                }
            }
        }
        if !hits.isEmpty {
            let retention = Double(max(tuning.barDuration, tuning.damageDuration))
            for (id, hit) in hits where now - hit.time > retention { hits[id] = nil }
        }
    }

    func indicators(now: Double, view: ARView, world: any WorldQueries,
                    drones: [Int: ActiveDrone], rules: MatchRules, aimed: Int?,
                    tuning: GameplayTuning) -> [DroneDamageIndicator] {
        let size = view.bounds.size
        guard size.width > 0, size.height > 0 else { return [] }
        let transform = (world as? VirtualRoom)?.cameraMatrix ?? view.cameraTransform.matrix
        let inverse = transform.inverse
        var ids = Set(hits.keys)
        if let aimed { ids.insert(aimed) }
        return ids.sorted().compactMap { id -> DroneDamageIndicator? in
            let hit = hits[id]
            let logical = rules.drone(id: id)
            let drone = drones[id] ?? falling[id]?.drone
            guard drone?.visible != false, let center = drone?.model.position(relativeTo: nil) ?? hit?.point else { return nil }
            let c = transform.columns.3
            guard drone?.hasSight ?? world.unobstructed(from: SIMD3(c.x,c.y,c.z), to: center) else { return nil }
            let point = center + SIMD3<Float>(0, drone?.radius ?? 0, 0)
            let local = inverse * SIMD4<Float>(point, 1)
            guard local.z < 0, let pixel = view.project(point), view.bounds.contains(pixel) else { return nil }
            let age = hit.map { Float(now - $0.time) } ?? .infinity
            let total = max(1, (logical?.maxHealth ?? 0) + (logical?.maxShield ?? 0))
            let hull = (logical?.health ?? 0) / total
            let shield = (logical?.shield ?? 0) / total
            let trail = hit?.feedback.trail(age: age, delay: tuning.trailDelay) ?? hull + shield
            return DroneDamageIndicator(id: id, x: Double(pixel.x / size.width),
                y: Double(max(0, pixel.y - 16) / size.height), health: hull, shield: shield, trail: trail,
                hullDamage: hit?.feedback.hullDamage ?? 0, shieldDamage: hit?.feedback.shieldDamage ?? 0,
                critical: hit?.feedback.critical ?? false, age: age,
                showBar: logical != nil && (id == aimed || age < tuning.barDuration))
        }
    }

    func clear() {
        for item in falling.values { item.drone.remove() }
        falling.removeAll()
        hits.removeAll()
    }
}
