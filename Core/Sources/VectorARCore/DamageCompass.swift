import Foundation
import simd

/// Da che lato arriva un danno, rispetto a dove si guarda: zero davanti, positivo a destra, mezzo giro alle spalle.
public enum DamageCompass {
    public static func angle(from source: SIMD3<Float>, camera: simd_float4x4) -> Float {
        let place = camera.columns.3, right = camera.columns.0, back = camera.columns.2
        let way = SIMD2<Float>(source.x - place.x, source.z - place.z)
        // Guardando a terra "avanti" quasi non c'e' sul piano: si ricava dal lato destro, che resta orizzontale.
        var side = SIMD2<Float>(right.x, right.z)
        if simd_length(side) < 0.2 { side = SIMD2<Float>(back.z, -back.x) }
        guard simd_length(way) > 0.001, simd_length(side) > 0.001 else { return 0 }
        side = simd_normalize(side)
        let ahead = SIMD2<Float>(side.y, -side.x)
        return atan2(simd_dot(way, side), simd_dot(way, ahead))
    }
}

/// Che cosa ha preso un colpo a vuoto: cambia il suono.
public enum HitSurface: Sendable, Equatable, CaseIterable {
    case wall, wood, glass

    /// `kind` e' quello che la pianta dice del punto, `panes` le basi delle vetrate riconosciute.
    public init(at point: SIMD3<Float>, normal: SIMD3<Float>, floor: Float, kind: FloorKind, panes: [FloorPlan.Wall]) {
        let place = SIMD2<Float>(point.x, point.z)
        let height = point.y - floor
        let upright = abs(normal.y) < 0.5
        if upright, height > 0.2, panes.contains(where: { $0.glass == true && Self.distance(place, $0.a, $0.b) < 0.2 }) {
            self = .glass
        } else if !upright, height < 2 {
            // Pavimento e piani dei mobili.
            self = .wood
        } else {
            self = kind == .furniture && height < 1.5 ? .wood : .wall
        }
    }

    private static func distance(_ point: SIMD2<Float>, _ a: SIMD2<Float>, _ b: SIMD2<Float>) -> Float {
        let way = b - a
        let length = simd_length_squared(way)
        guard length > 1e-6 else { return simd_distance(point, a) }
        return simd_distance(point, a + way * min(1, max(0, simd_dot(point - a, way) / length)))
    }
}

/// I fori nelle pareti: pochi, sempre gli stessi, i piu' vecchi lasciano il posto ai nuovi.
public struct BulletHoles: Sendable {
    public static let capacity = 24
    public static let life: Float = 20
    public static let fade: Float = 3
    private var ages = [Float?](repeating: nil, count: BulletHoles.capacity)
    private var next = 0

    public init() {}

    /// Il posto da usare per un foro nuovo.
    public mutating func add() -> Int {
        let slot = next
        next = (next + 1) % Self.capacity
        ages[slot] = 0
        return slot
    }

    public mutating func update(_ dt: Float) {
        guard dt.isFinite, dt > 0 else { return }
        for slot in ages.indices {
            guard let age = ages[slot] else { continue }
            ages[slot] = age + dt >= Self.life ? nil : age + dt
        }
    }

    /// Quanto si vede ancora, da uno a zero.
    public func opacity(_ slot: Int) -> Float {
        guard ages.indices.contains(slot), let age = ages[slot] else { return 0 }
        return min(1, (Self.life - age) / Self.fade)
    }

    public var visible: Int { ages.filter { $0 != nil }.count }
}

/// Quanto e' malridotto un fantasma: a cinque colpi l'uno non si capiva quanto mancasse.
public struct GhostWear: Sendable, Equatable {
    public static let tears = 4
    /// Strappi nella stoffa, da zero a `tears`.
    public let torn: Int
    /// La luce che resta alla stoffa.
    public var tone: Float { 1 - 0.13 * Float(torn) }

    public init(health: Float, full: Float) {
        guard full > 0 else { torn = 0; return }
        let lost = 1 - min(1, max(0, health / full))
        torn = min(Self.tears, Int((lost * Float(Self.tears + 1)).rounded(.down)))
    }
}
