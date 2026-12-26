import Foundation
import simd

/// Le anime: si guadagnano coi fantasmi e restano fra una partita e l'altra. Le ossa sono un'altra
/// cosa: valgono dentro la partita e finiscono con lei.
public enum SoulPrice {
    /// Armi con cui si comincia.
    public static let free: Set<WeaponKind> = [.p9, .m45]

    /// Una partita da una sessantina di fantasmi rende circa cento anime. Le ultime tre sono traguardi da
    /// mesi, e lo sono apposta.
    public static func unlock(_ kind: WeaponKind) -> Int {
        switch kind {
        case .p9, .m45: 0
        case .smg9: 500
        case .pdw57: 700
        case .sg12: 900
        case .ar556: 1_200
        case .ak762: 1_500
        case .mg5: 2_500
        case .sr8: 3_500
        case .lx1: 5_000
        case .gl40: 7_000
        case .lxc: 10_000
        case .tz9: 15_000
        case .vx6: 25_000
        }
    }

    /// Regalate fino alla 0.12.2: chi le ha solo per questo le ritrova da sbloccare.
    static let onceFree: Set<WeaponKind> = [.pdw57, .ar556]

    /// Quelle da sbloccare, dalla piu' vicina.
    public static let locked = WeaponKind.allCases.filter { !free.contains($0) }.sorted { unlock($0) < unlock($1) }
}

/// Pacchetti di anime in vendita. Gli identificativi sono quelli da creare in App Store Connect.
public struct SoulPack: Sendable, Equatable, Identifiable {
    public let id: String
    public let souls: Int
    /// Prezzo di listino, finche' l'App Store non da' il suo nella valuta di chi compra.
    public let price: String

    public static let all = [SoulPack(id: "it.spettriar.game.anime500", souls: 500, price: "0,99 €"),
                             SoulPack(id: "it.spettriar.game.anime1800", souls: 1_800, price: "2,99 €"),
                             SoulPack(id: "it.spettriar.game.anime4000", souls: 4_000, price: "5,99 €"),
                             SoulPack(id: "it.spettriar.game.anime10000", souls: 10_000, price: "12,99 €")]
    public static func named(_ id: String) -> SoulPack? { all.first { $0.id == id } }
}

/// Una vernice per le armi: si compra una volta e si usa su tutte.
public enum WeaponPaint: String, CaseIterable, Codable, Sendable, Identifiable {
    case original, black, sand, forest, snow, blood, gold, phosphor, ecto
    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .original: tr("Originale", "Original")
        case .black: tr("Carbonio", "Carbon fiber")
        case .sand: tr("Sabbia", "Desert sand")
        case .forest: tr("Mimetico bosco", "Forest camo")
        case .snow: tr("Mimetico neve", "Snow camo")
        case .blood: tr("Rosso sangue", "Blood red")
        case .gold: tr("Oro", "Gold")
        case .phosphor: tr("Fosforescente", "Phosphor")
        case .ecto: tr("Ectoplasma", "Ectoplasm")
        }
    }

    public var price: Int {
        switch self {
        case .original: 0
        case .black: 200
        case .sand: 300
        case .forest: 600
        case .snow: 800
        case .blood: 1_000
        case .ecto: 1_800
        case .phosphor: 2_500
        case .gold: 6_000
        }
    }

    /// Ruvidita' e metallo dei soli pezzi verniciati, e quanto brillano al buio. Come FINISH in Scripts/paint_maps.py.
    public var finish: (roughness: Float, metallic: Float, glow: Float) {
        switch self {
        case .original: (0.5, 0, 0)
        case .black: (0.40, 0.30, 0)
        case .sand, .forest: (0.74, 0, 0)
        case .snow: (0.68, 0, 0)
        case .blood: (0.30, 0.10, 0)
        case .ecto: (0.18, 0.25, 0)
        case .phosphor: (0.44, 0.10, 1.4)
        case .gold: (0.26, 1, 0)
        }
    }
}

/// Guanti: colori di guanto, placche e manica.
public enum GloveStyle: String, CaseIterable, Codable, Sendable, Identifiable {
    case standard, leather, soldier, bones, blood, gold
    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .standard: tr("Grigi", "Grey")
        case .leather: tr("Cuoio", "Leather")
        case .soldier: tr("Militari", "Military")
        case .bones: tr("Scheletro", "Skeleton")
        case .blood: tr("Rosso sangue", "Blood red")
        case .gold: tr("Placche d’oro", "Gold plated")
        }
    }

    public var price: Int {
        switch self {
        case .standard: 0
        case .leather: 200
        case .soldier: 400
        case .blood: 800
        case .bones: 1_500
        case .gold: 4_000
        }
    }

    public struct Part: Sendable, Equatable {
        public let color: SIMD3<Float>
        public let roughness: Float
        public let metallic: Float
    }

    /// Guanto, placche, manica, dettagli: l'ordine di `PARTS` in generate_hands.py.
    public var parts: [Part] {
        func part(_ r: Float, _ g: Float, _ b: Float, _ roughness: Float = 0.72, _ metallic: Float = 0) -> Part {
            Part(color: [r, g, b], roughness: roughness, metallic: metallic)
        }
        switch self {
        case .standard: return [part(0.256, 0.249, 0.244), part(0.36, 0.38, 0.40, 0.42, 0.35), part(0.326, 0.367, 0.422, 0.92), part(0.674, 0.828, 0.903, 0.45)]
        case .leather: return [part(0.40, 0.23, 0.12, 0.6), part(0.25, 0.13, 0.07, 0.5), part(0.33, 0.29, 0.24, 0.92), part(0.80, 0.62, 0.35, 0.4, 0.6)]
        case .soldier: return [part(0.28, 0.31, 0.19, 0.85), part(0.09, 0.10, 0.09, 0.6), part(0.36, 0.35, 0.24, 0.92), part(0.10, 0.10, 0.10, 0.6)]
        case .bones: return [part(0.07, 0.07, 0.08, 0.85), part(0.90, 0.87, 0.78, 0.55), part(0.08, 0.08, 0.09, 0.92), part(0.90, 0.87, 0.78, 0.55)]
        case .blood: return [part(0.42, 0.03, 0.05, 0.5), part(0.13, 0.02, 0.03, 0.4), part(0.12, 0.12, 0.13, 0.92), part(0.85, 0.10, 0.10, 0.4)]
        case .gold: return [part(0.10, 0.10, 0.11, 0.7), part(1, 0.74, 0.28, 0.22, 0.85), part(0.12, 0.12, 0.13, 0.92), part(1, 0.74, 0.28, 0.25, 0.85)]
        }
    }
}

/// Il colore del contorno di porte e finestre.
public enum DoorHue: String, CaseIterable, Codable, Sendable, Identifiable {
    case blood, violet, spectral, ember, frost, bone
    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .blood: tr("Rosso scuro", "Dark red")
        case .violet: tr("Viola", "Violet")
        case .spectral: tr("Verde spettrale", "Spectral green")
        case .ember: tr("Brace", "Ember")
        case .frost: tr("Gelo", "Frost")
        case .bone: tr("Osso", "Bone")
        }
    }

    public var price: Int {
        switch self {
        case .blood: 0
        case .violet, .spectral, .ember, .frost: 300
        case .bone: 500
        }
    }

    /// Il filo al centro; l'alone e' la stessa tinta piu' scura.
    public var core: SIMD3<Float> {
        switch self {
        case .blood: [0.80, 0.04, 0.05]
        case .violet: [0.58, 0.16, 0.95]
        case .spectral: [0.16, 0.85, 0.42]
        case .ember: [1, 0.42, 0.06]
        case .frost: [0.35, 0.75, 1]
        case .bone: [0.93, 0.90, 0.82]
        }
    }
}
