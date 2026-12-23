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

    /// La scorta piena: sei caricatori, assente per la pistola di partenza.
    public var fullReserve: Int? { kind == .p9 ? nil : spec.magazineCapacity * 6 }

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
            guard held, cooldown <= 0 else { return nil }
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

    private mutating func random() -> Float {
        seed = seed &* 6_364_136_223_846_793_005 &+ 1
        return Float(seed >> 40) / 16_777_216
    }
}

/// Listino delle casse.
public enum GhostShop {
    public static let stock: [WeaponKind] = [.m45, .pdw57, .smg9, .ar556, .ak762, .lx1, .lxc]

    public static func price(_ kind: WeaponKind) -> Int {
        switch kind {
        case .p9: 0
        case .m45: 500
        case .pdw57: 900
        case .smg9: 1_000
        case .ar556: 1_800
        case .ak762: 2_200
        case .lx1: 2_800
        case .lxc: 3_500
        }
    }

    public static func refillPrice(_ kind: WeaponKind) -> Int { max(100, price(kind) * 3 / 10 / 50 * 50) }

    /// In proporzione all'arma, arrotondato a 50. La pistola di partenza vale come una da 700.
    public static func price(_ upgrade: WeaponUpgrade, on kind: WeaponKind) -> Int {
        let share: Int = switch upgrade {
        case .rounds: 50
        case .extendedMagazine: 35
        case .quickMagazine, .sight: 30
        case .stock: 25
        }
        return (max(700, price(kind)) * share / 100 + 49) / 50 * 50
    }
}

/// La pistola di partenza piu' due armi comprate.
public struct Arsenal: Sendable {
    public enum Purchase: Sendable, Equatable { case bought, refilled, tooExpensive, full }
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
    public mutating func deviation(aiming: Bool) -> SIMD2<Float> { weapons[selected].deviation(aiming: aiming) }

    public mutating func next() {
        guard weapons.count > 1 else { return }
        select((selected + 1) % weapons.count)
    }

    /// Compra l'arma, o le munizioni se c'e' gia'. A mani piene sostituisce quella
    /// impugnata; se e' la pistola, la prima comprata.
    public mutating func buy(_ kind: WeaponKind, money: inout Int) -> Purchase {
        if let index = weapons.firstIndex(where: { $0.kind == kind }) {
            guard !weapons[index].full else { return .full }
            guard money >= GhostShop.refillPrice(kind) else { return .tooExpensive }
            money -= GhostShop.refillPrice(kind)
            weapons[index].refill()
            return .refilled
        }
        guard GhostShop.stock.contains(kind), money >= GhostShop.price(kind) else { return .tooExpensive }
        money -= GhostShop.price(kind)
        if weapons.count <= Self.bought {
            weapons.append(Firearm(kind))
            select(weapons.count - 1)
        } else {
            let index = selected == 0 ? 1 : selected
            weapons[index] = Firearm(kind)
            select(index)
        }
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
