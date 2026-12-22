import Foundation

/// One tactical destination and, for Phantom, an optional intentional jump.
/// The caller checks world geometry before accepting a proposed move or jump.
public struct DroneTacticalIntent: Sendable, Equatable {
    public let goal: SIMD3<Float>
    public let slotChanged: Bool
    public let blinkTarget: SIMD3<Float>?
    public let recovering: Bool
}

/// Fixed-step tactical steering independent of AR presentation and collision APIs.
/// Position changes only when the caller commits a checked proposal.
public struct DroneSteering: Sendable {
    public static let slotCount = 12

    public let kind: DroneKind
    public private(set) var position: SIMD3<Float>
    public private(set) var velocity = SIMD3<Float>.zero
    public private(set) var acceleration = SIMD3<Float>.zero
    public private(set) var slot: Int?
    public private(set) var goal: SIMD3<Float>?
    public var isDodging: Bool { dodgeGoal != nil }
    public var isHolding: Bool {
        charging || attackRestRemaining > 0 || dodgeDelayRemaining > 0 || hoverRemaining > 0
    }

    public var maximumSpeed: Float {
        switch kind {
        case .scout: tuning.scoutSpeed
        case .sentinel: tuning.sentinelSpeed
        case .titan: tuning.titanSpeed
        case .phantom: tuning.phantomSpeed
        }
    }

    public var maximumAcceleration: Float {
        switch kind {
        case .scout: tuning.scoutAcceleration
        case .sentinel: tuning.sentinelAcceleration
        case .titan: tuning.titanAcceleration
        case .phantom: tuning.phantomAcceleration
        }
    }

    public var orbitLimit: Float?
    public static func attackDelay(at distance: Float) -> Double { distance < 2 ? 1.5 : 0 }

    /// Check the entire centre trajectory, including a Phantom jump chord.
    public func keepsDistance(to end: SIMD3<Float>, player: SIMD3<Float>) -> Bool {
        let start = position - player
        let travel = end - position
        let closest = min(1, max(0, -Self.dot(start, travel) / max(0.0000001, Self.dot(travel, travel))))
        if Self.length(start) < 1 { return Self.dot(start, travel) >= 0 }
        return Self.length(start + travel * closest) >= 1
    }

    public func retreat(from player: SIMD3<Float>, dt: Float) -> SIMD3<Float>? {
        let delta = position - player
        let d = Self.length(delta)
        guard d < 1 else { return nil }
        let axis = d > 0.0001 ? delta / d : SIMD3<Float>(0,0,-1)
        return position + axis * min(1 - d, maximumSpeed * dt)
    }

    private let id: Int
    private let tuning: GameplayTuning
    private let hoverPhase: Float
    private var randomState: UInt64
    private var pushVelocity = SIMD3<Float>.zero
    private var pushRemaining: Float = 0

    public mutating func queueHit(direction: SIMD3<Float>, distance: Float, duration: Float) {
        guard duration.isFinite, duration > 0 else { return }
        pushVelocity = (hitProposal(direction: direction, distance: distance) - position) / duration
        pushRemaining = duration
    }

    public mutating func hitStep(deltaTime: Float) -> SIMD3<Float>? {
        guard pushRemaining > 0, deltaTime > 0 else { return nil }
        let step = min(pushRemaining, deltaTime)
        pushRemaining -= step
        return position + pushVelocity * step
    }

    private var elapsed: Float = 0
    private var seekingSight = false
    private var slotRemaining: Float = 0
    private var lastHitAt: Float?
    private var dodgePending = false
    private var dodgeDelayRemaining: Float = 0
    private var dodgeCooldown: Float = 0
    private var dodgeGoal: SIMD3<Float>?
    private var dodgeRemaining: Float = 0
    private var blinkCooldown: Float = 0
    private var charging = false
    private var attackRestRemaining: Float = 0
    private var hoverRemaining: Float = 0
    private var hoveredSlot = false
    private var stalledTime: Float = 0
    private var recoveryGoal: SIMD3<Float>?
    private var recoveryRemaining: Float = 0

    public init(kind: DroneKind, id: Int, position: SIMD3<Float>,
                tuning: GameplayTuning = GameplayTuning()) {
        self.kind = kind
        self.id = id
        self.position = position
        self.tuning = tuning
        randomState = UInt64(truncatingIfNeeded: id) &+ 0xD1B54A32D192ED03
        hoverPhase = Float(id % 19) * 0.719
        blinkCooldown = interval(tuning.blinkMinimum, tuning.blinkMaximum)
    }

    /// Reserve a distinct sector of the player's tactical shell. The occupied
    /// set is supplied by the director and excludes this drone's current slot.
    public mutating func plan(
        deltaTime: Float, player: SIMD3<Float>, floorHeight: Float?,
        occupiedSlots: Set<Int>, aimedAt _: Bool, wasHit: Bool, difficulty _: Difficulty,
        attacking: Bool = false, lineOfSight: Bool = true
    ) -> DroneTacticalIntent {
        guard player.isFinitePoint, position.isFinitePoint,
              deltaTime.isFinite, deltaTime > 0 else {
            return DroneTacticalIntent(goal: goal ?? position, slotChanged: false,
                                       blinkTarget: nil, recovering: recoveryGoal != nil)
        }
        let dt = min(0.05, deltaTime)
        elapsed += dt
        // Choose a neighbouring sector once on losing sight. Route planning
        // and collision checks still decide how the drone can get there.
        if !lineOfSight && !seekingSight {
            slotRemaining = 0
            hoverRemaining = 0
        }
        seekingSight = !lineOfSight
        if charging && !attacking { attackRestRemaining = tuning.attackRest }
        else { attackRestRemaining = max(0, attackRestRemaining - dt) }
        charging = attacking
        if !charging && attackRestRemaining == 0 { hoverRemaining = max(0, hoverRemaining - dt) }
        dodgeDelayRemaining = max(0, dodgeDelayRemaining - dt)
        if !isHolding {
            slotRemaining -= dt
            dodgeRemaining -= dt
            recoveryRemaining -= dt
        }
        dodgeCooldown = max(0, dodgeCooldown - dt)
        blinkCooldown = max(0, blinkCooldown - dt)

        if wasHit && dodgeCooldown == 0 && !dodgePending && !isDodging {
            if let lastHitAt, elapsed - lastHitAt <= tuning.doubleHitWindow {
                self.lastHitAt = nil
                if randomUnit() < dodgeProbability {
                    dodgePending = true
                    dodgeDelayRemaining = tuning.dodgeDelay
                    hoverRemaining = 0
                }
            } else {
                lastHitAt = elapsed
            }
        }

        if let dodgeGoal, dodgeRemaining <= 0 || Self.length(dodgeGoal - position) < 0.10 {
            self.dodgeGoal = nil
        }
        if let recoveryGoal, recoveryRemaining <= 0 || Self.length(recoveryGoal - position) < 0.10 {
            self.recoveryGoal = nil
        }

        if let goal, Self.length(goal - position) > 0.28,
           Self.length(velocity) < 0.05, !isHolding {
            stalledTime += dt
        } else {
            stalledTime = 0
        }
        let needsRecovery = stalledTime >= 1.5
        if needsRecovery {
            stalledTime = 0
            dodgeGoal = nil
            recoveryGoal = position + SIMD3(0, 0.5, 0)
            recoveryRemaining = 1.2
        }

        let previousSlot = slot
        if slot == nil || (!isHolding && (needsRecovery || (slotRemaining <= 0 && !isDodging)
            || slot.map(occupiedSlots.contains) == true)) {
            let current = slot ?? Self.sector(for: position - player, fallback: id)
            let direction = seekingSight ? (id.isMultiple(of: 2) ? 1 : -1) : (randomUnit() < 0.5 ? -1 : 1)
            let steps = randomUnit() < 0.7 ? 1 : 2
            let preferred = seekingSight ? current + direction : (slot == nil ? current : current + direction * steps)
            let alternatives = [0, direction, -direction, 2 * direction, -2 * direction,
                                3 * direction, -3 * direction, 4 * direction, -4 * direction,
                                5 * direction, -5 * direction, 6]
            let available = alternatives.map { Self.wrapped(preferred + $0) }
                .filter { !occupiedSlots.contains($0) }
            slot = available.first { $0 != previousSlot } ?? available.first ?? slot
            slotRemaining = interval(tuning.slotMinimum, tuning.slotMaximum)
            hoveredSlot = false
        }
        let changedSlot = slot != previousSlot
        let sector = slot ?? Self.sector(for: position - player, fallback: id)
        let slotGoal = shellGoal(sector: sector, player: player, floorHeight: floorHeight)

        var blinkTarget: SIMD3<Float>?
        if dodgePending && !isHolding && recoveryGoal == nil {
            dodgePending = false
            dodgeCooldown = tuning.dodgeCooldown
            let radial = Self.horizontalDirection(position - player, fallback: sector)
            let side = SIMD3<Float>(-radial.z, 0, radial.x) * (randomUnit() < 0.5 ? -1 : 1)
            let distance = interval(tuning.dodgeMinimum, tuning.dodgeMaximum)
            dodgeGoal = position + side * distance
            dodgeRemaining = max(1.15, distance / maximumSpeed + 2 * maximumSpeed / maximumAcceleration)
            if kind == .phantom && blinkCooldown == 0 {
                blinkTarget = position + side * distance
                blinkCooldown = interval(tuning.blinkMinimum, tuning.blinkMaximum)
            }
        }
        if kind == .phantom, changedSlot, previousSlot != nil,
           blinkCooldown == 0, recoveryGoal == nil, !isDodging, !isHolding {
            blinkTarget = slotGoal
            blinkCooldown = interval(tuning.blinkMinimum, tuning.blinkMaximum)
        }

        if !isHolding && !hoveredSlot && recoveryGoal == nil && !isDodging && !dodgePending
            && Self.length(slotGoal - position) < 0.15 && Self.length(velocity) < 0.12 {
            hoverRemaining = interval(tuning.hoverMinimum, tuning.hoverMaximum)
            hoveredSlot = true
        }
        let hover = 0.027 * sin(elapsed * 2.7 + hoverPhase)
            + 0.011 * sin(elapsed * 4.1 + hoverPhase * 0.7)
        let target = isHolding ? position : recoveryGoal ?? dodgeGoal ?? (slotGoal + SIMD3(0, hover, 0))
        goal = target
        return DroneTacticalIntent(goal: target, slotChanged: changedSlot,
                                   blinkTarget: blinkTarget, recovering: recoveryGoal != nil)
    }

    /// Acceleration-limited arrive steering, obstacle repulsion and local
    /// separation. Avoidance is a desired corrective velocity in meters/sec.
    public func proposedPosition(
        towards target: SIMD3<Float>, deltaTime: Float, speedMultiplier: Float = 1,
        accelerationMultiplier: Float = 1, avoidance: SIMD3<Float> = .zero,
        otherDrones: [DroneObstacle] = [], attacking: Bool = false
    ) -> SIMD3<Float> {
        guard position.isFinitePoint, target.isFinitePoint, velocity.isFinitePoint,
              deltaTime.isFinite, deltaTime > 0,
              speedMultiplier.isFinite, speedMultiplier >= 0,
              accelerationMultiplier.isFinite, accelerationMultiplier > 0,
              avoidance.isFinitePoint,
              otherDrones.allSatisfy({ $0.center.isFinitePoint && $0.radius.isFinite && $0.radius > 0 })
        else { return position }
        guard !isHolding, !attacking else { return position }

        let dt = min(deltaTime, 0.05)
        let speed = maximumSpeed * speedMultiplier
        let limit = maximumAcceleration * accelerationMultiplier
        let offset = target - position
        let distance = Self.length(offset)
        // A linear arrival law with a physical braking cap avoids overshoot
        // while allowing steering to continue through intermediate targets.
        let approachSpeed = min(speed, distance * 3.2, (2 * limit * distance).squareRoot())
        var desired = distance > 0.0001 ? offset * (approachSpeed / distance) : .zero
        desired += avoidance

        let radius = kind.configuration.radius
        for obstacle in otherDrones {
            let offset = position - obstacle.center
            let distance = Self.length(offset)
            let spacing = radius + obstacle.radius + 0.45
            guard distance < spacing else { continue }
            let away = distance > 0.0001 ? offset / distance : Self.horizontalDirection(.zero, fallback: id)
            desired += away * (speed * min(1.5, (spacing - distance) / 0.45))
        }
        desired = Self.limited(desired, magnitude: speed)
        let nextVelocity = velocity + Self.limited(desired - velocity, magnitude: limit * dt)
        var displacement = nextVelocity * dt

        // Share remaining separation along the line of centers. This remains
        // safe even when the other drone also approaches during this step, and
        // allows outward movement if bodies are already touching.
        var allowedScale: Float = 1
        for obstacle in otherDrones {
            let relative = obstacle.center - position
            let distance = Self.length(relative)
            guard distance > 0.0001 else { continue }
            let approach = Self.dot(displacement, relative) / distance
            guard approach > 0 else { continue }
            let available = max(0, (distance - radius - obstacle.radius - 0.00001) * 0.5)
            allowedScale = min(allowedScale, available / approach)
        }
        displacement *= allowedScale
        let result = position + displacement
        return result.isFinitePoint ? result : position
    }

    /// Commit only the actual, geometry-checked position for this step.
    public mutating func commit(to point: SIMD3<Float>, deltaTime: Float) {
        guard point.isFinitePoint, deltaTime.isFinite, deltaTime > 0 else { return }
        let dt = min(deltaTime, 0.05)
        let nextVelocity = (point - position) / dt
        acceleration = (nextVelocity - velocity) / dt
        position = point
        velocity = nextVelocity
    }

    /// Apply a deliberate Phantom jump after collision and animation approval.
    public mutating func teleport(to point: SIMD3<Float>) {
        guard kind == .phantom, point.isFinitePoint else { return }
        position = point
        velocity = .zero
        acceleration = .zero
        dodgeGoal = nil
        recoveryGoal = nil
        stalledTime = 0
    }

    /// Try the central band at medium distance, then nearer and farther.
    /// The caller checks actual screen projection and sensor evidence.
    public static func spawnCandidates(player: SIMD3<Float>, forward: SIMD3<Float>,
                                       floorHeight: Float?, seed: Int,
                                       tuning: GameplayTuning = GameplayTuning()) -> [SIMD3<Float>] {
        guard player.isFinitePoint, forward.isFinitePoint, length(forward) > 0.0001 else { return [] }
        let axis = forward / length(forward)
        let flat = horizontalDirection(axis, fallback: seed)
        let side = SIMD3<Float>(-flat.z, 0, flat.x) * (seed.isMultiple(of: 2) ? Float(1) : -1)
        let low = tuning.spawnMinimum, high = tuning.spawnMaximum
        let mid = (low + high) / 2
        let offsets: [SIMD2<Float>] = [[0,0], [0.20,0], [-0.20,0], [0,0.13], [0,-0.13],
                                       [0.35,0.10], [-0.35,0.10], [0.35,-0.10], [-0.35,-0.10]]
        var result: [SIMD3<Float>] = []
        for distance in [mid, (low + mid) / 2, low, (mid + high) / 2, high] {
            for offset in offsets {
                let ray = axis + side * offset.x + SIMD3<Float>(0, offset.y, 0)
                let point = player + ray * (distance / length(ray))
                if let floorHeight, point.y <= floorHeight { continue }
                result.append(point)
            }
        }
        return result
    }

    private func shellGoal(sector: Int, player: SIMD3<Float>, floorHeight: Float?) -> SIMD3<Float> {
        var radius: Float
        switch kind {
        case .scout: radius = tuning.scoutOrbit
        case .sentinel: radius = tuning.sentinelOrbit
        case .titan: radius = tuning.titanOrbit
        case .phantom: radius = tuning.phantomOrbit
        }
        if let orbitLimit { radius = max(1, min(radius, orbitLimit)) }
        let angle = Float(sector) * 2 * .pi / Float(Self.slotCount)
        let radial = Self.horizontalDirection(position - player, fallback: sector)
        let bearing = atan2(radial.z, radial.x)
        // Follow a short chord around the shell even if a distant sector was
        // assigned. Long chords through the player are never tactical goals.
        let turn = atan2(sin(angle - bearing), cos(angle - bearing))
        let waypointAngle = bearing + min(.pi / 3, max(-.pi / 3, turn))
        let height = Float((sector + 2) % 4) * 0.28
        let y = floorHeight.flatMap { $0.isFinite ? $0 : nil }.map { $0 + 0.58 + height }
            ?? (player.y - 0.25 + height)
        return SIMD3(player.x + cos(waypointAngle) * radius, y, player.z + sin(waypointAngle) * radius)
    }

    private var dodgeProbability: Float {
        switch kind {
        case .scout: tuning.scoutDodge
        case .sentinel: tuning.sentinelDodge
        case .titan: tuning.titanDodge
        case .phantom: tuning.phantomDodge
        }
    }

    private mutating func interval(_ minimum: Float, _ maximum: Float) -> Float {
        minimum + randomUnit() * (maximum - minimum)
    }

    private mutating func randomUnit() -> Float {
        randomState = randomState &* 6364136223846793005 &+ 1442695040888963407
        return Float(randomState >> 40) / 16_777_216
    }

    private static func wrapped(_ slot: Int) -> Int {
        (slot % slotCount + slotCount) % slotCount
    }

    private static func sector(for offset: SIMD3<Float>, fallback: Int) -> Int {
        let horizontal = SIMD3<Float>(offset.x, 0, offset.z)
        guard length(horizontal) > 0.0001 else { return wrapped(fallback) }
        let angle = atan2(horizontal.z, horizontal.x)
        return wrapped(Int((angle / (2 * .pi) * Float(slotCount)).rounded()))
    }

    private static func horizontalDirection(_ offset: SIMD3<Float>, fallback: Int) -> SIMD3<Float> {
        let horizontal = SIMD3<Float>(offset.x, 0, offset.z)
        let distance = length(horizontal)
        if distance > 0.0001 { return horizontal / distance }
        let angle = Float(wrapped(fallback)) * 2 * .pi / Float(slotCount)
        return SIMD3(cos(angle), 0, sin(angle))
    }

    private static func dot(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> Float {
        a.x * b.x + a.y * b.y + a.z * b.z
    }

    private static func length(_ value: SIMD3<Float>) -> Float { dot(value, value).squareRoot() }

    private static func limited(_ value: SIMD3<Float>, magnitude: Float) -> SIMD3<Float> {
        let distance = length(value)
        return distance > magnitude && distance > 0 ? value * (magnitude / distance) : value
    }
}
