public enum WeaponKind: String, CaseIterable, Codable, CodingKey, Sendable {
    case p9, m45, smg9, pdw57, ar556, ak762, lx1, lxc
    case sg12, sr8, mg5, gl40, tz9, vx6

    /// Le armi della modalita' coi droni: le altre esistono solo contro i fantasmi.
    public static let classic: [Self] = [.p9, .m45, .smg9, .pdw57, .ar556, .ak762, .lx1, .lxc]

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
    public var label: String {
        guard !GameLanguage.italian else { return configuration.name }
        return switch self {
        case .p9: "P9 Compact"
        case .m45: "M45 Heavy"
        case .lxc: "LX-C Charge laser"
        case .sg12: "SG-12 Pump shotgun"
        case .sr8: "SR-8 Sniper"
        case .mg5: "MG-5 Machine gun"
        case .gl40: "GL-40 Grenade launcher"
        case .tz9: "TZ-9 Tesla rifle"
        case .smg9, .pdw57, .ar556, .ak762, .lx1, .vx6: configuration.name
        }
    }
    public var primary: Bool { configuration.category != .pistol && configuration.category != .laser }
    /// Il laser a carica resta un'arma secondaria, ma e' lungo come un fucile e si regge in due.
    public var twoHanded: Bool { primary || self == .lxc }
    /// Si carica un colpo per volta: non c'e' un caricatore da buttare a terra.
    public var loadsShells: Bool { self == .sg12 || self == .gl40 }
    /// Mirando si guarda dentro l'ottica, non sopra l'arma.
    public var scoped: Bool { self == .sr8 }
}

public enum WeaponCategory: String, Sendable { case pistol, smg, rifle, laser, shotgun, launcher, tesla }
public enum FireMode: Sendable, Equatable { case semi, auto, burst(Int), charge }
/// `grenade` vola e scoppia, `arc` salta da un fantasma all'altro.
public enum RoundType: Sendable { case hitscan, beam, grenade, arc }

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
    /// Pallini per colpo: ognuno col suo danno e la sua direzione.
    public var pellets = 1
    /// Quanto e' largo il colpo oltre alla linea di mira, in metri.
    public var girth: Float = 0
    public var blastRadius: Float = 0
    /// Su quanti altri fantasmi salta la scarica.
    public var jumps = 0
    /// Secondi che le canne ci mettono ad arrivare a regime.
    public var spinUp: Float = 0
    /// Caricatori di scorta. Le armi pesanti ne portano meno, o le munizioni non finirebbero mai.
    public var spares = 6
    public var shotsPerSecond: Float { rpm / 60 }
    public var round: RoundType {
        switch category {
        case .laser: .beam
        case .launcher: .grenade
        case .tesla: .arc
        case .pistol, .smg, .rifle, .shotgun: .hitscan
        }
    }
    /// Va a celle e non a proiettili.
    public var energy: Bool { round == .beam || round == .arc }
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
        if id == .sg12 { pellets = 8 }
        if id == .sr8 { penetrationCount = 3 }
        if id == .mg5 { spares = 4 }
        if id == .gl40 { blastRadius = 2.2; spares = 4 }
        if id == .tz9 { jumps = 3; girth = 0.10 }
        if id == .vx6 { spinUp = 0.7; spares = 3 }
    }

    static let catalog: [WeaponKind: Self] = [
        .p9: Self(.p9,"P9 Compatta",.pistol,.semi,300,17,true,1.4,1.9,22,1.2,0.4,0.8,0.15,0.22,0.4,2,8,30,11,0,0.07),
        .m45: Self(.m45,"M45 Pesante",.pistol,.semi,210,8,true,1.6,2.1,38,1,0.3,2.3,0.36,0.46,0.6,3,9,30,20,0,0.14),
        .smg9: Self(.smg9,"SMG-9",.smg,.auto,800,30,true,2.1,2.7,13,2,0.9,0.56,0.13,0.3,0.4,3,9,32,7,3,0.06),
        .pdw57: Self(.pdw57,"PDW-57",.smg,.auto,900,50,false,2.6,3.1,11,2.2,1,0.34,0.12,0.24,0.38,3,8,30,6,4,0.05),
        .ar556: Self(.ar556,"AR-556",.rifle,.auto,800,30,true,2.3,2.9,18,1.6,0.5,0.85,0.22,0.3,0.32,2.5,15,45,11,3,0.10),
        .ak762: Self(.ak762,"AK-762",.rifle,.auto,600,30,true,2.5,3.1,24,1.8,0.6,1.45,0.62,0.38,0.5,3.5,12,40,13,3,0.13),
        .lx1: Self(.lx1,"LX-1 Laser",.laser,.semi,240,20,false,1.5,1.5,24,0,0,0,0,0.2,0,0,30,30,24,1,0.05),
        .lxc: Self(.lxc,"LX-C Laser a carica",.laser,.charge,100,6,false,1.8,1.8,90,0,0,2.8,0,0.45,0,0,30,30,90,1,0.15),
        .sg12: Self(.sg12,"SG-12 Fucile a pompa",.shotgun,.semi,70,7,false,3.2,3.8,16,1.5,1.5,2.9,0.4,0.5,0,0,3,14,3,0,0.15),
        .sr8: Self(.sr8,"SR-8 Precisione",.rifle,.semi,45,5,false,2.9,3.5,220,2.4,0,3.4,0.3,0.6,0.8,1,30,60,160,1,0.15),
        .mg5: Self(.mg5,"MG-5 Mitragliatrice",.rifle,.auto,650,100,false,6,6.6,26,2.4,0.9,0.9,0.35,0.3,0.22,3,14,42,14,3,0.12),
        .gl40: Self(.gl40,"GL-40 Lanciagranate",.launcher,.semi,75,6,false,3.6,4.2,170,0,0,2.4,0.2,0.5,0,0,30,30,170,0,0.15),
        .tz9: Self(.tz9,"TZ-9 Fulminatore",.tesla,.semi,110,12,false,2.6,2.6,95,0,0,1.4,0.1,0.35,0,0,12,16,60,0,0.10),
        .vx6: Self(.vx6,"VX-6 Minigun",.rifle,.auto,1200,200,false,5.6,6.4,20,2.2,1.3,0.32,0.2,0.2,0.1,1.6,12,40,10,3,0.08)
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
        case .dispersionDegrees, .aimedSpread, .growth, .spreadCap, .spreadRecovery: kind.configuration.round == .hitscan
        default: true
        }
    }
}
