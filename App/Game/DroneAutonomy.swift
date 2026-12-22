import Foundation
import simd
import VectorARCore

/// Mutable per-drone behavior and steering. The AR session validates each proposed move.
struct DroneAutonomy {
    private(set) var health: Float = 1
    private(set) var brain = DroneBehavior()
    var route: [SIMD3<Float>] = []
    var nextPlanTime = 0.0
    private(set) var hitPending = false
    private var lastUpdate = 0.0
    private var lastSeen = -Double.infinity

    var state: DroneState { brain.state }

    mutating func updateHealth(_ fraction: Float, wasHit: Bool = false) {
        health = min(1, max(0, fraction))
        hitPending = hitPending || wasHit
    }

    mutating func update(now: Double, distance: Float, lineOfSight: Bool) -> (DroneDecision, Float) {
        let delta = lastUpdate == 0 ? SimulationClock.step : min(0.05, max(0, now - lastUpdate))
        lastUpdate = now
        if lineOfSight { lastSeen = now }
        let decision = brain.update(deltaTime: Float(delta), spawned: true, health: health,
                                    lineOfSight: lineOfSight || now - lastSeen < 0.24, distanceToPlayer: distance,
                                    hasPath: !route.isEmpty, wasHit: hitPending, trackingSafe: true)
        hitPending = false
        return (decision, Float(delta))
    }
}
