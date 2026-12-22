public struct MatchStatistics: Codable, Sendable, Equatable {
    public internal(set) var score = 0
    public internal(set) var shots = 0
    public internal(set) var hits = 0
    public internal(set) var kills = 0
    public internal(set) var elapsed: Float = 0
    public internal(set) var combo = 0
    public internal(set) var bestStreak = 0

    public init() {}

    public var precision: Float { shots == 0 ? 0 : Float(hits) / Float(shots) }
}

public enum MatchEndReason: String, Codable, Sendable {
    case stopped, timeExpired, defeated

    public var label: String {
        switch self {
        case .stopped: "Partita terminata"
        case .timeExpired: "Tempo scaduto"
        case .defeated: "Energia vitale esaurita"
        }
    }
}

public struct MatchResult: Codable, Sendable, Equatable {
    public let configuration: MatchConfiguration
    public let stats: MatchStatistics
    public let reason: MatchEndReason
    public let wave: Int
}

public struct MatchDrone: Sendable, Equatable {
    public let id: Int
    public let kind: DroneKind
    public let isBoss: Bool
    public let maxHealth: Float
    public let maxShield: Float
    public internal(set) var health: Float
    public internal(set) var shield: Float
    public let radius: Float
    public let speed: Float
    public let attackDamage: Float
    public let score: Int

    fileprivate init(id: Int, kind: DroneKind, isBoss: Bool, difficulty: Difficulty, wave: Int, tuning: GameplayTuning) {
        let profile = kind.configuration
        let progression = 1 + Float(min(wave - 1, 25)) * 0.06
        let bossMultiplier: Float = isBoss ? tuning[.bossStrength] : 1
        let vitals = tuning.vitals(kind)
        self.id = id
        self.kind = kind
        self.isBoss = isBoss
        maxHealth = vitals.health * difficulty.healthMultiplier * progression * bossMultiplier
        maxShield = vitals.shield * difficulty.healthMultiplier * progression * bossMultiplier
        health = maxHealth
        shield = maxShield
        radius = profile.radius
        let baseSpeed: Float = switch kind {
        case .scout: tuning.scoutSpeed
        case .sentinel: tuning.sentinelSpeed
        case .titan: tuning.titanSpeed
        case .phantom: tuning.phantomSpeed
        }
        speed = baseSpeed * tuning.flightMultiplier(difficulty: difficulty, wave: wave)
        attackDamage = profile.attackDamage * difficulty.attackMultiplier * progression * bossMultiplier
        score = isBoss ? profile.score * 3 : profile.score
    }
}

public enum ShotResolution: Sendable, Equatable {
    case hit, destroyed, blocked, miss
}

/// A confirmed impact from one ray or one blast on a target.
public struct ShotImpact: Sendable, Equatable {
    public let targetID: Int
    public let damage: Float
    public let distance: Float

    public init(targetID: Int, damage: Float, distance: Float) {
        self.targetID = targetID
        self.damage = damage
        self.distance = distance
    }
}

/// Owns the match clock, equipment, targets and progression. The AR caller is
/// responsible for placement, line of sight and confirmed impacts.
public struct MatchRules: Sendable {
    public private(set) var configuration: MatchConfiguration
    public private(set) var spec: WeaponSpec
    public var automaticReload = true
    public private(set) var burstMode = false
    public private(set) var burstRemaining = 0
    public private(set) var switchRemaining: Float = 0
    public private(set) var spare: WeaponKind?
    public private(set) var pattern = Ballistics.Pattern()
    public private(set) var shotSpread = SIMD2<Float>.zero
    public var switchProgress: Float { 1 - abs(2 * switchRemaining / tuning.swapDuration - 1) }
    private var switchPending = false
    private var spareAmmo = 0
    private var spareHeat: Float = 0
    private var spareOverheated = false
    private var reloadLength: Float = 0
    private var chambered = false
    public private(set) var stats = MatchStatistics()
    public private(set) var playerHealth: Float = 100
    public private(set) var playerShield: Float = 0
    public private(set) var ammoRemaining: Int
    public private(set) var heat: Float = 0
    public private(set) var charge: Float = 0
    public private(set) var isCharging = false
    public private(set) var isOverheated = false
    public private(set) var wave = 1
    public private(set) var intermission: Float = 0

    public enum Pickup: Int, CaseIterable, Sendable {
        case health, ammo, bonus
    }

    public mutating func collect(_ pickup: Pickup) {
        guard configuration.mode == .survival, !isFinished else { return }
        switch pickup {
        case .health: playerHealth = min(100, playerHealth + 25)
        case .ammo: applyBonus(.energyRecharge)
        case .bonus: applyBonus(.shield)
        }
    }
    public private(set) var drones: [MatchDrone] = []
    public private(set) var reloadRemaining: Float = 0
    public private(set) var cooldownRemaining: Float = 0
    public private(set) var activeBonuses: [BonusKind: Float] = [:]
    public private(set) var endReason: MatchEndReason?
    public var trainingDrone: DroneKind?
    private var nextID = 0
    private var remainingWaveKinds = MatchRules.waveKinds(for: 1)
    private var pendingReplacements: [MatchDrone] = []
    private var earnedBonuses: [BonusKind] = []
    private let tuning: GameplayTuning
    private var shotPending = false
    private var cooldownOvershoot: Float = 0

    public init(configuration: MatchConfiguration = MatchConfiguration(), tuning: GameplayTuning = GameplayTuning()) {
        let tuning = tuning.validated()
        self.tuning = tuning
        self.spec = tuning.spec(configuration.weapon)
        ammoRemaining = tuning.weapon(configuration.weapon).magazineCapacity
        var normalized = configuration
        if ![60, 120, 180].contains(normalized.timeLimit) { normalized.timeLimit = 60 }
        self.configuration = normalized
    }

    public var isFinished: Bool { endReason != nil }
    public var result: MatchResult {
        MatchResult(configuration: configuration, stats: stats, reason: endReason ?? .stopped, wave: wave)
    }

    public var remainingTime: Float? {
        guard configuration.mode == .timeAttack ||
                (configuration.mode == .training && !configuration.unlimitedTraining) else { return nil }
        return max(0, Float(configuration.timeLimit) - stats.elapsed)
    }

    public var maxActiveDrones: Int {
        switch configuration.mode {
        case .training: 1
        case .timeAttack: min(tuning.maxActiveDrones, configuration.difficulty == .easy ? 1 : 2)
        case .survival: min(tuning.maxActiveDrones, Self.waveDroneCount(for: wave), 1 + wave)
        }
    }

    public var availableBonus: BonusKind? { earnedBonuses.first }
    public var attacksDisabled: Bool {
        configuration.mode == .training || activeBonuses[.disable] != nil
    }

    public var speedMultiplier: Float {
        if activeBonuses[.disable] != nil ||
            (configuration.mode == .training && configuration.trainingTarget == .staticTarget) { return 0 }
        return activeBonuses[.slow] == nil ? 1 : 0.5
    }

    public mutating func equipSpare(_ kind: WeaponKind) {
        guard configuration.weapon.primary != kind.primary else { return }
        spare = kind
        spareAmmo = tuning.weapon(kind).magazineCapacity
    }

    public mutating func switchWeapon() {
        guard !isFinished, spare != nil, switchRemaining == 0, !shotPending else { return }
        cancelCharge()
        reloadRemaining = 0
        burstRemaining = 0
        switchRemaining = tuning.swapDuration
        switchPending = true
    }

    public mutating func toggleBurst() {
        guard spec.burst != nil, burstRemaining == 0 else { return }
        burstMode.toggle()
    }

    public var canBeginCharge: Bool {
        !isFinished && switchRemaining == 0 && !shotPending && reloadRemaining == 0 && !needsReload && configuration.weapon == .lxc && !isCharging
    }
    public var magazineCapacity: Int { tuning.weapon(configuration.weapon).magazineCapacity }
    public var weaponDamage: Float { tuning.weapon(configuration.weapon).damage }
    public var weaponEnergy: Float { min(100, 100 * Float(ammoRemaining) / Float(magazineCapacity)) }
    public var needsReload: Bool { ammoRemaining == 0 }
    public var reloadProgress: Float {
        guard reloadRemaining > 0 else { return 1 }
        return max(0, 1 - reloadRemaining / reloadLength)
    }

    public var canFire: Bool {
        weaponReady && (configuration.weapon != .lxc || charge >= 100)
    }

    private var weaponReady: Bool {
        !isFinished && switchRemaining == 0 && !shotPending && cooldownRemaining == 0 && reloadRemaining == 0 && !isOverheated &&
            !needsReload
    }

    private static func waveDroneCount(for wave: Int) -> Int { min(24, wave + 2) }

    private static func waveKinds(for wave: Int) -> [DroneKind] {
        let count = waveDroneCount(for: wave)
        let kinds = DroneKind.allCases
        let unlockedKinds = min(kinds.count, wave)
        return (0..<count).map { index in
            if wave.isMultiple(of: 5) && index == count - 1 { return .titan }
            return kinds[index % unlockedKinds]
        }
    }

    public var nextDroneKind: DroneKind? {
        guard !isFinished, intermission == 0, drones.count < maxActiveDrones else { return nil }
        if let replacement = pendingReplacements.first { return replacement.kind }
        if configuration.mode == .training, let trainingDrone { return trainingDrone }
        if configuration.mode != .survival { return DroneKind.allCases[nextID % DroneKind.allCases.count] }
        return remainingWaveKinds.first
    }

    /// Ordered placement candidates. Survival may defer the first drone in favor
    /// of an already scheduled smaller one, keeping the final boss slot intact.
    public var entryKinds: [DroneKind] {
        guard let first = nextDroneKind else { return [] }
        guard configuration.mode == .survival else { return [first] }
        var candidates = [first]
        let newKinds = remainingWaveKinds.dropLast(wave.isMultiple(of: 5) ? 1 : 0)
        for kind in pendingReplacements.map(\.kind) + newKinds {
            if kind.configuration.radius < first.configuration.radius && !candidates.contains(kind) {
                candidates.append(kind)
            }
        }
        return candidates
    }

    /// Call only after placement has been verified for the selected entry kind.
    @discardableResult
    public mutating func spawnDrone(preferred: DroneKind? = nil) -> MatchDrone? {
        let candidates = entryKinds
        guard let kind = preferred ?? candidates.first, candidates.contains(kind) else { return nil }
        let drone: MatchDrone
        if let replacement = pendingReplacements.firstIndex(where: { $0.kind == kind }) {
            drone = pendingReplacements.remove(at: replacement)
        } else {
            var boss = false
            if configuration.mode == .survival {
                guard let index = remainingWaveKinds.firstIndex(of: kind) else { return nil }
                boss = wave.isMultiple(of: 5) && remainingWaveKinds.count == 1
                remainingWaveKinds.remove(at: index)
            }
            drone = MatchDrone(id: nextID, kind: kind, isBoss: boss, difficulty: configuration.difficulty, wave: wave, tuning: tuning)
            nextID += 1
        }
        drones.append(drone)
        return drone
    }

    public func drone(id: Int) -> MatchDrone? { drones.first { $0.id == id } }

    /// The physical location became invalid. Preserve health and wave quota so
    /// the drone can be installed again at a verified location.
    public mutating func discardDrone(id: Int) {
        guard let index = drones.firstIndex(where: { $0.id == id }) else { return }
        pendingReplacements.append(drones.remove(at: index))
        pendingReplacements.sort { $0.id < $1.id }
    }

    /// A cosmetic camouflage phase. Hit validity still depends on the physics query.
    public func isCamouflaged(id: Int) -> Bool {
        guard drone(id: id)?.kind == .phantom else { return false }
        let phase = (stats.elapsed + Float(id % 5)).truncatingRemainder(dividingBy: 8)
        return phase >= 6.5
    }

    public mutating func update(deltaTime: Float, active: Bool = true) {
        guard active, !isFinished, deltaTime.isFinite, deltaTime > 0 else { return }
        let delta = min(deltaTime, remainingTime ?? deltaTime)
        stats.elapsed += delta
        pattern.update(dt: delta, spec: spec)
        switchRemaining = max(0, switchRemaining - delta)
        if switchPending, switchRemaining <= tuning.swapDuration / 2, let incoming = spare {
            switchPending = false
            spare = configuration.weapon
            configuration.weapon = incoming
            spec = tuning.spec(incoming)
            (ammoRemaining, spareAmmo) = (spareAmmo, ammoRemaining)
            (heat, spareHeat) = (spareHeat, heat)
            (isOverheated, spareOverheated) = (spareOverheated, isOverheated)
            pattern = .init()
            cooldownRemaining = 0
            cooldownOvershoot = 0
            if needsReload && automaticReload { startReload() }
        }
        intermission = max(0, intermission - delta)
        if cooldownRemaining > 0 {
            let next = cooldownRemaining - delta
            cooldownRemaining = next > 0.000001 ? next : 0
            cooldownOvershoot = min(1.0 / 60, max(0, -next))
        } else {
            cooldownOvershoot = 0
        }
        let weapon = spec
        heat = max(0, heat - weapon.heatRecoveryPerSecond * delta)
        if heat <= 35 { isOverheated = false }
        if reloadRemaining > 0 {
            let next = reloadRemaining - delta
            reloadRemaining = next > 0.000001 ? next : 0
            if reloadRemaining == 0 { ammoRemaining = magazineCapacity + (chambered ? 1 : 0) }
        }
        if isCharging {
            charge = min(100, charge + (delta / weapon.chargeDuration) * 100)
            if charge >= 99.999 { charge = 100 }
        }
        for (bonus, remaining) in activeBonuses {
            if remaining <= delta {
                activeBonuses.removeValue(forKey: bonus)
                if bonus == .shield { playerShield = 0 }
            } else {
                activeBonuses[bonus] = remaining - delta
            }
        }
        if remainingTime == 0 { finish(reason: .timeExpired) }
    }

    public mutating func beginCharge() {
        guard canBeginCharge else { return }
        isCharging = true
        charge = 0
    }

    public mutating func cancelCharge() {
        isCharging = false
        charge = 0
    }

    @discardableResult
    public mutating func fire(aiming: Bool = false) -> Bool {
        guard canFire else { return false }
        let weapon = spec
        shotSpread = pattern.shot(spec: spec, aiming: aiming, limit: tuning.recoilCap)
        if burstMode, case .burst(let count) = spec.burst {
            burstRemaining = burstRemaining == 0 ? count - 1 : burstRemaining - 1
        }
        shotPending = true
        stats.shots += 1
        ammoRemaining -= 1
        let period = 1 / tuning.weapon(configuration.weapon).shotsPerSecond
        // Carry the fractional frame from an automatic cooldown into the next
        // one. Waiting at least one extra step clears this carry in update().
        cooldownRemaining = period - (spec.mode == .auto ? cooldownOvershoot : 0)
        cooldownOvershoot = 0
        heat = min(100, heat + weapon.heatPerShot)
        if heat >= 100 { isOverheated = true }
        cancelCharge()
        if needsReload {
            burstRemaining = 0
            if automaticReload { startReload() }
        }
        return true
    }

    public mutating func cancelShot() {
        guard shotPending else { return }
        shotPending = false
        stats.shots -= 1
    }

    @discardableResult
    public mutating func resolveShot(_ result: ShotResult, targetID: Int? = nil, distance: Float? = nil) -> ShotResolution? {
        let impacts: [ShotImpact]
        if let targetID, let distance {
            let damage = weaponDamage * spec.damageMultiplier(at: distance)
            impacts = [ShotImpact(targetID: targetID, damage: damage, distance: distance)]
        } else {
            impacts = []
        }
        return resolveShot(result, impacts: impacts)
    }

    /// Resolve every ray or area impact of one trigger press together. Each
    /// target can receive several impacts, while accuracy and combo count once.
    @discardableResult
    public mutating func resolveShot(_ result: ShotResult, impacts: [ShotImpact]) -> ShotResolution? {
        guard shotPending, !isFinished else { return nil }
        shotPending = false
        guard result == .hit else {
            stats.combo = 0
            return result == .blocked ? .blocked : .miss
        }
        let weapon = spec
        let validImpacts = impacts.filter { impact in
            impact.damage.isFinite && impact.damage > 0 && impact.distance.isFinite && impact.distance >= 0 &&
                impact.distance <= weapon.range && drones.contains { $0.id == impact.targetID }
        }
        guard !validImpacts.isEmpty else {
            stats.combo = 0
            return .miss
        }
        stats.hits += 1
        stats.combo += 1
        stats.bestStreak = max(stats.bestStreak, stats.combo)
        let comboBonus = configuration.mode == .timeAttack ? min(10, stats.combo - 1) * 5 : 0
        let multiplier = activeBonuses[.scoreMultiplier] == nil ? 1 : 2
        stats.score += (10 + comboBonus) * multiplier

        var destroyed = false
        for impact in validImpacts {
            guard let index = drones.firstIndex(where: { $0.id == impact.targetID }) else { continue }
            let absorbed = min(drones[index].shield, impact.damage * spec.shieldMultiplier)
            drones[index].shield -= absorbed
            drones[index].health = max(0, drones[index].health - (impact.damage - absorbed / spec.shieldMultiplier))
            if drones[index].health > 0 { continue }

            destroyed = true
            let killed = drones.remove(at: index)
            stats.kills += 1
            stats.score += killed.score * multiplier
            if stats.kills.isMultiple(of: 3) {
                let bonuses = BonusKind.allCases
                earnedBonuses.append(bonuses[(stats.kills / 3 - 1) % bonuses.count])
            }
        }
        if configuration.mode == .survival && remainingWaveKinds.isEmpty &&
            drones.isEmpty && pendingReplacements.isEmpty {
            intermission = 4.5
            wave += 1
            remainingWaveKinds = Self.waveKinds(for: wave)
        }
        return destroyed ? .destroyed : .hit
    }

    public mutating func reload() {
        guard !isFinished, switchRemaining == 0, reloadRemaining == 0,
              ammoRemaining < magazineCapacity + (spec.chamber ? 1 : 0) else { return }
        startReload()
    }

    private mutating func startReload() {
        cancelCharge()
        burstRemaining = 0
        chambered = ammoRemaining > 0 && spec.chamber
        reloadLength = ammoRemaining > 0 ? spec.tacticalReload : spec.reloadDuration
        reloadRemaining = reloadLength
    }

    @discardableResult
    public mutating func receiveAttack(from id: Int) -> Bool {
        guard !isFinished, !attacksDisabled, let drone = drone(id: id) else { return false }
        return applyProjectileDamage(drone.attackDamage)
    }

    /// The caller checks attacksDisabled at launch. A confirmed impact uses
    /// launch damage even if the source was disabled or destroyed in flight.
    @discardableResult
    public mutating func applyProjectileDamage(_ damage: Float) -> Bool {
        guard !isFinished, configuration.mode != .training, damage.isFinite, damage > 0 else { return false }
        let absorbed = min(playerShield, damage)
        playerShield -= absorbed
        playerHealth = max(0, playerHealth - (damage - absorbed))
        if playerHealth == 0 { finish(reason: .defeated) }
        return true
    }

    @discardableResult
    public mutating func activateBonus() -> Bool {
        guard !isFinished, let bonus = availableBonus else { return false }
        earnedBonuses.removeFirst()
        applyBonus(bonus)
        return true
    }

    public mutating func applyBonus(_ bonus: BonusKind) {
        guard !isFinished else { return }
        switch bonus {
        case .shield:
            playerShield = 100
        case .energyRecharge:
            ammoRemaining = magazineCapacity
            reloadRemaining = 0
            heat = 0
            isOverheated = false
        case .slow, .disable, .scoreMultiplier: break
        }
        if bonus.duration > 0 { activeBonuses[bonus] = bonus.duration }
    }

    public mutating func finish(reason: MatchEndReason = .stopped) {
        guard !isFinished else { return }
        cancelCharge()
        cancelShot()
        endReason = reason
    }
}
