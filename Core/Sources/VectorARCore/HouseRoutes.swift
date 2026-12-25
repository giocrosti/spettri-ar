import Foundation
import simd

/// Le strade della casa verso il giocatore: una mappa sola delle distanze, che tutti i
/// fantasmi lontani discendono. Cercare un percorso per ciascuno da una stanza all'altra
/// costerebbe a ogni fantasma quello che cosi' si paga una volta per tutti.
public struct HouseRoutes: Sendable {
    public static let cell: Float = 0.2
    /// Sotto questo spostamento del giocatore le strade restano buone.
    private static let tolerance: Float = 0.4
    private static let unreached = Int32.max
    /// Costi per mezza cella: in mezzo al passaggio, rasente ai muri, attraverso un mobile.
    private static let open: Int32 = 2, tight: Int32 = 3, solid: Int32 = 10
    private static let straight: Int32 = 5, diagonal: Int32 = 7
    /// Il passo libero e dritto vale dieci, cioe' una cella.
    private static let metres: Float = cell / Float(open * straight)

    private let low: SIMD2<Int32>
    private let width: Int
    private let depth: Int
    /// Zero dove non si passa.
    private var costs: [Int32]
    /// Angoli percorribili ma separati dal resto: chi ci finisce non e' raggiungibile da nessuno.
    private var islands: [Bool]
    private var distances: [Int32]
    private var aimed: SIMD2<Float>?

    public init(plan: FloorPlan) {
        guard let bounds = plan.bounds else {
            low = SIMD2<Int32>(0, 0)
            width = 0
            depth = 0
            costs = []
            islands = []
            distances = []
            return
        }
        let first = SIMD2<Int32>(Int32((bounds.low.x / Self.cell).rounded(.down)), Int32((bounds.low.y / Self.cell).rounded(.down)))
        let last = SIMD2<Int32>(Int32((bounds.high.x / Self.cell).rounded(.up)), Int32((bounds.high.y / Self.cell).rounded(.up)))
        let width = Int(last.x - first.x) + 1
        let depth = Int(last.y - first.y) + 1
        var kinds = [FloorKind](repeating: .wall, count: width * depth)
        for z in 0..<depth {
            for x in 0..<width {
                let place = SIMD2<Float>(Float(Int(first.x) + x), Float(Int(first.y) + z)) * Self.cell
                kinds[z * width + x] = plan.kind(place)
            }
        }
        var costs = [Int32](repeating: 0, count: width * depth)
        for z in 0..<depth {
            for x in 0..<width {
                switch kinds[z * width + x] {
                case .wall: continue
                case .furniture: costs[z * width + x] = Self.solid
                case .free:
                    var beside = false
                    for dz in -1...1 {
                        for dx in -1...1 {
                            let nx = x + dx, nz = z + dz
                            guard nx >= 0, nz >= 0, nx < width, nz < depth else { continue }
                            if kinds[nz * width + nx] != .free { beside = true }
                        }
                    }
                    // Un po' piu' caro lungo i bordi: cosi' le porte si passano nel mezzo.
                    costs[z * width + x] = beside ? Self.tight : Self.open
                }
            }
        }
        low = first
        self.width = width
        self.depth = depth
        self.costs = costs
        islands = [Bool](repeating: false, count: width * depth)
        distances = [Int32](repeating: Self.unreached, count: width * depth)
    }

    /// Le strade di una partita: solo la parte di casa che comprende `home`, un ingresso. Una nicchia fra due
    /// mobili, presa per partenza perche' vicina al giocatore, farebbe sembrare irraggiungibile tutta la casa.
    public init(plan: FloorPlan, home: SIMD2<Float>) {
        self.init(plan: plan)
        aim(at: home)
        guard aimed != nil else { return }
        for index in costs.indices where costs[index] > 0 && distances[index] == Self.unreached {
            costs[index] = 0
            islands[index] = true
        }
        aimed = nil
        distances = [Int32](repeating: Self.unreached, count: width * depth)
    }

    /// Vero se da questo punto esatto c'e' strada, senza accontentarsi di una cella vicina oltre un muro.
    func joins(_ point: SIMD2<Float>) -> Bool {
        guard let cell = column(point), cell.x >= 0, cell.z >= 0, cell.x < width, cell.z < depth else { return false }
        return distances[cell.z * width + cell.x] != Self.unreached
    }

    /// Falso quando il giocatore sta dove la mappa crede che non si possa arrivare. Appoggiato a un muro va bene.
    public func holds(_ player: SIMD2<Float>) -> Bool {
        guard let cell = column(player), cell.x >= 0, cell.z >= 0, cell.x < width, cell.z < depth,
              !islands[cell.z * width + cell.x],
              let index = nearest(player, where: { costs[$0] > 0 }) else { return false }
        return simd_distance(place(index), player) <= 0.45
    }

    private func column(_ point: SIMD2<Float>) -> (x: Int, z: Int)? {
        let scaled = point / Self.cell
        guard abs(scaled.x) < 1e6, abs(scaled.y) < 1e6 else { return nil }
        return (Int(scaled.x.rounded()) - Int(low.x), Int(scaled.y.rounded()) - Int(low.y))
    }

    private func place(_ index: Int) -> SIMD2<Float> {
        SIMD2<Float>(Float(Int(low.x) + index % width), Float(Int(low.y) + index / width)) * Self.cell
    }

    /// La cella buona piu' vicina: chi sta appoggiato a un muro ricade su quella accanto.
    private func nearest(_ point: SIMD2<Float>, where good: (Int) -> Bool) -> Int? {
        guard let start = column(point) else { return nil }
        var best: Int?
        var closest = Float.infinity
        for dz in -4...4 {
            for dx in -4...4 {
                let x = start.x + dx, z = start.z + dz
                guard x >= 0, z >= 0, x < width, z < depth else { continue }
                let index = z * width + x
                guard good(index) else { continue }
                let distance = simd_distance(place(index), point)
                if distance < closest { closest = distance; best = index }
            }
        }
        return best
    }

    /// Un passo alla volta, senza concatenare `??`: con tre opzionali il compilatore si fermava al primo vuoto.
    private func start(near player: SIMD2<Float>) -> Int? {
        // Un mobile e' una buona partenza solo se accanto non c'e' pavimento libero.
        if let free = nearest(player, where: { costs[$0] == Self.open || costs[$0] == Self.tight }) { return free }
        if let furniture = nearest(player, where: { costs[$0] > 0 }) { return furniture }
        // Fuori dalla mappa si va almeno al bordo piu' vicino: fermarsi sarebbe peggio.
        var best: Int?
        var closest = Float.infinity
        for index in costs.indices where costs[index] > 0 {
            let distance = simd_distance(place(index), player)
            if distance < closest { closest = distance; best = index }
        }
        return best
    }

    /// Ricalcola le distanze quando il giocatore si e' spostato davvero.
    public mutating func aim(at player: SIMD2<Float>) {
        if let aimed, simd_distance(aimed, player) < Self.tolerance { return }
        guard let start = start(near: player) else { return }
        aimed = player
        var distances = [Int32](repeating: Self.unreached, count: width * depth)
        // Costi piccoli e interi: secchielli a giro invece di una coda ordinata.
        let span = Int(Self.solid * Self.diagonal) + 1
        var buckets = [[Int32]](repeating: [], count: span)
        distances[start] = 0
        buckets[0].append(Int32(start))
        var pending = 1
        var level = 0
        while pending > 0 {
            let slot = level % span
            let ready = buckets[slot]
            buckets[slot].removeAll(keepingCapacity: true)
            pending -= ready.count
            for item in ready {
                let index = Int(item)
                guard Int(distances[index]) == level else { continue }
                let x = index % width, z = index / width
                for dz in -1...1 {
                    for dx in -1...1 where dx != 0 || dz != 0 {
                        let nx = x + dx, nz = z + dz
                        guard nx >= 0, nz >= 0, nx < width, nz < depth else { continue }
                        let next = nz * width + nx
                        guard costs[next] > 0 else { continue }
                        let oblique = dx != 0 && dz != 0
                        // Niente diagonali che tagliano lo spigolo di un muro.
                        if oblique && (costs[z * width + nx] == 0 || costs[nz * width + x] == 0) { continue }
                        let total = Int32(level) + costs[next] * (oblique ? Self.diagonal : Self.straight)
                        guard total < distances[next] else { continue }
                        distances[next] = total
                        buckets[Int(total) % span].append(Int32(next))
                        pending += 1
                    }
                }
            }
            level += 1
        }
        self.distances = distances
    }

    /// Quanto manca al giocatore a piedi, in metri. Assente se non c'e' strada.
    public func distance(from point: SIMD2<Float>) -> Float? {
        guard aimed != nil, let index = nearest(point, where: { distances[$0] != Self.unreached }) else { return nil }
        return Float(distances[index]) * Self.metres
    }

    /// Il prossimo punto della strada, poco piu' avanti: di piu' taglierebbe gli spigoli.
    public func next(from point: SIMD2<Float>) -> SIMD2<Float>? {
        guard let aimed, var index = nearest(point, where: { distances[$0] != Self.unreached }) else { return nil }
        for _ in 0..<2 {
            let x = index % width, z = index / width
            var best = index
            for dz in -1...1 {
                for dx in -1...1 where dx != 0 || dz != 0 {
                    let nx = x + dx, nz = z + dz
                    guard nx >= 0, nz >= 0, nx < width, nz < depth else { continue }
                    if dx != 0 && dz != 0 && (costs[z * width + nx] == 0 || costs[nz * width + x] == 0) { continue }
                    let candidate = nz * width + nx
                    if distances[candidate] < distances[best] { best = candidate }
                }
            }
            index = best
        }
        return distances[index] == 0 ? aimed : place(index)
    }
}
