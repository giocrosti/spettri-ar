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
        case .quickMagazine: return laser ? "Cella rapida" : "Caricatore rapido"
        case .extendedMagazine: return laser ? "Cella ampia" : "Caricatore ampio"
        case .sight: return "Mirino a punto rosso"
        case .rounds:
            switch kind.configuration.round {
            case .beam: return "Raggio potenziato"
            case .arc: return "Scarica potenziata"
            case .grenade: return "Granate potenziate"
            case .hitscan: return kind == .sg12 ? "Pallettoni" : "Proiettili potenziati"
            }
        case .stock: return kind.configuration.category == .pistol ? "Impugnatura stabile" : "Calcio stabilizzato"
        }
    }

    public var effect: String {
        switch self {
        case .quickMagazine: "Ricarica più veloce del 35%"
        case .extendedMagazine: "40% di colpi in più"
        case .sight: "30% di danni in più alla testa"
        case .rounds: "30% di danni in più"
        case .stock: "Tiro dal fianco più preciso del 40%"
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
            Self(name: "Danno", value: spec.pellets > 1 ? "\(spec.pellets) × \(Int(spec.damage.rounded()))" : "\(Int(spec.damage.rounded()))",
                 level: bar((spec.damage * Float(spec.pellets) / 290).squareRoot())),
            Self(name: "Cadenza", value: "\(Int(spec.rpm))/min", level: bar(spec.rpm / 1200)),
            Self(name: "Precisione", value: "\(Int((bar(precision) * 100).rounded()))", level: bar(precision)),
            Self(name: "Gittata", value: "\(Int(spec.range)) m", level: bar(spec.range / 60)),
            Self(name: "Caricatore", value: "\(spec.magazineCapacity)", level: bar((Float(spec.magazineCapacity) / 280).squareRoot())),
            // Qui meno e' meglio: la barra piena e' la ricarica istantanea.
            Self(name: "Ricarica", value: String(format: "%.1f s", spec.reloadDuration).replacingOccurrences(of: ".", with: ","),
                 level: bar(1 - spec.reloadDuration / 5))
        ]
    }
}
