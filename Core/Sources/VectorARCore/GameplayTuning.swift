/// Adjustable gameplay parameters, independent of persistence and rendering.
public struct WeaponTuning: Codable, Sendable, Equatable {
    public static let damageRange: ClosedRange<Float> = 1...200
    public static let fireRateRange: ClosedRange<Float> = 0.5...20
    public static let magazineRange: ClosedRange<Int> = 1...80

    public var damage: Float
    public var shotsPerSecond: Float
    public var magazineCapacity: Int

    public init(damage: Float, shotsPerSecond: Float, magazineCapacity: Int) {
        self.damage = damage
        self.shotsPerSecond = shotsPerSecond
        self.magazineCapacity = magazineCapacity
    }

    fileprivate func validated(fallback: Self) -> Self {
        Self(damage: bounded(damage, Self.damageRange, fallback: fallback.damage),
             shotsPerSecond: bounded(shotsPerSecond, Self.fireRateRange, fallback: fallback.shotsPerSecond),
             magazineCapacity: min(Self.magazineRange.upperBound, max(Self.magazineRange.lowerBound, magazineCapacity)))
    }
}

public struct GameplayTuning: Codable, Sendable, Equatable {
    public static let movementMultiplierRange: ClosedRange<Float> = 0.25...3
    public static let enemyFireRateRange: ClosedRange<Float> = 0.25...3
    public static let projectileSpeedRange: ClosedRange<Float> = 0.25...3
    public static let enemyAimErrorRange: ClosedRange<Float> = 0...12
    public static let aimAssistRange: ClosedRange<Float> = 0...12
    public static let activeDronesRange: ClosedRange<Int> = 1...4

    public var droneSpeedMultiplier: Float = 1
    public var droneAccelerationMultiplier: Float = 1
    public var enemyFireRateMultiplier: Float = 1
    public var enemyProjectileSpeedMultiplier: Float = 1
    /// Angular error in degrees at normal difficulty.
    public var enemyAimErrorDegrees: Float = 2.5
    public var maxSimultaneousAttackers: Int = 2
    public var aimAssistDegrees: Float = 6
    private var controls: [String: Float]?

    public subscript(_ key: TuningControl) -> Float {
        get {
            let spec = key.spec
            return bounded(controls?[key.rawValue] ?? spec.initial, spec.range, fallback: spec.initial)
        }
        set {
            if controls == nil { controls = [:] }
            controls?[key.rawValue] = bounded(newValue, key.spec.range, fallback: key.spec.initial)
        }
    }
    public var maxActiveDrones: Int = 4

    private var weapons: [String: WeaponTuning] = [:]
    private var adjustments: [String: [String: Float]]?

    public var hitboxScale: Float { get { self[.hitboxScale] } set { self[.hitboxScale] = newValue } }
    public var meshTolerance: Float { get { self[.meshTolerance] } set { self[.meshTolerance] = newValue } }
    public var bulletRadius: Float { get { self[.bulletRadius] } set { self[.bulletRadius] = newValue } }
    public var assistRange: Float { get { self[.assistRange] } set { self[.assistRange] = newValue } }
    public var adsAssistMultiplier: Float { get { self[.adsAssistMultiplier] } set { self[.adsAssistMultiplier] = newValue } }
    public var autoAssistMultiplier: Float { get { self[.autoAssistMultiplier] } set { self[.autoAssistMultiplier] = newValue } }
    public var phantomOpacity: Float { get { self[.phantomOpacity] } set { self[.phantomOpacity] = newValue } }
    public var scoutSpeed: Float { get { self[.scoutSpeed] } set { self[.scoutSpeed] = newValue } }
    public var scoutAcceleration: Float { get { self[.scoutAcceleration] } set { self[.scoutAcceleration] = newValue } }
    public var scoutDodge: Float { get { self[.scoutDodge] } set { self[.scoutDodge] = newValue } }
    public var scoutOrbit: Float { get { self[.scoutOrbit] } set { self[.scoutOrbit] = newValue } }
    public var sentinelSpeed: Float { get { self[.sentinelSpeed] } set { self[.sentinelSpeed] = newValue } }
    public var sentinelAcceleration: Float { get { self[.sentinelAcceleration] } set { self[.sentinelAcceleration] = newValue } }
    public var sentinelDodge: Float { get { self[.sentinelDodge] } set { self[.sentinelDodge] = newValue } }
    public var sentinelOrbit: Float { get { self[.sentinelOrbit] } set { self[.sentinelOrbit] = newValue } }
    public var titanSpeed: Float { get { self[.titanSpeed] } set { self[.titanSpeed] = newValue } }
    public var titanAcceleration: Float { get { self[.titanAcceleration] } set { self[.titanAcceleration] = newValue } }
    public var titanDodge: Float { get { self[.titanDodge] } set { self[.titanDodge] = newValue } }
    public var titanOrbit: Float { get { self[.titanOrbit] } set { self[.titanOrbit] = newValue } }
    public var phantomSpeed: Float { get { self[.phantomSpeed] } set { self[.phantomSpeed] = newValue } }
    public var phantomAcceleration: Float { get { self[.phantomAcceleration] } set { self[.phantomAcceleration] = newValue } }
    public var phantomDodge: Float { get { self[.phantomDodge] } set { self[.phantomDodge] = newValue } }
    public var phantomOrbit: Float { get { self[.phantomOrbit] } set { self[.phantomOrbit] = newValue } }
    public var doubleHitWindow: Float { get { self[.doubleHitWindow] } set { self[.doubleHitWindow] = newValue } }
    public var dodgeDelay: Float { get { self[.dodgeDelay] } set { self[.dodgeDelay] = newValue } }
    public var dodgeCooldown: Float { get { self[.dodgeCooldown] } set { self[.dodgeCooldown] = newValue } }
    public var dodgeMinimum: Float { get { self[.dodgeMinimum] } set { self[.dodgeMinimum] = newValue } }
    public var dodgeMaximum: Float { get { self[.dodgeMaximum] } set { self[.dodgeMaximum] = newValue } }
    public var attackRest: Float { get { self[.attackRest] } set { self[.attackRest] = newValue } }
    public var slotMinimum: Float { get { self[.slotMinimum] } set { self[.slotMinimum] = newValue } }
    public var slotMaximum: Float { get { self[.slotMaximum] } set { self[.slotMaximum] = newValue } }
    public var hoverMinimum: Float { get { self[.hoverMinimum] } set { self[.hoverMinimum] = newValue } }
    public var hoverMaximum: Float { get { self[.hoverMaximum] } set { self[.hoverMaximum] = newValue } }
    public var blinkMinimum: Float { get { self[.blinkMinimum] } set { self[.blinkMinimum] = newValue } }
    public var blinkMaximum: Float { get { self[.blinkMaximum] } set { self[.blinkMaximum] = newValue } }
    public var spawnMinimum: Float { get { self[.spawnMinimum] } set { self[.spawnMinimum] = newValue } }
    public var spawnMaximum: Float { get { self[.spawnMaximum] } set { self[.spawnMaximum] = newValue } }
    public var waveSpeedGain: Float { get { self[.waveSpeedGain] } set { self[.waveSpeedGain] = newValue } }
    public var waveSpeedCap: Float { get { self[.waveSpeedCap] } set { self[.waveSpeedCap] = newValue } }
    public var easySpeed: Float { get { self[.easySpeed] } set { self[.easySpeed] = newValue } }
    public var normalSpeed: Float { get { self[.normalSpeed] } set { self[.normalSpeed] = newValue } }
    public var hardSpeed: Float { get { self[.hardSpeed] } set { self[.hardSpeed] = newValue } }
    public var expertSpeed: Float { get { self[.expertSpeed] } set { self[.expertSpeed] = newValue } }
    public func flightMultiplier(difficulty: Difficulty, wave: Int) -> Float {
        let factor: Float = switch difficulty {
        case .easy: easySpeed
        case .normal: normalSpeed
        case .hard: hardSpeed
        case .expert: expertSpeed
        }
        let growth = min(waveSpeedCap, Float(max(1, wave) - 1) * waveSpeedGain)
        return factor * (1 + growth) * droneSpeedMultiplier
    }

    public var barDuration: Float { get { self[.barDuration] } set { self[.barDuration] = newValue } }
    public var trailDelay: Float { get { self[.trailDelay] } set { self[.trailDelay] = newValue } }
    public var damageDuration: Float { get { self[.damageDuration] } set { self[.damageDuration] = newValue } }
    public var flashDuration: Float { get { self[.flashDuration] } set { self[.flashDuration] = newValue } }
    public var markerDuration: Float { get { self[.markerDuration] } set { self[.markerDuration] = newValue } }
    public var tiltDuration: Float { get { self[.tiltDuration] } set { self[.tiltDuration] = newValue } }
    public var fallDuration: Float { get { self[.fallDuration] } set { self[.fallDuration] = newValue } }
    public var scorchDuration: Float { get { self[.scorchDuration] } set { self[.scorchDuration] = newValue } }
    public var damageMarkSize: Float { get { self[.damageMarkSize] } set { self[.damageMarkSize] = newValue } }
    public var sparkHealth: Float { get { self[.sparkHealth] } set { self[.sparkHealth] = newValue } }
    public var smokeHealth: Float { get { self[.smokeHealth] } set { self[.smokeHealth] = newValue } }
    public var criticalHealth: Float { get { self[.criticalHealth] } set { self[.criticalHealth] = newValue } }
    public var minimumSparks: Float { get { self[.minimumSparks] } set { self[.minimumSparks] = newValue } }
    public var swapDuration: Float { get { self[.swapDuration] } set { self[.swapDuration] = newValue } }
    public var recoilCap: Float { get { self[.recoilCap] } set { self[.recoilCap] = newValue } }
    public init() {}

    func vitals(_ drone: DroneKind) -> (health: Float, shield: Float) {
        switch drone {
        case .scout: (self[.scoutHealth], self[.scoutShield])
        case .sentinel: (self[.sentinelHealth], self[.sentinelShield])
        case .titan: (self[.titanHealth], self[.titanShield])
        case .phantom: (self[.phantomHealth], self[.phantomShield])
        }
    }

    /// Normal difficulty, wave one, full damage and no boss multiplier.
    public func hitsToKill(_ drone: DroneKind, with weapon: WeaponKind) -> Int {
        let target = vitals(drone)
        let gun = spec(weapon)
        let effective = target.health + target.shield / gun.shieldMultiplier
        return Int((effective / max(1, gun.damage)).rounded(.up))
    }

    public func weapon(_ kind: WeaponKind) -> WeaponTuning {
        if let stored = weapons[kind.rawValue] { return stored }
        let spec = kind.configuration
        return WeaponTuning(damage: spec.damage, shotsPerSecond: spec.shotsPerSecond, magazineCapacity: spec.magazineCapacity)
    }

    public mutating func setWeapon(_ value: WeaponTuning, for kind: WeaponKind) {
        let base = kind.configuration
        let fallback = WeaponTuning(damage: base.damage, shotsPerSecond: base.shotsPerSecond, magazineCapacity: base.magazineCapacity)
        weapons[kind.rawValue] = value == fallback ? nil : value
    }

    public func spec(_ kind: WeaponKind) -> WeaponSpec {
        var spec = kind.configuration
        let config = weapon(kind)
        spec.damage = config.damage
        spec.magazineCapacity = config.magazineCapacity
        spec.rpm = config.shotsPerSecond * 60
        if let values = adjustments?[kind.rawValue] {
            for (name, value) in values {
                guard let key = WeaponControl(rawValue: name), key.applies(to: kind) else { continue }
                let control = key.spec
                spec[keyPath: control.path] = bounded(value, control.range, fallback: spec[keyPath: control.path])
            }
        }
        return spec
    }

    public mutating func adjust(_ control: WeaponControl, value: Float, for kind: WeaponKind) {
        if adjustments == nil { adjustments = [:] }
        let info = control.spec
        adjustments?[kind.rawValue, default: [:]][control.rawValue] = bounded(value, info.range, fallback: kind.configuration[keyPath: info.path])
    }

    private enum CodingKeys: String, CodingKey {
        case droneSpeedMultiplier, droneAccelerationMultiplier, enemyFireRateMultiplier, enemyProjectileSpeedMultiplier, enemyAimErrorDegrees, maxSimultaneousAttackers, aimAssistDegrees, maxActiveDrones
        case controls, weapons, adjustments
    }
    private enum Legacy: String, CodingKey, CaseIterable { case pulse, flux, nova, arc }

    public init(from decoder: Decoder) throws {
        self.init()
        let data = try decoder.container(keyedBy: CodingKeys.self)
        droneSpeedMultiplier = try data.decodeIfPresent(Float.self, forKey: .droneSpeedMultiplier) ?? droneSpeedMultiplier
        droneAccelerationMultiplier = try data.decodeIfPresent(Float.self, forKey: .droneAccelerationMultiplier) ?? droneAccelerationMultiplier
        enemyFireRateMultiplier = try data.decodeIfPresent(Float.self, forKey: .enemyFireRateMultiplier) ?? enemyFireRateMultiplier
        enemyProjectileSpeedMultiplier = try data.decodeIfPresent(Float.self, forKey: .enemyProjectileSpeedMultiplier) ?? enemyProjectileSpeedMultiplier
        enemyAimErrorDegrees = try data.decodeIfPresent(Float.self, forKey: .enemyAimErrorDegrees) ?? enemyAimErrorDegrees
        maxSimultaneousAttackers = try data.decodeIfPresent(Int.self, forKey: .maxSimultaneousAttackers) ?? maxSimultaneousAttackers
        aimAssistDegrees = try data.decodeIfPresent(Float.self, forKey: .aimAssistDegrees) ?? aimAssistDegrees
        maxActiveDrones = try data.decodeIfPresent(Int.self, forKey: .maxActiveDrones) ?? maxActiveDrones
        controls = try data.decodeIfPresent([String: Float].self, forKey: .controls)
        adjustments = try data.decodeIfPresent([String: [String: Float]].self, forKey: .adjustments)
        if let saved = try? data.nestedContainer(keyedBy: WeaponKind.self, forKey: .weapons) {
            for key in saved.allKeys {
                if let item = try? saved.decode(WeaponTuning.self, forKey: key) { setWeapon(item, for: key) }
            }
        }
        let old = try decoder.container(keyedBy: Legacy.self)
        for key in Legacy.allCases {
            guard let kind = WeaponKind.migration[key.rawValue], weapons[kind.rawValue] == nil,
                  let item = try? old.decode(WeaponTuning.self, forKey: key) else { continue }
            setWeapon(item, for: kind)
        }
    }

    /// The attack director runs at 60 Hz. Do not copy and validate every
    /// control or weapon for each step.
    func validatedEnemyFire() -> Self {
        var result = self
        let defaults = Self()
        result.enemyFireRateMultiplier = bounded(enemyFireRateMultiplier, Self.enemyFireRateRange, fallback: defaults.enemyFireRateMultiplier)
        result.enemyProjectileSpeedMultiplier = bounded(enemyProjectileSpeedMultiplier, Self.projectileSpeedRange, fallback: defaults.enemyProjectileSpeedMultiplier)
        result.enemyAimErrorDegrees = bounded(enemyAimErrorDegrees, Self.enemyAimErrorRange, fallback: defaults.enemyAimErrorDegrees)
        result.maxActiveDrones = min(Self.activeDronesRange.upperBound, max(Self.activeDronesRange.lowerBound, maxActiveDrones))
        result.maxSimultaneousAttackers = min(result.maxActiveDrones, max(1, maxSimultaneousAttackers))
        return result
    }

    /// Applies bounds before settings are persisted or used in the simulation.
    public func validated() -> Self {
        let defaults = Self()
        var result = validatedEnemyFire()
        for key in TuningControl.allCases where controls?[key.rawValue] != nil { result[key] = self[key] }
        result.droneSpeedMultiplier = bounded(droneSpeedMultiplier, Self.movementMultiplierRange, fallback: defaults.droneSpeedMultiplier)
        result.droneAccelerationMultiplier = bounded(droneAccelerationMultiplier, Self.movementMultiplierRange, fallback: defaults.droneAccelerationMultiplier)
        result.aimAssistDegrees = bounded(aimAssistDegrees, Self.aimAssistRange, fallback: defaults.aimAssistDegrees)
        for kind in WeaponKind.allCases {
            result.setWeapon(weapon(kind).validated(fallback: defaults.weapon(kind)), for: kind)
        }
        return result
    }
}

private func bounded(_ value: Float, _ range: ClosedRange<Float>, fallback: Float) -> Float {
    guard value.isFinite else { return fallback }
    return min(range.upperBound, max(range.lowerBound, value))
}
