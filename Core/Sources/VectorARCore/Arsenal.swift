import Foundation
import simd

/// Un'arma in mano al giocatore: caricatore, scorta, cadenza, cono di tiro.
public struct Firearm: Sendable {
    public enum Outcome: Sendable, Equatable { case fired, empty }

    public private(set) var spec: WeaponSpec
    public private(set) var upgrades: Set<WeaponUpgrade> = []
    public private(set) var ammo: Int
    /// Colpi oltre al caricatore. Assente per la pistola di partenza: non deve
    /// mai restare qualcuno senza un modo di difendersi.
    public private(set) var reserve: Int?
    public private(set) var reloadRemaining: Float = 0
    /// Carica del laser pesante, da zero a uno.
    public private(set) var charge: Float = 0
    /// Giri delle canne rotanti, da zero a uno: sotto uno non sparano ancora.
    public private(set) var spin: Float = 0
    private var reloadTotal: Float = 1
    private var cooldown: Float = 0
    private var bloom: Float = 0
    private var wasHeld = false
    /// Un tocco appena in anticipo sulla cadenza vale comunque.
    private var pending: Float = 0
    private var seed: UInt64 = 0x5EED

    public init(_ kind: WeaponKind = .p9) {
        spec = kind.spec(with: [])
        ammo = spec.magazineCapacity
        reserve = nil
        reserve = fullReserve
    }

    /// La scorta piena, assente per la pistola di partenza.
    public var fullReserve: Int? { kind == .p9 ? nil : spec.magazineCapacity * spec.spares }

    public var kind: WeaponKind { spec.id }
    public var reloading: Bool { reloadRemaining > 0 }
    public var reloadProgress: Float { reloading ? 1 - reloadRemaining / reloadTotal : 0 }
    public var full: Bool { ammo == spec.magazineCapacity && reserve == fullReserve }

    /// Un passo di gioco col dito sul grilletto o no.
    public mutating func update(_ dt: Float, held: Bool) -> Outcome? {
        guard dt.isFinite, dt > 0 else { return nil }
        let pressed = held && !wasHeld
        wasHeld = held
        pending = pressed ? 0.15 : max(0, pending - dt)
        // Il resto negativo tiene la cadenza media anche se non e' multipla del passo.
        cooldown = max(-dt, cooldown - dt)
        bloom = max(0, bloom - dt * spec.spreadCap / max(0.05, spec.spreadRecovery))
        if spec.spinUp > 0 {
            // Rallentano piano: fra una raffica e l'altra non si riparte da fermi.
            let turning = held && !reloading && ammo > 0
            spin = turning ? min(1, spin + dt / spec.spinUp) : max(0, spin - dt / (spec.spinUp * 1.5))
        }
        if reloading {
            reloadRemaining = max(0, reloadRemaining - dt)
            if !reloading { fill() }
            charge = 0
            return nil
        }
        guard ammo > 0 else {
            charge = 0
            return pressed ? .empty : nil
        }
        switch spec.mode {
        case .semi, .burst:
            guard pending > 0, cooldown <= 0 else { return nil }
            pending = 0
        case .auto:
            guard held, cooldown <= 0, spec.spinUp == 0 || spin >= 1 else { return nil }
        case .charge:
            guard held, cooldown <= 0 else { charge = 0; return nil }
            charge = min(1, charge + dt / max(0.05, spec.chargeDuration))
            guard charge >= 1 else { return nil }
            charge = 0
        }
        ammo -= 1
        cooldown += 1 / spec.shotsPerSecond
        return .fired
    }

    @discardableResult
    public mutating func reload() -> Bool {
        guard !reloading, ammo < spec.magazineCapacity, reserve != 0 else { return false }
        reloadTotal = ammo == 0 ? spec.reloadDuration : spec.tacticalReload
        reloadRemaining = reloadTotal
        return true
    }

    public mutating func refill() {
        reserve = fullReserve
        reloadRemaining = 0
        ammo = spec.magazineCapacity
    }

    /// Monta un miglioramento. Il caricatore nuovo arriva gia' pieno, la scorta resta quella.
    @discardableResult
    public mutating func install(_ upgrade: WeaponUpgrade) -> Bool {
        guard upgrade.fits(kind), !upgrades.contains(upgrade) else { return false }
        upgrades.insert(upgrade)
        spec = kind.spec(with: upgrades)
        if upgrade == .extendedMagazine || upgrade == .quickMagazine {
            ammo = spec.magazineCapacity
            reloadRemaining = 0
        }
        return true
    }

    /// Il mirino premia chi mira alla testa: nelle distanze di una stanza la sola precisione non si noterebbe.
    public var headBonus: Float { upgrades.contains(.sight) ? 1.3 : 1 }

    /// Riposta mentre si ricarica: la ricarica va rifatta.
    mutating func holster() {
        reloadRemaining = 0
        charge = 0
        spin = 0
        wasHeld = true
    }

    private mutating func fill() {
        let missing = spec.magazineCapacity - ammo
        guard let stock = reserve else { ammo += missing; return }
        let moved = min(missing, stock)
        ammo += moved
        reserve = stock - moved
    }

    /// Apertura del cono sparando dal fianco.
    public var hipCone: Float { spec.dispersionDegrees * 1.8 }

    /// Scarto del colpo in gradi, orizzontale e verticale. Mirando il primo colpo
    /// va dove si guarda; una raffica si apre comunque un po'.
    public mutating func deviation(aiming: Bool) -> SIMD2<Float> {
        let cone = aiming ? bloom * (upgrades.contains(.sight) ? 0.15 : 0.35) : hipCone + bloom
        if spec.mode == .auto { bloom = min(spec.spreadCap, bloom + spec.growth) }
        guard cone > 0 else { return .zero }
        let radius = random().squareRoot() * cone
        let angle = random() * 2 * Float.pi
        return SIMD2<Float>(cos(angle), sin(angle)) * radius
    }

    /// La direzione di ogni pallino. Mirare stringe la rosa, ma resta una rosa.
    public mutating func pattern(aiming: Bool) -> [SIMD2<Float>] {
        guard spec.pellets > 1 else { return [deviation(aiming: aiming)] }
        let cone = aiming ? spec.aimedSpread * (upgrades.contains(.sight) ? 0.8 : 1) : hipCone
        return (0..<spec.pellets).map { index in
            // Uno sempre al centro: a bruciapelo il colpo deve andare dove si guarda.
            guard index > 0 else { return .zero }
            let angle = (Float(index) + random() * 0.6) / Float(spec.pellets - 1) * 2 * Float.pi
            return SIMD2<Float>(cos(angle), sin(angle)) * (cone * (0.35 + 0.65 * random()))
        }
    }

    private mutating func random() -> Float {
        seed = seed &* 6_364_136_223_846_793_005 &+ 1
        return Float(seed >> 40) / 16_777_216
    }
}

/// Listino delle casse.
public enum GhostShop {
    public static let stock: [WeaponKind] = [.m45, .pdw57, .smg9, .sg12, .ar556, .ak762, .lx1, .mg5, .sr8, .lxc, .gl40, .tz9, .vx6]

    public static func price(_ kind: WeaponKind) -> Int {
        switch kind {
        case .p9: 0
        case .m45: 750
        // Ogni arma deve potersi comprare entro la pausa dopo la quinta a Difficile (`GhostEconomy`):
        // sbloccarne una con le anime e non riuscire mai a usarla era una beffa.
        case .pdw57: 1_300
        case .smg9: 1_400
        case .sg12: 1_700
        case .ar556: 2_000
        case .ak762: 2_300
        case .lx1: 2_600
        case .mg5: 2_900
        case .sr8: 3_100
        case .lxc: 3_300
        case .gl40: 3_600
        case .tz9: 4_100
        case .vx6: 4_800
        }
    }

    public static func refillPrice(_ kind: WeaponKind) -> Int { max(100, price(kind) * 3 / 10 / 50 * 50) }

    /// In proporzione all'arma, arrotondato a 50. La pistola di partenza vale come una da 1050.
    /// Tutti i pezzi insieme costano quasi il triplo dell'arma: a prezzi piu' bassi i soldi avanzavano.
    public static func price(_ upgrade: WeaponUpgrade, on kind: WeaponKind) -> Int {
        let share: Int = switch upgrade {
        case .rounds: 50
        case .extendedMagazine: 35
        case .quickMagazine, .sight: 30
        case .stock: 25
        }
        return (max(1_050, price(kind)) * share * 5 / 300 + 49) / 50 * 50
    }

    /// Quanto torna indietro lasciando un'arma coi suoi pezzi: il 30% di quel che e' costata.
    public static func refund(_ kind: WeaponKind, upgrades: Set<WeaponUpgrade>) -> Int {
        (price(kind) + upgrades.reduce(0) { $0 + price($1, on: kind) }) * 3 / 10
    }
}

/// La pistola di partenza piu' due armi comprate.
public struct Arsenal: Sendable {
    public enum Purchase: Sendable, Equatable { case bought, refilled, tooExpensive, full, needsRoom }
    public static let bought = 2
    public static let switchDuration: Float = 0.35

    public private(set) var weapons = [Firearm()]
    public private(set) var selected = 0
    /// Da uno a zero mentre la nuova arma sale in vista.
    public private(set) var switching: Float = 0

    public init() {}

    public var current: Firearm { weapons[selected] }
    public func owns(_ kind: WeaponKind) -> Bool { weapons.contains { $0.kind == kind } }

    public mutating func update(_ dt: Float, held: Bool) -> Firearm.Outcome? {
        guard dt.isFinite, dt > 0 else { return nil }
        if switching > 0 {
            switching = max(0, switching - dt / Self.switchDuration)
            return nil
        }
        return weapons[selected].update(dt, held: held)
    }

    @discardableResult
    public mutating func reload() -> Bool {
        guard switching == 0 else { return false }
        return weapons[selected].reload()
    }
    public mutating func pattern(aiming: Bool) -> [SIMD2<Float>] { weapons[selected].pattern(aiming: aiming) }

    public mutating func next() {
        guard weapons.count > 1 else { return }
        select((selected + 1) % weapons.count)
    }

    /// Due armi comprate sono il massimo: per la terza bisogna dire quale lasciare.
    public var crowded: Bool { weapons.count > Self.bought }

    /// Compra l'arma, o le munizioni se c'e' gia'. A mani piene serve `dropping`, l'arma da lasciare:
    /// il suo rimborso vale gia' per pagare la nuova. La pistola di partenza non si lascia.
    public mutating func buy(_ kind: WeaponKind, dropping: WeaponKind? = nil, money: inout Int) -> Purchase {
        if let index = weapons.firstIndex(where: { $0.kind == kind }) {
            guard !weapons[index].full else { return .full }
            guard money >= GhostShop.refillPrice(kind) else { return .tooExpensive }
            money -= GhostShop.refillPrice(kind)
            weapons[index].refill()
            return .refilled
        }
        guard GhostShop.stock.contains(kind) else { return .tooExpensive }
        guard crowded else {
            guard money >= GhostShop.price(kind) else { return .tooExpensive }
            money -= GhostShop.price(kind)
            weapons.append(Firearm(kind))
            select(weapons.count - 1)
            return .bought
        }
        guard let dropping, dropping != .p9, let index = weapons.firstIndex(where: { $0.kind == dropping }) else { return .needsRoom }
        let balance = money + GhostShop.refund(weapons[index].kind, upgrades: weapons[index].upgrades) - GhostShop.price(kind)
        guard balance >= 0 else { return .tooExpensive }
        money = balance
        weapons[index] = Firearm(kind)
        select(index)
        return .bought
    }

    /// Dallo zaino: impugna direttamente l'arma scelta.
    @discardableResult
    public mutating func equip(_ kind: WeaponKind) -> Bool {
        guard let index = weapons.firstIndex(where: { $0.kind == kind }), index != selected else { return false }
        select(index)
        return true
    }

    /// Un miglioramento per un'arma che si possiede gia'.
    public mutating func upgrade(_ kind: WeaponKind, with upgrade: WeaponUpgrade, money: inout Int) -> Purchase {
        guard let index = weapons.firstIndex(where: { $0.kind == kind }), upgrade.fits(kind),
              !weapons[index].upgrades.contains(upgrade) else { return .full }
        let price = GhostShop.price(upgrade, on: kind)
        guard money >= price else { return .tooExpensive }
        money -= price
        weapons[index].install(upgrade)
        return .bought
    }

    private mutating func select(_ index: Int) {
        weapons[selected].holster()
        weapons[index].holster()
        selected = index
        switching = 1
    }
}
