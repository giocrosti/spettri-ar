import Foundation
import simd

/// Che cosa nasconde davvero un fantasma. La mesh del LiDAR cosi' com'e' non va bene: sui vetri lascia
/// lembi sospesi e nelle pareti buchi, e i fantasmi comparivano a pezzi. Restano i muri, resi interi,
/// e i mobili bassi.
public extension HouseMesh {
    /// Sopra questa altezza un mobile non copre piu': testa e spalle si vedono sempre.
    static let coverHeight: Float = 1.1
    /// Poco piu' della testa del fantasma piu' alto.
    private static let curtainTop: Float = 2.3
    private static let coverCell: Float = 0.1
    /// Fascia in cui si guarda se una colonna e' una parete, in otto gradini da venti centimetri.
    private static let firstStep: Float = 0.3
    private static let step: Float = 0.2
    private static let steps = 8
    /// Dal quinto gradino in su: piu' in basso un muro puo' essere coperto da un como'.
    private static let head = 4
    /// Quanta parete deve esserci ad altezza della testa, in media fra i vicini.
    private static let wallShare: Float = 0.7
    /// Un tratto di muro piu' corto di sette colonne non si conta: di solito e' un montante, o un riflesso.
    private static let shortest = 7
    /// Un lembo isolato piu' piccolo di cosi' e' un riflesso, non un mobile.
    private static let crumb: Float = 0.12
    private static let blockSide: Float = 0.4

    private struct Column {
        var steps: UInt16 = 0
        var sum = SIMD2<Float>.zero
        var count: Float = 0
        var place: SIMD2<Float> { sum / max(1, count) }

        mutating func add(_ point: SIMD2<Float>, _ level: Int) {
            steps |= UInt16(1) << UInt16(level)
            sum += point
            count += 1
        }
    }

    func cover(floor: Float, gates: [GhostGate] = []) -> HouseMesh {
        guard floor.isFinite, !isEmpty else { return self }
        var columns: [SIMD2<Int32>: Column] = [:]
        var blocks: [SIMD3<Int32>: Float] = [:]
        eachTriangle { a, b, c in
            let middle = (a + b + c) / 3
            let normal = simd_cross(b - a, c - a)
            if middle.y - floor < Self.coverHeight + Self.blockSide {
                blocks[Self.block(middle), default: 0] += simd_length(normal) / 2
            }
            // Il piano di un como' accostato al muro non dice niente del muro.
            guard abs(normal.y) < 0.7 * simd_length(normal) else { return }
            Self.sample(a, b, c, floor: floor) { point in
                let lift = point.y - floor - Self.firstStep
                guard lift >= 0 else { return }
                let level = Int(lift / Self.step)
                guard level < Self.steps else { return }
                let flat = SIMD2<Float>(point.x, point.z)
                columns[Self.cell(flat), default: Column()].add(flat, level)
            }
        }
        let walls = Self.walls(columns)

        var vertices: [SIMD3<Float>] = []
        func add(_ corners: [SIMD3<Float>]) { vertices += corners }
        eachTriangle { a, b, c in
            let middle = (a + b + c) / 3
            guard ![a, b, c, middle].contains(where: { point in gates.contains { $0.frees(point) } }) else { return }
            let here = Self.cell([middle.x, middle.z])
            if Self.around(here, 1).contains(where: { walls.contains($0) }) { add([a, b, c]); return }
            let top = max(a.y, b.y, c.y) - floor
            guard top <= Self.coverHeight else { return }
            if top > 0.15 {
                let block = Self.block(middle)
                var area = blocks[block, default: 0]
                for axis in 0..<3 {
                    for side: Int32 in [-1, 1] {
                        var next = block
                        next[axis] += side
                        area += blocks[next, default: 0]
                    }
                }
                guard area >= Self.crumb else { return }
            }
            add([a, b, c])
        }
        // Un telo continuo da una colonna di muro all'altra: chiude i buchi lasciati da quadri, specchi e legno lucido.
        for cell in walls {
            guard let from = columns[cell]?.place else { continue }
            for next in Self.around(cell, 2) where Self.precedes(cell, next) && walls.contains(next) {
                guard let to = columns[next]?.place else { continue }
                let middle = (from + to) / 2
                var top = Self.curtainTop
                // Davanti a una porta scelta niente telo, sotto una finestra solo il davanzale.
                for gate in gates where gate.frees([middle.x, floor + (gate.top + gate.lowest) / 2, middle.y]) {
                    top = min(top, gate.kind == .door ? 0 : gate.lowest)
                }
                guard top > 0.05 else { continue }
                let low = SIMD3<Float>(from.x, floor, from.y), far = SIMD3<Float>(to.x, floor, to.y)
                let rise = SIMD3<Float>(0, top, 0)
                add([low, far, far + rise])
                add([low, far + rise, low + rise])
            }
        }
        return HouseMesh(chunks: [(vertices, (0..<UInt32(vertices.count)).map { $0 })])
    }

    /// Le colonne che sono parete fin sopra la testa. La media fra i vicini evita strisce alterne su un vetro.
    private static func walls(_ columns: [SIMD2<Int32>: Column]) -> Set<SIMD2<Int32>> {
        var shares: [SIMD2<Int32>: Float] = [:]
        for cell in columns.keys {
            var steps: UInt16 = 0
            for next in around(cell, 1) { steps |= columns[next]?.steps ?? 0 }
            guard steps >> UInt16(head) != 0 else { continue }
            // Un muro arriva fin sopra la testa, un riflesso su un vetro si ferma prima: senza l'ultimo gradino
            // non vale niente, ma pesa sulla media dei vicini.
            let whole = steps >> UInt16(Self.steps - 1) != 0
            shares[cell] = whole ? Float((steps >> UInt16(head)).nonzeroBitCount) / Float(Self.steps - head) : 0
        }
        var solid: Set<SIMD2<Int32>> = []
        for cell in shares.keys {
            // I mobili accostati non fanno media, o il muro dietro sparirebbe.
            let near = around(cell, 2).compactMap { shares[$0] }
            if near.reduce(0, +) / Float(near.count) >= wallShare { solid.insert(cell) }
        }
        var left = solid
        var result: Set<SIMD2<Int32>> = []
        while let start = left.popFirst() {
            var group = [start]
            var next = 0
            while next < group.count {
                for cell in around(group[next], 2) where left.remove(cell) != nil { group.append(cell) }
                next += 1
            }
            if group.count >= shortest { result.formUnion(group) }
        }
        return result
    }

    private func eachTriangle(_ body: (SIMD3<Float>, SIMD3<Float>, SIMD3<Float>) -> Void) {
        for tile in tiles {
            for index in stride(from: 0, to: tile.indices.count - 2, by: 3) {
                body(tile.vertices[Int(tile.indices[index])], tile.vertices[Int(tile.indices[index + 1])],
                     tile.vertices[Int(tile.indices[index + 2])])
            }
        }
    }

    private static func sample(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ c: SIMD3<Float>, floor: Float,
                               _ body: (SIMD3<Float>) -> Void) {
        let low = min(a.y, b.y, c.y) - floor, high = max(a.y, b.y, c.y) - floor
        guard high >= firstStep, low < firstStep + step * Float(steps) else { return }
        let ab = b - a, ac = c - a
        let longest = max(simd_length(ab), simd_length(ac), simd_length(c - b))
        // Un vertice impazzito a chilometri di distanza non deve costare minuti.
        guard longest < 40 else { return }
        let parts = max(1, Int((longest / 0.07).rounded(.up)))
        for i in 0...parts {
            for j in 0...(parts - i) { body(a + ab * (Float(i) / Float(parts)) + ac * (Float(j) / Float(parts))) }
        }
    }

    private static func cell(_ point: SIMD2<Float>) -> SIMD2<Int32> {
        SIMD2<Int32>(Int32((point.x / coverCell).rounded()), Int32((point.y / coverCell).rounded()))
    }
    private static func block(_ point: SIMD3<Float>) -> SIMD3<Int32> {
        let scaled = point / blockSide
        return SIMD3<Int32>(Int32(scaled.x.rounded(.down)), Int32(scaled.y.rounded(.down)), Int32(scaled.z.rounded(.down)))
    }
    private static func around(_ cell: SIMD2<Int32>, _ radius: Int32) -> [SIMD2<Int32>] {
        var result: [SIMD2<Int32>] = []
        for dz in -radius...radius { for dx in -radius...radius { result.append(SIMD2<Int32>(cell.x &+ dx, cell.y &+ dz)) } }
        return result
    }
    private static func precedes(_ first: SIMD2<Int32>, _ second: SIMD2<Int32>) -> Bool {
        first.x != second.x ? first.x < second.x : first.y < second.y
    }
}

private extension GhostGate {
    /// Da dove deve restare libera la vista: la soglia di una porta, il davanzale di una finestra.
    var lowest: Float { kind == .door ? 0.1 : max(0.1, bottom - 0.1) }

    /// Lo spazio in cui il fantasma entra. Una tenda o un'anta chiusa li' lo nasconderebbero proprio mentre esce.
    func frees(_ point: SIMD3<Float>) -> Bool {
        let offset = point - center
        let ahead = simd_dot(offset, normal)
        let aside = simd_dot(offset, SIMD3<Float>(normal.z, 0, -normal.x))
        return ahead > -0.3 && ahead < Ghost.emergeDepth + 0.25 && abs(aside) < width / 2 + 0.05
            && offset.y > lowest && offset.y < top + 0.3
    }
}
