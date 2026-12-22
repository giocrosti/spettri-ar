import Foundation

/// A snapshot of one potential attacker, after world line-of-sight checks.
public struct EnemyAttackInput: Sendable, Equatable {
    public let id: Int
    public let kind: DroneKind
    public let position: SIMD3<Float>
    public let radius: Float
    public let damage: Float
    public let lineOfSight: Bool
    public let visible: Bool
    public let blinked: Bool

    public init(id: Int, kind: DroneKind, position: SIMD3<Float>, radius: Float,
                damage: Float, lineOfSight: Bool, visible: Bool = true, blinked: Bool = false) {
        self.id = id
        self.kind = kind
        self.position = position
        self.radius = radius
        self.damage = damage
        self.lineOfSight = lineOfSight
        self.visible = visible
        self.blinked = blinked
    }
}

public struct EnemyProjectileIntent: Sendable, Equatable {
    public let droneID: Int
    public let origin: SIMD3<Float>
    public let direction: SIMD3<Float>
    public let speed: Float
    public let radius: Float
    public let damage: Float
    public let maxDistance: Float
}

public enum EnemyAttackEvent: Sendable, Equatable {
    case chargeStarted(id: Int, duration: Float)
    case chargeEnded(id: Int)
    case projectile(EnemyProjectileIntent)
}

/// Fixed-step scheduler with a shared attack budget. An attack retains its
/// slot through its complete charge/burst sequence.
public struct AttackDirector: Sendable {
    public static let chargeDuration: Float = 0.6

    private struct Attack: Sendable {
        var kind: DroneKind
        var cooldown: Float
        var elapsed: Float? = nil
        var nextAction = 0
        var charging = false
        var blinkPriority: Float = 0
    }

    private enum PatternAction: Sendable, Equatable {
        case charge, scout, sentinel, fan, heavy, phantom
    }

    private struct ScheduledAction: Sendable {
        let time: Float
        let action: PatternAction
    }

    private static let scoutPattern: [ScheduledAction] = [
        .init(time: 0.6, action: .scout),
        .init(time: 0.76, action: .scout),
        .init(time: 0.92, action: .scout)
    ]
    private static let sentinelPattern: [ScheduledAction] = [.init(time: 0.6, action: .sentinel)]
    private static let titanPattern: [ScheduledAction] = [
        .init(time: 0.6, action: .fan),
        .init(time: 1.0, action: .charge),
        .init(time: 1.6, action: .heavy)
    ]
    private static let phantomPattern: [ScheduledAction] = [.init(time: 0.6, action: .phantom)]

    private var attacks: [Int: Attack] = [:]
    private var randomState: UInt64
    private let seed: UInt64

    public init(seed: UInt64 = 0xA07ACDD1531) {
        self.seed = seed
        randomState = seed
    }

    public mutating func reset() { self = Self(seed: seed) }

    public func isAttacking(_ id: Int) -> Bool { attacks[id]?.elapsed != nil }
    public func isCharging(_ id: Int) -> Bool { attacks[id]?.charging == true }

    public static func maximumAttackers(difficulty: Difficulty, tuning: GameplayTuning) -> Int {
        let offset: Int
        switch difficulty {
        case .easy: offset = -1
        case .normal: offset = 0
        case .hard: offset = 1
        case .expert: offset = 2
        }
        let tuning = tuning.validatedEnemyFire()
        return min(tuning.maxActiveDrones, max(1, tuning.maxSimultaneousAttackers + offset))
    }

    public mutating func update(deltaTime: Float, playerPosition: SIMD3<Float>,
                                playerVelocity: SIMD3<Float>, drones: [EnemyAttackInput],
                                difficulty: Difficulty, tuning: GameplayTuning) -> [EnemyAttackEvent] {
        guard playerPosition.isFinitePoint, deltaTime.isFinite, deltaTime > 0 else { return [] }
        let dt = min(0.05, deltaTime)
        let tuning = tuning.validatedEnemyFire()
        let velocity = playerVelocity.isFinitePoint ? Self.limited(playerVelocity, magnitude: 6) : .zero
        let visible = drones.filter {
            $0.visible && $0.position.isFinitePoint && $0.radius.isFinite && $0.radius > 0
                && $0.damage.isFinite && $0.damage > 0
        }.sorted { $0.id < $1.id }
        let ids = Set(visible.map(\.id))
        var events: [EnemyAttackEvent] = []
        for id in attacks.keys.sorted() where !ids.contains(id) {
            if isCharging(id) { events.append(.chargeEnded(id: id)) }
            attacks.removeValue(forKey: id)
        }

        let limit = Self.maximumAttackers(difficulty: difficulty, tuning: tuning)
        let active = attacks.keys.filter { isAttacking($0) }.sorted()
        for id in active.dropFirst(limit) {
            if isCharging(id) { events.append(.chargeEnded(id: id)) }
            attacks[id]?.elapsed = nil
            attacks[id]?.charging = false
            attacks[id]?.cooldown = 1
        }

        for drone in visible {
            var attack = attacks[drone.id]
                ?? Attack(kind: drone.kind, cooldown: 0.4 + randomUnit() * 1.3)
            attack.blinkPriority = max(0, attack.blinkPriority - dt)
            if drone.kind == .phantom && drone.blinked {
                attack.blinkPriority = 1.5
                if attack.elapsed == nil { attack.cooldown = 0 }
            }

            // Cover interrupts both the telegraph and any remaining rounds.
            // Reacquiring the player always requires a new charge.
            if !drone.lineOfSight, attack.elapsed != nil {
                if attack.charging { events.append(.chargeEnded(id: drone.id)) }
                attack.elapsed = nil
                attack.charging = false
                attack.nextAction = 0
                attack.cooldown = Self.chargeDuration
            }
            if let elapsed = attack.elapsed {
                attack.elapsed = elapsed + dt
                let pattern = Self.pattern(for: attack.kind)
                while attack.nextAction < pattern.count,
                      pattern[attack.nextAction].time <= elapsed + dt + 0.00001 {
                    let action = pattern[attack.nextAction].action
                    attack.nextAction += 1
                    if action == .charge {
                        attack.charging = true
                        events.append(.chargeStarted(id: drone.id, duration: Self.chargeDuration))
                    } else {
                        if attack.charging {
                            attack.charging = false
                            events.append(.chargeEnded(id: drone.id))
                        }
                        for projectile in makeProjectiles(action: action, drone: drone, player: playerPosition,
                                                          velocity: velocity, difficulty: difficulty, tuning: tuning) {
                            events.append(.projectile(projectile))
                        }
                    }
                }
                if attack.nextAction == pattern.count {
                    attack.elapsed = nil
                    attack.cooldown = cooldown(for: attack.kind) / tuning.enemyFireRateMultiplier
                }
            } else {
                attack.cooldown -= dt
            }
            attacks[drone.id] = attack
        }

        let occupied = attacks.keys.filter { isAttacking($0) }.count
        let ready = visible.filter {
            guard let attack = attacks[$0.id], attack.elapsed == nil, attack.cooldown <= 0,
                  $0.lineOfSight else { return false }
            let distance = Self.length(playerPosition - $0.position)
            return distance >= 0.75 && distance <= 8
        }.sorted {
            let first = attacks[$0.id]!
            let second = attacks[$1.id]!
            if (first.blinkPriority > 0) != (second.blinkPriority > 0) { return first.blinkPriority > 0 }
            if first.cooldown != second.cooldown { return first.cooldown < second.cooldown }
            return $0.id < $1.id
        }
        for drone in ready.prefix(max(0, limit - occupied)) {
            attacks[drone.id]?.elapsed = 0
            attacks[drone.id]?.nextAction = 0
            attacks[drone.id]?.charging = true
            attacks[drone.id]?.blinkPriority = 0
            events.append(.chargeStarted(id: drone.id, duration: Self.chargeDuration))
        }
        return events
    }

    private static func pattern(for kind: DroneKind) -> [ScheduledAction] {
        switch kind {
        case .scout: scoutPattern
        case .sentinel: sentinelPattern
        case .titan: titanPattern
        case .phantom: phantomPattern
        }
    }

    /// The small per-projectile damage and recovery intervals target roughly
    /// half a stationary player's life in 30 seconds with three normal drones.
    private mutating func cooldown(for kind: DroneKind) -> Float {
        let baseline: Float
        switch kind {
        case .scout: baseline = 4.9
        case .sentinel: baseline = 5.8
        case .titan: baseline = 7.0
        case .phantom: baseline = 5.9
        }
        return baseline * (0.9 + randomUnit() * 0.2)
    }

    private mutating func makeProjectiles(action: PatternAction, drone: EnemyAttackInput,
                                          player: SIMD3<Float>, velocity: SIMD3<Float>,
                                          difficulty: Difficulty, tuning: GameplayTuning) -> [EnemyProjectileIntent] {
        let speed: Float
        let radius: Float
        let damageScale: Float
        let errorScale: Float
        let fan: [Float]
        switch action {
        case .charge: return []
        case .scout:
            speed = 7
            radius = 0.035
            damageScale = 0.20
            errorScale = 1
            fan = [0]
        case .sentinel:
            speed = 6
            radius = 0.05
            damageScale = 0.36
            errorScale = 0.7
            fan = [0]
        case .fan:
            speed = 4
            radius = 0.07
            damageScale = 0.13
            errorScale = 1
            fan = [-14, -7, 0, 7, 14]
        case .heavy:
            speed = 4
            radius = 0.115
            damageScale = 0.32
            errorScale = 0.75
            fan = [0]
        case .phantom:
            speed = 8
            radius = 0.04
            damageScale = 0.29
            errorScale = 1
            fan = [0]
        }
        let projectileSpeed = speed * tuning.enemyProjectileSpeedMultiplier
        let distance = Self.length(player - drone.position)
        guard distance > 0.25, projectileSpeed > 0 else { return [] }
        let lead: Float
        let errorMultiplier: Float
        switch difficulty {
        case .easy:
            lead = 0.20
            errorMultiplier = 1.6
        case .normal:
            lead = 0.58
            errorMultiplier = 1
        case .hard:
            lead = 0.82
            errorMultiplier = 0.6
        case .expert:
            lead = 0.92
            errorMultiplier = 0.45
        }
        let predicted = player + velocity * (distance / projectileSpeed * lead)
        guard let axis = Self.direction(predicted - drone.position) else { return [] }
        let error = tuning.enemyAimErrorDegrees * errorMultiplier * errorScale
        let uncertainAxis = dispersed(axis, degrees: error)
        let lateral = Self.direction(Self.cross(uncertainAxis, SIMD3(0, 1, 0))) ?? SIMD3(1, 0, 0)
        return fan.compactMap { degrees in
            let angle = degrees * .pi / 180
            guard let direction = Self.direction(uncertainAxis * cos(angle) + lateral * sin(angle)) else { return nil }
            return EnemyProjectileIntent(droneID: drone.id,
                origin: drone.position + direction * (drone.radius * 0.85),
                direction: direction, speed: projectileSpeed, radius: radius,
                damage: drone.damage * damageScale, maxDistance: min(24, max(10, distance + 6)))
        }
    }

    private mutating func dispersed(_ axis: SIMD3<Float>, degrees: Float) -> SIMD3<Float> {
        guard degrees > 0 else { return axis }
        let right = Self.direction(Self.cross(axis, SIMD3(0, 1, 0))) ?? SIMD3(1, 0, 0)
        let up = Self.cross(right, axis)
        let angle = degrees * .pi / 180 * randomUnit().squareRoot()
        let bearing = randomUnit() * 2 * .pi
        return axis * cos(angle) + (right * cos(bearing) + up * sin(bearing)) * sin(angle)
    }

    private mutating func randomUnit() -> Float {
        randomState = randomState &* 6364136223846793005 &+ 1442695040888963407
        return Float(randomState >> 40) / 16_777_216
    }

    private static func cross(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> SIMD3<Float> {
        SIMD3(a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x)
    }

    private static func length(_ value: SIMD3<Float>) -> Float {
        (value.x * value.x + value.y * value.y + value.z * value.z).squareRoot()
    }

    private static func direction(_ value: SIMD3<Float>) -> SIMD3<Float>? {
        let distance = length(value)
        return distance.isFinite && distance > 0.00001 ? value / distance : nil
    }

    private static func limited(_ value: SIMD3<Float>, magnitude: Float) -> SIMD3<Float> {
        let distance = length(value)
        return distance > magnitude ? value * (magnitude / distance) : value
    }
}
