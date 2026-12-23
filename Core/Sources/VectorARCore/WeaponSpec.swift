public enum WeaponKind: String, CaseIterable, Codable, CodingKey, Sendable {
    case p9, m45, smg9, pdw57, ar556, ak762, lx1, lxc

    public static let migration: [String: Self] = ["pulse": .lx1, "nova": .lxc, "flux": .smg9, "arc": .ak762]
    public static func saved(_ id: String) -> Self? { Self(rawValue: id) ?? migration[id] }

    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        let id = try c.decode(String.self)
        guard let value = Self.saved(id) else {
            throw DecodingError.dataCorruptedError(in: c, debugDescription: "Arma sconosciuta")
        }
        self = value
    }

    public var configuration: WeaponSpec { WeaponSpec.catalog[self]! }
    public var label: String { configuration.name }
    public var primary: Bool { configuration.category == .smg || configuration.category == .rifle }
    /// Il laser a carica resta un'arma secondaria, ma e' lungo come un fucile e si regge in due.
    public var twoHanded: Bool { primary || self == .lxc }
}

public enum WeaponCategory: String, Sendable { case pistol, smg, rifle, laser }
public enum FireMode: Sendable, Equatable { case semi, auto, burst(Int), charge }
public enum RoundType: Sendable { case hitscan, beam }

public struct WeaponSpec: Sendable, Equatable {
    public let id: WeaponKind
    public let name: String
    public let category: WeaponCategory
    public let mode: FireMode
    public let burst: FireMode?
    public let chamber: Bool
    public var rpm: Float
    public var magazineCapacity: Int
    public var tacticalReload: Float
    public var reloadDuration: Float
    public var damage: Float
    public var dispersionDegrees: Float
    public var aimedSpread: Float
    public var recoil: Float
    public var drift: Float
    public var recovery: Float
    public var growth: Float
    public var spreadCap: Float
    public var adsReduction: Float = 0.55
    public var spreadRecovery: Float = 0.4
    public var damageFalloffStart: Float
    public var range: Float
    public var minimumDamage: Float
    var penetrationCount: Float = 1
    public var penetration: Int { Int(penetrationCount.rounded()) }
    public var shieldMultiplier: Float = 1
    var tracerCount: Float
    public var tracerInterval: Int { Int(tracerCount.rounded()) }
    public var chargeDuration: Float = 0
    public var heatPerShot: Float = 0
    public var heatRecoveryPerSecond: Float = 0
    public var push: Float
    public var shotsPerSecond: Float { rpm / 60 }
    public var round: RoundType { category == .laser ? .beam : .hitscan }
    public var model: String { id.rawValue }
    public var sound: String { id.rawValue }
    public var hapticProfile: WeaponKind { id }
    public var energyCost: Float { 100 / Float(magazineCapacity) }

    public func damageMultiplier(at distance: Float) -> Float {
        guard distance.isFinite, distance >= 0, distance <= range else { return 0 }
        guard distance > damageFalloffStart else { return 1 }
        let fraction = (distance - damageFalloffStart) / max(0.001, range - damageFalloffStart)
        return 1 - fraction * (1 - min(1, minimumDamage / damage))
    }

    private init(_ id: WeaponKind, _ name: String, _ category: WeaponCategory, _ mode: FireMode,
                 _ rpm: Float, _ mag: Int, _ chamber: Bool, _ tactical: Float, _ empty: Float,
                 _ damage: Float, _ hip: Float, _ ads: Float, _ kick: Float, _ drift: Float,
                 _ recovery: Float, _ growth: Float, _ cap: Float, _ start: Float, _ end: Float,
                 _ minimum: Float, _ tracer: Int, _ push: Float) {
        self.id = id
        self.name = name
        self.category = category
        self.mode = mode
        burst = id == .ar556 ? .burst(3) : nil
        self.rpm = rpm
        magazineCapacity = mag
        self.chamber = chamber
        tacticalReload = tactical
        reloadDuration = empty
        self.damage = damage
        dispersionDegrees = hip
        aimedSpread = ads
        recoil = kick
        self.drift = drift
        self.recovery = recovery
        self.growth = growth
        spreadCap = cap
        damageFalloffStart = start
        range = end
        minimumDamage = minimum
        tracerCount = Float(tracer)
        self.push = push
        if id == .lxc { penetrationCount = 2; shieldMultiplier = 1.5; chargeDuration = 0.6 }
        if id == .lx1 { heatPerShot = 13; heatRecoveryPerSecond = 26 }
    }

    static let catalog: [WeaponKind: Self] = [
        .p9: Self(.p9,"P9 Compatta",.pistol,.semi,300,17,true,1.4,1.9,22,1.2,0.4,0.8,0.15,0.22,0.4,2,8,30,11,0,0.07),
        .m45: Self(.m45,"M45 Pesante",.pistol,.semi,210,8,true,1.6,2.1,38,1,0.3,2.3,0.36,0.46,0.6,3,9,30,20,0,0.14),
        .smg9: Self(.smg9,"SMG-9",.smg,.auto,800,30,true,2.1,2.7,13,2,0.9,0.56,0.13,0.3,0.4,3,9,32,7,3,0.06),
        .pdw57: Self(.pdw57,"PDW-57",.smg,.auto,900,50,false,2.6,3.1,11,2.2,1,0.34,0.12,0.24,0.38,3,8,30,6,4,0.05),
        .ar556: Self(.ar556,"AR-556",.rifle,.auto,800,30,true,2.3,2.9,18,1.6,0.5,0.85,0.22,0.3,0.32,2.5,15,45,11,3,0.10),
        .ak762: Self(.ak762,"AK-762",.rifle,.auto,600,30,true,2.5,3.1,24,1.8,0.6,1.45,0.62,0.38,0.5,3.5,12,40,13,3,0.13),
        .lx1: Self(.lx1,"LX-1 Laser",.laser,.semi,240,20,false,1.5,1.5,24,0,0,0,0,0.2,0,0,30,30,24,1,0.05),
        .lxc: Self(.lxc,"LX-C Laser a carica",.laser,.charge,100,6,false,1.8,1.8,90,0,0,2.8,0,0.45,0,0,30,30,90,1,0.15)
    ]
}

public enum WeaponControl: String, CaseIterable, Sendable {
    case penetrationCount, tracerCount
    case tacticalReload, reloadDuration, dispersionDegrees, aimedSpread, growth, spreadCap, spreadRecovery, recoil, drift, adsReduction, recovery, damageFalloffStart, range, minimumDamage, push, shieldMultiplier, chargeDuration, heatPerShot, heatRecoveryPerSecond
    public var spec: (path: WritableKeyPath<WeaponSpec, Float>, title: String, range: ClosedRange<Float>, step: Float) {
        switch self {
        case .penetrationCount: (\.penetrationCount, "Bersagli attraversabili", 1...4, 1)
        case .tracerCount: (\.tracerCount, "Tracciante ogni N colpi (0 disattiva)", 0...10, 1)
        case .tacticalReload: (\.tacticalReload, "Ricarica tattica (s)", 0.5...4, 0.1)
        case .reloadDuration: (\.reloadDuration, "Ricarica a vuoto (s)", 0.5...5, 0.1)
        case .dispersionDegrees: (\.dispersionDegrees, "Dispersione anca (°)", 0...5, 0.1)
        case .aimedSpread: (\.aimedSpread, "Dispersione mira (°)", 0...4, 0.1)
        case .growth: (\.growth, "Crescita (°)", 0...1, 0.05)
        case .spreadCap: (\.spreadCap, "Massimo extra (°)", 0...6, 0.1)
        case .spreadRecovery: (\.spreadRecovery, "Recupero dispersione (s)", 0.1...1, 0.05)
        case .recoil: (\.recoil, "Rinculo verticale (°)", 0...4, 0.05)
        case .drift: (\.drift, "Deriva (°)", 0...1, 0.05)
        case .adsReduction: (\.adsReduction, "Rinculo in mira ×", 0.1...1, 0.05)
        case .recovery: (\.recovery, "Recupero rinculo (s)", 0.1...1, 0.05)
        case .damageFalloffStart: (\.damageFalloffStart, "Inizio calo (m)", 1...30, 1)
        case .range: (\.range, "Portata (m)", 5...60, 1)
        case .minimumDamage: (\.minimumDamage, "Danno minimo", 1...100, 1)
        case .push: (\.push, "Spinta (m)", 0.05...0.15, 0.01)
        case .shieldMultiplier: (\.shieldMultiplier, "Danno scudo ×", 0.5...2, 0.1)
        case .chargeDuration: (\.chargeDuration, "Carica (s)", 0.2...1.5, 0.1)
        case .heatPerShot: (\.heatPerShot, "Calore", 0...25, 1)
        case .heatRecoveryPerSecond: (\.heatRecoveryPerSecond, "Raffreddamento/s", 1...60, 1)
        }
    }

    public func applies(to kind: WeaponKind) -> Bool {
        switch self {
        case .tracerCount: kind.configuration.round == .hitscan
        case .chargeDuration: kind == .lxc
        case .heatPerShot, .heatRecoveryPerSecond: kind == .lx1
        case .dispersionDegrees, .aimedSpread, .growth, .spreadCap, .spreadRecovery: kind.configuration.round != .beam
        default: true
        }
    }
}
