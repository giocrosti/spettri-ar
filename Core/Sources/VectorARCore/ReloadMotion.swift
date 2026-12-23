import Foundation
import simd

/// Dove sono caricatore e mano sinistra a un certo punto della ricarica, nel sistema dell'arma.
/// Sta fuori dal disegno perche' si possa controllare che niente salti da un fotogramma all'altro.
public struct ReloadMotion: Sendable, Equatable {
    /// Le forme della mano, nell'ordine di Resources/Weapons/hand.bin.
    public enum Shape: Int, CaseIterable, Sendable { case trigger, clasp, cup, open }

    public struct Hand: Sendable, Equatable {
        public var from: Shape
        public var to: Shape
        public var blend: Float
        /// Zero sull'astina, uno sul caricatore.
        public var reach: Float
        public var offset: SIMD3<Float>
    }

    /// Quando il caricatore vuoto lascia la mano e cade.
    public static let drop: Float = 0.32
    /// Da dove arriva quello nuovo: in basso a sinistra, fuori dallo schermo.
    static let pocket = SIMD3<Float>(-0.20, -0.26, 0.10)

    /// Scostamento del caricatore dalla sua sede. Assente mentre non ce n'e' uno.
    public let magazine: SIMD3<Float>?
    /// Assente se la sinistra non si vede: le pistole si tengono con una mano sola.
    public let hand: Hand?
    /// Quanto l'arma si inclina per mostrare il caricatore.
    public let lean: Float

    public static func travel(_ kind: WeaponKind) -> SIMD3<Float> {
        switch kind {
        case .p9: [0, -0.10, 0.02]
        case .m45: [0, -0.11, 0.02]
        case .lx1: [0, -0.115, 0.03]
        case .lxc: [0, -0.085, 0]
        case .smg9: [0, -0.125, -0.015]
        case .ar556: [0, -0.15, 0.01]
        case .ak762: [0, -0.15, -0.03]
        // Il tubo del fucile a pompa: si spinge una cartuccia per volta, qui raccontata con un gesto solo.
        case .sg12: [0, -0.085, 0]
        // Granata, cella e blocco del fucile di precisione escono di fianco.
        case .gl40: [-0.10, -0.01, 0]
        case .tz9: [-0.12, 0, 0]
        case .sr8: [-0.08, -0.01, 0]
        case .mg5: [-0.04, -0.13, 0]
        case .vx6: [-0.05, -0.12, 0]
        // Il caricatore sta sopra: si alza e si sfila di lato.
        case .pdw57: [-0.05, 0.07, 0]
        }
    }

    /// `progress` assente quando non si ricarica.
    public init(_ kind: WeaponKind, progress: Float?) {
        let long = kind.twoHanded
        guard let progress else {
            magazine = .zero
            hand = long ? Hand(from: .cup, to: .cup, blend: 0, reach: 0, offset: .zero) : nil
            lean = 0
            return
        }
        let p = min(1, max(0, progress))
        let out = Self.travel(kind)
        let pocket = Self.pocket
        func ease(_ a: Float, _ b: Float) -> Float {
            let t = min(1, max(0, (p - a) / (b - a)))
            return t * t * (3 - 2 * t)
        }
        lean = pow(max(0, sin(p * .pi)), 0.6)
        let place: SIMD3<Float>?
        if p < Self.drop {
            place = out * ease(0.14, Self.drop)
        } else if p < 0.50 {
            place = nil
        } else if p < 0.70 {
            place = pocket + (out - pocket) * ease(0.50, 0.70)
        } else {
            place = out * (1 - ease(0.72, 0.84))
        }
        magazine = place

        /// Lungo il tragitto la mano si scosta, o passerebbe attraverso l'arma.
        func aside(_ t: Float) -> SIMD3<Float> { SIMD3<Float>(-0.05, -0.03, 0) * sin(.pi * t) }
        if long && p < 0.14 {
            let t = ease(0, 0.14)
            hand = Hand(from: .cup, to: .clasp, blend: t, reach: t, offset: aside(t))
        } else if p < 0.50 {
            // Pistole e laser lasciano cadere il caricatore da soli: la mano arriva dopo.
            guard long else { hand = nil; return }
            if p < Self.drop {
                hand = Hand(from: .clasp, to: .clasp, blend: 0, reach: 1, offset: place ?? out)
            } else {
                hand = Hand(from: .clasp, to: .open, blend: sin(.pi * ease(Self.drop, 0.50)), reach: 1,
                            offset: out + (pocket - out) * ease(Self.drop, 0.46))
            }
        } else if p < 0.84 {
            hand = Hand(from: .clasp, to: .clasp, blend: 0, reach: 1, offset: place ?? out)
        } else if long {
            let t = ease(0.85, 1)
            hand = Hand(from: .clasp, to: .cup, blend: t, reach: 1 - t, offset: aside(t))
        } else {
            hand = Hand(from: .clasp, to: .open, blend: ease(0.84, 0.92), reach: 1, offset: pocket * ease(0.85, 1))
        }
    }
}
