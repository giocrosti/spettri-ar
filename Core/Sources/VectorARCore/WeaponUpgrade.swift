import Foundation

/// Miglioramenti che si montano su un'arma posseduta. Restano su quell'arma: chi la
/// sostituisce li perde con lei.
public enum WeaponUpgrade: String, CaseIterable, Codable, Sendable {
    case quickMagazine, extendedMagazine, sight, rounds, stock

    /// Quanto dura una ricarica rispetto ai tempi di catalogo, prima dei miglioramenti.
    public static let reloadPace: Float = 0.7

    /// Chi non ha dispersione non se ne fa niente di un calcio. La minigun si tiene bassa, senza
    /// calcio ne' mirino, il fucile di precisione ha gia' la sua ottica, una granata non ha una testa da centrare.
    public func fits(_ kind: WeaponKind) -> Bool {
        switch self {
        case .stock: kind.configuration.round == .hitscan && kind != .vx6
        case .sight: ![.vx6, .sr8, .gl40].contains(kind)
        case .quickMagazine, .extendedMagazine, .rounds: true
        }
    }

    public static func available(_ kind: WeaponKind) -> [Self] { allCases.filter { $0.fits(kind) } }

    public func title(_ kind: WeaponKind) -> String {
        let laser = kind.configuration.energy
        switch self {
        case .quickMagazine: return laser ? tr("Cella rapida", "Quick cell") : tr("Caricatore rapido", "Quick magazine")
        case .extendedMagazine: return laser ? tr("Cella ampia", "Large cell") : tr("Caricatore ampio", "Extended magazine")
        case .sight: return tr("Mirino a punto rosso", "Red dot sight")
        case .rounds:
            switch kind.configuration.round {
            case .beam: return tr("Raggio potenziato", "Boosted beam")
            case .arc: return tr("Scarica potenziata", "Boosted arc")
            case .grenade: return tr("Granate potenziate", "Boosted grenades")
            case .hitscan: return kind == .sg12 ? tr("Pallettoni", "Buckshot") : tr("Proiettili potenziati", "Boosted rounds")
            }
        case .stock: return kind.configuration.category == .pistol ? tr("Impugnatura stabile", "Steady grip") : tr("Calcio stabilizzato", "Stabilised stock")
        }
    }

    public var effect: String {
        switch self {
        case .quickMagazine: tr("Ricarica più veloce del 35%", "35% faster reload")
        case .extendedMagazine: tr("40% di colpi in più", "40% more rounds")
        case .sight: tr("30% di danni in più alla testa", "30% more headshot damage")
        case .rounds: tr("30% di danni in più", "30% more damage")
        case .stock: tr("Tiro dal fianco più preciso del 40%", "40% tighter hip fire")
        }
    }

    func apply(to spec: inout WeaponSpec) {
        switch self {
        case .quickMagazine:
            spec.tacticalReload *= 0.65
            spec.reloadDuration *= 0.65
        case .extendedMagazine:
            spec.magazineCapacity = Int((Float(spec.magazineCapacity) * 1.4).rounded(.up))
        case .sight:
            // Il resto dell'effetto sta in Firearm: vale solo mirando o alla testa.
            break
        case .rounds:
            spec.damage *= 1.3
            spec.minimumDamage *= 1.3
        case .stock:
            spec.dispersionDegrees *= 0.6
            spec.spreadCap *= 0.6
            spec.growth *= 0.6
        }
    }
}

public extension WeaponKind {
    /// L'arma come si usa contro i fantasmi, coi miglioramenti montati.
    func spec(with upgrades: Set<WeaponUpgrade>) -> WeaponSpec {
        var spec = configuration
        spec.tacticalReload *= WeaponUpgrade.reloadPace
        spec.reloadDuration *= WeaponUpgrade.reloadPace
        if self == .lxc {
            // Contro i droni ne passa due. Qui un muro lo ferma, i fantasmi no: e' il suo mestiere.
            spec.damage = 160
            spec.minimumDamage = 160
            spec.chargeDuration = 0.45
            spec.magazineCapacity = 8
            spec.penetrationCount = Float(GhostHorde.capacity)
            spec.girth = 0.12
        }
        // In ordine fisso, perche' il risultato non dipenda dall'insieme.
        for upgrade in WeaponUpgrade.allCases where upgrades.contains(upgrade) && upgrade.fits(self) {
            upgrade.apply(to: &spec)
        }
        return spec
    }
}

/// Una riga della scheda di un'arma: il valore vero e quanto riempie la barra.
public struct WeaponTrait: Sendable, Equatable, Identifiable {
    public let name: String
    public let value: String
    public let level: Float
    public var id: String { name }

    public static func sheet(_ kind: WeaponKind, upgrades: Set<WeaponUpgrade> = []) -> [Self] {
        let spec = kind.spec(with: upgrades)
        func bar(_ value: Float) -> Float { min(1, max(0.04, value)) }
        let precision = 1 - spec.dispersionDegrees / 3
        return [
            // La radice tiene distinguibili le armi leggere accanto a quelle da un colpo solo.
            Self(name: tr("Danno", "Damage"), value: spec.pellets > 1 ? "\(spec.pellets) × \(Int(spec.damage.rounded()))" : "\(Int(spec.damage.rounded()))",
                 level: bar((spec.damage * Float(spec.pellets) / 290).squareRoot())),
            Self(name: tr("Cadenza", "Fire rate"), value: "\(Int(spec.rpm))/min", level: bar(spec.rpm / 1200)),
            Self(name: tr("Precisione", "Accuracy"), value: "\(Int((bar(precision) * 100).rounded()))", level: bar(precision)),
            Self(name: tr("Gittata", "Range"), value: "\(Int(spec.range)) m", level: bar(spec.range / 60)),
            Self(name: tr("Caricatore", "Magazine"), value: "\(spec.magazineCapacity)", level: bar((Float(spec.magazineCapacity) / 280).squareRoot())),
            // Qui meno e' meglio: la barra piena e' la ricarica istantanea.
            Self(name: tr("Ricarica", "Reload"), value: String(format: "%.1f s", spec.reloadDuration).replacingOccurrences(of: ".", with: tr(",", ".")),
                 level: bar(1 - spec.reloadDuration / 5))
        ]
    }
}
