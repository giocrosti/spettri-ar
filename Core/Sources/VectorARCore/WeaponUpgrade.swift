import Foundation

/// Miglioramenti che si montano su un'arma posseduta. Restano su quell'arma: chi la
/// sostituisce li perde con lei.
public enum WeaponUpgrade: String, CaseIterable, Codable, Sendable {
    case quickMagazine, extendedMagazine, sight, rounds, stock

    /// Quanto dura una ricarica rispetto ai tempi di catalogo, prima dei miglioramenti.
    public static let reloadPace: Float = 0.7

    /// I laser non hanno dispersione: un calcio non cambierebbe niente, e non si vende.
    public func fits(_ kind: WeaponKind) -> Bool { self != .stock || kind.configuration.round != .beam }

    public static func available(_ kind: WeaponKind) -> [Self] { allCases.filter { $0.fits(kind) } }

    public func title(_ kind: WeaponKind) -> String {
        let laser = kind.configuration.round == .beam
        switch self {
        case .quickMagazine: return laser ? "Cella rapida" : "Caricatore rapido"
        case .extendedMagazine: return laser ? "Cella maggiorata" : "Caricatore maggiorato"
        case .sight: return "Mirino a punto rosso"
        case .rounds: return laser ? "Emettitore potenziato" : "Proiettili potenziati"
        case .stock: return kind.configuration.category == .pistol ? "Impugnatura stabile" : "Calcio stabilizzato"
        }
    }

    public var effect: String {
        switch self {
        case .quickMagazine: "Ricarica più veloce del 35%"
        case .extendedMagazine: "40% di colpi in più nel caricatore"
        case .sight: "30% di danni in più alla testa, raffiche più precise mirando"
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
            // La radice tiene distinguibili le armi leggere accanto al laser pesante.
            Self(name: "Danno", value: "\(Int(spec.damage.rounded()))", level: bar((spec.damage / 120).squareRoot())),
            Self(name: "Cadenza", value: "\(Int(spec.rpm))/min", level: bar(spec.rpm / 900)),
            Self(name: "Precisione", value: "\(Int((bar(precision) * 100).rounded()))", level: bar(precision)),
            Self(name: "Gittata", value: "\(Int(spec.range)) m", level: bar(spec.range / 45)),
            Self(name: "Caricatore", value: "\(spec.magazineCapacity)", level: bar(Float(spec.magazineCapacity) / 70)),
            // Qui meno e' meglio: la barra piena e' la ricarica istantanea.
            Self(name: "Ricarica", value: String(format: "%.1f s", spec.reloadDuration).replacingOccurrences(of: ".", with: ","),
                 level: bar(1 - spec.reloadDuration / 2.6))
        ]
    }
}
