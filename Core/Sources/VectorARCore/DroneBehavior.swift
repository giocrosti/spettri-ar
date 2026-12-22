public enum DroneState: String, Sendable, Equatable {
    case spawn, patrol, search, engage, evade, reposition, reload, damaged, destroyed
}

public struct DroneDecision: Sendable, Equatable {
    public let state: DroneState
    public let wantsPath: Bool
    /// A single trigger request. The caller must still check line of sight at fire time.
    public let wantsFire: Bool
    /// Desired speed in meters per second.
    public let speed: Float
}

/// A drone's tactical state, independent of AR presentation and path selection.
public struct DroneBehavior: Sendable {
    public private(set) var state: DroneState = .spawn
    private var stateElapsed: Float = 0
    private var fireCooldown: Float = 0
    private var shotsSinceReload = 0

    public init() {}

    /// Health is the remaining fraction in 0...1. Damage and fire are event pulses.
    /// Timers stop while tracking is unsafe, and every intent is suspended.
    public mutating func update(
        deltaTime: Float, spawned: Bool, health: Float, lineOfSight: Bool,
        distanceToPlayer: Float, hasPath: Bool, wasHit: Bool, trackingSafe: Bool
    ) -> DroneDecision {
        if health.isFinite && health <= 0 { transition(to: .destroyed) }
        guard health.isFinite, trackingSafe, deltaTime.isFinite, deltaTime > 0,
              distanceToPlayer.isFinite, distanceToPlayer >= 0 else { return halted }
        if !spawned && health > 0 { self = Self(); return halted }
        guard state != .destroyed else { return halted }

        let previousState = state
        stateElapsed = min(10, stateElapsed + deltaTime)
        fireCooldown = max(0, fireCooldown - deltaTime)

        if wasHit {
            transition(to: .damaged)
            stateElapsed = 0
        } else if state == .damaged {
            if stateElapsed >= 0.25 { transition(to: .evade) }
        } else if state == .evade && stateElapsed < 1 {
            // Commit briefly to the evasive route to avoid rapid reversals.
        } else if state == .reload {
            if stateElapsed >= 1.25 {
                shotsSinceReload = 0
                transition(to: .reposition)
            }
        } else if distanceToPlayer < 1.2 || (health <= 0.35 && lineOfSight) {
            transition(to: .evade)
        } else if shotsSinceReload >= 3 {
            transition(to: .reload)
        } else if state == .spawn {
            transition(to: .patrol)
        } else if state == .evade {
            transition(to: .reposition)
        } else if lineOfSight {
            transition(to: distanceToPlayer <= 4 ? .engage : .reposition)
        } else if state == .engage || state == .reposition {
            transition(to: .search)
        } else if state == .search && stateElapsed >= 3 {
            transition(to: .patrol)
        }

        var wantsFire = false
        if state == .engage && lineOfSight && fireCooldown == 0 && shotsSinceReload < 3 {
            wantsFire = true
            shotsSinceReload += 1
            fireCooldown = 0.8
        }
        let speed: Float
        switch state {
        case .spawn, .destroyed: speed = 0
        case .patrol: speed = 0.85
        case .search, .reposition: speed = 1
        case .engage: speed = 0.85
        case .evade: speed = 1.35
        case .damaged: speed = 1
        case .reload: speed = 0.85
        }
        return DroneDecision(state: state, wantsPath: speed > 0 && (!hasPath || previousState != state),
                             wantsFire: wantsFire, speed: speed)
    }

    private var halted: DroneDecision {
        DroneDecision(state: state, wantsPath: false, wantsFire: false, speed: 0)
    }

    private mutating func transition(to next: DroneState) {
        guard state != next else { return }
        state = next
        stateElapsed = 0
    }
}
