import Foundation
import simd

/// La pianta della casa ridotta a un disegno per la mappina: girata perche' i muri vengano dritti e
/// la casa piu' larga che alta, come lo schermo.
public struct MapSketch: Sendable, Equatable {
    public enum Mark: UInt8, Sendable { case outside, floor, furniture, wall }

    public let width: Int
    public let height: Int
    public let marks: [Mark]
    /// Metri coperti da un quadretto.
    public let step: Float
    private let turn: SIMD2<Float>
    private let origin: SIMD2<Float>

    /// `longest` sono i quadretti del lato lungo.
    public init?(plan: FloorPlan, longest: Int = 150) {
        let rooms = Self.rooms(plan)
        guard rooms.count > 20, longest > 10 else { return nil }
        // L'angolo che fa stare la casa nel rettangolo piu' piccolo e' quello dei suoi muri.
        var best: (area: Float, angle: Float, low: SIMD2<Float>, high: SIMD2<Float>)?
        for degrees in stride(from: Float(0), to: 90, by: 3) {
            let angle = degrees * .pi / 180
            let box = Self.bounds(rooms, SIMD2<Float>(cos(angle), sin(angle)))
            let size = box.high - box.low
            if size.x * size.y < (best?.area ?? .infinity) * 0.995 { best = (size.x * size.y, angle, box.low, box.high) }
        }
        guard let best else { return nil }
        var angle = best.angle
        var box = (low: best.low, high: best.high)
        if box.high.y - box.low.y > box.high.x - box.low.x {
            angle += .pi / 2
            box = Self.bounds(rooms, SIMD2<Float>(cos(angle), sin(angle)))
        }
        let turn = SIMD2<Float>(cos(angle), sin(angle))
        let margin: Float = 0.25
        let low = box.low - margin
        let size = box.high + margin - low
        let step = max(size.x, size.y) / Float(longest)
        guard step.isFinite, step > 0 else { return nil }
        let width = max(1, Int((size.x / step).rounded(.up)))
        let height = max(1, Int((size.y / step).rounded(.up)))
        let known = Set(rooms)
        var marks = [Mark](repeating: .outside, count: width * height)
        for row in 0..<height {
            for column in 0..<width {
                let flat = low + SIMD2<Float>(Float(column) + 0.5, Float(row) + 0.5) * step
                let world = Self.back(flat, turn)
                let kind = plan.kind(world)
                guard kind != .wall, known.contains(Self.snap(world)) else { continue }
                marks[row * width + column] = kind == .free ? .floor : .furniture
            }
        }
        // Il muro e' l'orlo delle stanze: quel che il LiDAR non ha visto resta vuoto.
        let thick = max(1, Int((0.12 / step).rounded()))
        var walled = marks
        for row in 0..<height {
            for column in 0..<width where marks[row * width + column] == .outside {
                search: for dz in -thick...thick {
                    for dx in -thick...thick {
                        let x = column + dx, z = row + dz
                        guard x >= 0, z >= 0, x < width, z < height else { continue }
                        if marks[z * width + x] != .outside { walled[row * width + column] = .wall; break search }
                    }
                }
            }
        }
        self.width = width
        self.height = height
        self.marks = walled
        self.step = step
        self.turn = turn
        origin = low
    }

    /// Dove cade un punto della casa sul disegno, da zero a uno. Fuori dalla casa si ferma sul bordo.
    public func place(_ point: SIMD3<Float>) -> SIMD2<Float> {
        let flat = Self.turned([point.x, point.z], turn) - origin
        let unit = flat / (SIMD2<Float>(Float(width), Float(height)) * step)
        return simd_clamp(unit, SIMD2<Float>(repeating: 0), SIMD2<Float>(repeating: 1))
    }

    /// Una direzione sul pavimento come angolo sul disegno: zero verso l'alto, positivo in senso orario.
    public func heading(_ direction: SIMD3<Float>) -> Float {
        let flat = Self.turned([direction.x, direction.z], turn)
        return atan2(flat.x, -flat.y)
    }

    private static func turned(_ point: SIMD2<Float>, _ turn: SIMD2<Float>) -> SIMD2<Float> {
        SIMD2<Float>(point.x * turn.x + point.y * turn.y, point.y * turn.x - point.x * turn.y)
    }

    private static func back(_ point: SIMD2<Float>, _ turn: SIMD2<Float>) -> SIMD2<Float> {
        SIMD2<Float>(point.x * turn.x - point.y * turn.y, point.x * turn.y + point.y * turn.x)
    }

    private static func snap(_ point: SIMD2<Float>) -> SIMD2<Int32> {
        SIMD2<Int32>(Int32((point.x / FloorPlan.cell).rounded()), Int32((point.y / FloorPlan.cell).rounded()))
    }

    private static func bounds(_ cells: [SIMD2<Int32>], _ turn: SIMD2<Float>) -> (low: SIMD2<Float>, high: SIMD2<Float>) {
        var low = SIMD2<Float>(repeating: .infinity)
        var high = -low
        for cell in cells {
            let point = turned(SIMD2<Float>(Float(cell.x), Float(cell.y)) * FloorPlan.cell, turn)
            low = simd_min(low, point)
            high = simd_max(high, point)
        }
        return (low, high)
    }

    /// Le celle dove si puo' stare, senza le briciole: un riflesso oltre una finestra allargherebbe la pianta.
    private static func rooms(_ plan: FloorPlan) -> [SIMD2<Int32>] {
        let (width, height) = plan.size
        var inside = [Bool](repeating: false, count: width * height)
        plan.forEachCell { x, z, kind in inside[z * width + x] = kind != .wall }
        var seen = [Bool](repeating: false, count: width * height)
        var result: [SIMD2<Int32>] = []
        for start in inside.indices where inside[start] && !seen[start] {
            var group = [start]
            seen[start] = true
            var next = 0
            while next < group.count {
                let cell = group[next]
                next += 1
                let x = cell % width, z = cell / width
                for (nx, nz) in [(x - 1, z), (x + 1, z), (x, z - 1), (x, z + 1)] {
                    guard nx >= 0, nz >= 0, nx < width, nz < height else { continue }
                    let other = nz * width + nx
                    if inside[other] && !seen[other] { seen[other] = true; group.append(other) }
                }
            }
            guard group.count >= 150 else { continue }
            for cell in group { result.append(snap(plan.center(cell % width, cell / width))) }
        }
        return result
    }
}
