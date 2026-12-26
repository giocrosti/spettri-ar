import Foundation
import simd

/// Gli ingressi li ha scelti chi gioca e in casa ci cammina: se la mappa dice che da li' non si arriva,
/// e' la mappa a sbagliare. Una porta stretta, una tenda, un corridoio mai inquadrato bastano a spezzarla.
public extension FloorPlan {
    /// Mezza larghezza di un varco: abbastanza per la griglia larga delle strade.
    private static let gap: Float = 0.25

    /// La stessa pianta, coi varchi che mancano perche' da ogni punto si arrivi a tutti gli altri.
    /// Dove una strada c'e' gia' non cambia niente. Se no si passa dove la mappa e' meno sicura del muro:
    /// prima fra stipiti troppo vicini, poi dove nessuno ha guardato, e solo alla fine attraverso una parete.
    func linked(_ spots: [SIMD2<Float>]) -> FloorPlan {
        guard bounds != nil else { return self }
        var plan = self
        let known = spots.filter { $0.x.isFinite && $0.y.isFinite }
        for spot in known {
            plan.grow(to: spot)
            plan.open(spot, radius: Self.gap)
        }
        guard let home = known.first else { return self }
        func routes() -> HouseRoutes {
            var routes = HouseRoutes(plan: plan)
            routes.aim(at: home)
            return routes
        }
        var joined = routes()
        for spot in known.dropFirst() {
            for attempt in 0..<2 where !joined.joins(spot) {
                for point in plan.breach(from: spot, to: { joined.joins($0) }) where attempt > 0 || plan.kind(point) == .wall {
                    // Al secondo giro si allarga anche una fessura libera, troppo stretta per la griglia delle strade.
                    plan.open(point, radius: Self.gap)
                }
                joined = routes()
            }
        }
        return plan
    }

    /// Il cammino che smentisce la mappa il meno possibile.
    private func breach(from start: SIMD2<Float>, to arrived: (SIMD2<Float>) -> Bool) -> [SIMD2<Float>] {
        guard let first = index(start), let bounds else { return [] }
        let (width, height) = size
        // Per cella di dieci centimetri. Una parete costa piu' di qualunque giro dentro casa.
        func cost(_ x: Int, _ z: Int) -> Int? {
            let place = center(x, z)
            // Oltre il bordo della casa la griglia delle strade non arriva.
            guard place.x >= bounds.low.x, place.y >= bounds.low.y, place.x <= bounds.high.x, place.y <= bounds.high.y else { return nil }
            switch barrier(x, z) {
            case .none: return 1
            case .squeeze: return 10
            case .gate: return 25
            case .unseen: return 40
            case .solid: return 100
            }
        }
        let span = 100 * 14 + 1
        var buckets = [[Int]](repeating: [], count: span)
        var totals = [Int](repeating: .max, count: width * height)
        var parents = [Int](repeating: -1, count: width * height)
        let origin = first.z * width + first.x
        totals[origin] = 0
        buckets[0].append(origin)
        var pending = 1
        var level = 0
        while pending > 0 {
            let ready = buckets[level % span]
            buckets[level % span].removeAll(keepingCapacity: true)
            pending -= ready.count
            for cell in ready where totals[cell] == level {
                let x = cell % width, z = cell / width
                if arrived(center(x, z)) {
                    var trail = [cell]
                    while let last = trail.last, parents[last] >= 0 { trail.append(parents[last]) }
                    return trail.map { center($0 % width, $0 / width) }
                }
                for dz in -1...1 {
                    for dx in -1...1 where dx != 0 || dz != 0 {
                        let nx = x + dx, nz = z + dz
                        guard nx >= 0, nz >= 0, nx < width, nz < height, let price = cost(nx, nz) else { continue }
                        let next = nz * width + nx
                        let total = level + price * (dx != 0 && dz != 0 ? 14 : 10)
                        guard total < totals[next] else { continue }
                        totals[next] = total
                        parents[next] = cell
                        buckets[total % span].append(next)
                        pending += 1
                    }
                }
            }
            level += 1
        }
        return []
    }
}
