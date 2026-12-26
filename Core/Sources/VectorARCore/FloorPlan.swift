import Foundation
import simd

/// La pianta della casa: che cosa c'e' in ogni punto del pavimento, calcolata una volta sola dalla mesh.
public struct FloorPlan: Sendable, Equatable {
    public static let cell: Float = 0.1

    public struct Wall: Codable, Sendable, Equatable {
        public var a: SIMD2<Float>
        public var b: SIMD2<Float>
        /// Un vetro grande: il LiDAR ci passa attraverso e la pianta crederebbe di poter uscire in giardino.
        /// Assente nelle case salvate prima della 0.12.2.
        public var glass: Bool?
        public init(a: SIMD2<Float>, b: SIMD2<Float>, glass: Bool? = nil) {
            self.a = a
            self.b = b
            self.glass = glass
        }
    }

    private static let margin: Float = 0.5
    // Un vertice impazzito a chilometri di distanza farebbe allocare una griglia enorme.
    private static let reach: Float = 100
    private static let spacing: Float = 0.09
    // Questi numeri riproducono una sfera di 0,18 m a 1,75, 0,62 e 1,25 m: la vecchia prova dal vivo.
    private static let tallBand: ClosedRange<Float> = 1.57...1.93
    private static let bodyBand: ClosedRange<Float> = 0.44...1.43
    private static let groundBand: ClosedRange<Float> = -0.45...1.75
    private static let bodyRadius: Float = 0.18
    private static let groundRadius: Float = 0.25
    private static let wallReach: Float = 0.15

    private struct Layers {
        var tall: [Bool]
        var body: [Bool]
        var ground: [Bool]
    }

    private struct Grid {
        let originX: Int
        let originZ: Int
        let width: Int
        let height: Int
    }

    public let floor: Float
    /// Metri quadri di celle libere.
    public let freeArea: Float
    private var grid0X: Int
    private var grid0Z: Int
    private var width: Int
    private var height: Int
    private var cells: [FloorKind]
    /// Che cosa rende muro ogni cella: serve a chi deve aprire un varco dove la mappa sbaglia.
    private var barriers: [Barrier]
    private var low: SIMD2<Float>
    private var high: SIMD2<Float>

    /// Dal piu' facile da smentire al piu' solido.
    enum Barrier: Sendable, Equatable {
        case none
        /// Libero, ma troppo vicino a un muro per starci: gli stipiti di una porta stretta.
        case squeeze
        /// Il vano di un ingresso scelto: da li' si entra in casa, non si esce per rientrare altrove.
        case gate
        /// Nessuno ci ha mai puntato il LiDAR.
        case unseen
        /// Li' c'e' davvero una superficie.
        case solid
    }

    public var bounds: (low: SIMD2<Float>, high: SIMD2<Float>)? {   // world x,z; nil if empty
        if cells.isEmpty { return nil }
        return (low: low, high: high)
    }

    public init(mesh: HouseMesh, floor: Float, walls: [Wall] = []) {
        self.floor = floor

        var lowest = SIMD2<Float>(Float.infinity, Float.infinity)
        var highest = SIMD2<Float>(-Float.infinity, -Float.infinity)
        for item in mesh.tiles {
            for point in item.vertices where FloorPlan.usable(point) {
                let flat = SIMD2<Float>(point.x, point.z)
                lowest = simd_min(lowest, flat)
                highest = simd_max(highest, flat)
            }
        }
        guard floor.isFinite, lowest.x <= highest.x, lowest.y <= highest.y else {
            grid0X = 0
            grid0Z = 0
            width = 0
            height = 0
            cells = []
            barriers = []
            low = SIMD2<Float>(0, 0)
            high = SIMD2<Float>(0, 0)
            freeArea = 0
            return
        }

        let firstX = Int(((lowest.x - FloorPlan.margin) / FloorPlan.cell).rounded(.down))
        let firstZ = Int(((lowest.y - FloorPlan.margin) / FloorPlan.cell).rounded(.down))
        let lastX = Int(((highest.x + FloorPlan.margin) / FloorPlan.cell).rounded(.up))
        let lastZ = Int(((highest.y + FloorPlan.margin) / FloorPlan.cell).rounded(.up))
        let grid = Grid(originX: firstX, originZ: firstZ, width: lastX - firstX + 1, height: lastZ - firstZ + 1)
        let count: Int = grid.width * grid.height

        var layers = Layers(tall: [Bool](repeating: false, count: count),
                            body: [Bool](repeating: false, count: count),
                            ground: [Bool](repeating: false, count: count))
        for item in mesh.tiles {
            var i = 0
            while i + 2 < item.indices.count {
                let a: SIMD3<Float> = item.vertices[Int(item.indices[i])]
                let b: SIMD3<Float> = item.vertices[Int(item.indices[i + 1])]
                let c: SIMD3<Float> = item.vertices[Int(item.indices[i + 2])]
                i += 3
                FloorPlan.sample(a, b, c, floor: floor, grid: grid, layers: &layers)
            }
        }

        let tall = FloorPlan.dilate(layers.tall, grid: grid, radius: FloorPlan.bodyRadius)
        let body = FloorPlan.dilate(layers.body, grid: grid, radius: FloorPlan.bodyRadius)
        let ground = FloorPlan.dilate(layers.ground, grid: grid, radius: FloorPlan.groundRadius)

        var kinds = [FloorKind](repeating: .wall, count: count)
        var barriers = [Barrier](repeating: .none, count: count)
        for n in 0..<count {
            // Senza suolo il LiDAR non ha mai guardato li': e' fuori casa.
            if tall[n] || !ground[n] {
                barriers[n] = layers.tall[n] ? .solid : ground[n] ? .squeeze : .unseen
                continue
            }
            kinds[n] = body[n] ? .furniture : .free
        }
        // Sotto una finestra o uno specchio il muro e' basso e sembrerebbe un mobile.
        for wall in walls { FloorPlan.reinforce(wall, grid: grid, kinds: &kinds) }
        for n in 0..<count where kinds[n] == .wall && barriers[n] == .none { barriers[n] = .solid }

        var free = 0
        for kind in kinds where kind == .free { free += 1 }

        grid0X = grid.originX
        grid0Z = grid.originZ
        width = grid.width
        height = grid.height
        cells = kinds
        self.barriers = barriers
        low = lowest
        high = highest
        freeArea = Float(free) * FloorPlan.cell * FloorPlan.cell
    }

    public func kind(_ point: SIMD2<Float>) -> FloorKind {   // outside the grid or non finite: .wall
        let scaled: SIMD2<Float> = point / FloorPlan.cell
        // Il confronto e' falso anche con NaN e infinito.
        guard abs(scaled.x) < 1e6, abs(scaled.y) < 1e6 else { return .wall }
        let i: Int = Int(scaled.x.rounded()) - grid0X
        let j: Int = Int(scaled.y.rounded()) - grid0Z
        guard i >= 0, j >= 0, i < width, j < height else { return .wall }
        return cells[j * width + i]
    }

    /// Il contenuto della griglia, una cella per volta, per chi deve disegnarla.
    func forEachCell(_ body: (_ x: Int, _ z: Int, _ kind: FloorKind) -> Void) {
        for j in 0..<height {
            for i in 0..<width { body(i, j, cells[j * width + i]) }
        }
    }
    var size: (width: Int, height: Int) { (width, height) }
    func center(_ x: Int, _ z: Int) -> SIMD2<Float> { SIMD2<Float>(Float(x + grid0X), Float(z + grid0Z)) * FloorPlan.cell }

    func barrier(_ x: Int, _ z: Int) -> Barrier { barriers[z * width + x] }
    /// La cella di un punto, se sta nella griglia.
    func index(_ point: SIMD2<Float>) -> (x: Int, z: Int)? {
        let scaled: SIMD2<Float> = point / FloorPlan.cell
        guard abs(scaled.x) < 1e6, abs(scaled.y) < 1e6 else { return nil }
        let i: Int = Int(scaled.x.rounded()) - grid0X
        let j: Int = Int(scaled.y.rounded()) - grid0Z
        return i >= 0 && j >= 0 && i < width && j < height ? (i, j) : nil
    }

    /// Toglie il muro attorno a un punto. I mobili restano: si attraversano gia'.
    mutating func open(_ point: SIMD2<Float>, radius: Float) {
        guard let middle = index(point) else { return }
        let span = Int((radius / FloorPlan.cell).rounded(.up))
        for j in max(0, middle.z - span)...min(height - 1, middle.z + span) {
            for i in max(0, middle.x - span)...min(width - 1, middle.x + span) {
                let n: Int = j * width + i
                guard cells[n] == .wall, simd_distance(center(i, j), point) <= radius else { continue }
                cells[n] = .free
                barriers[n] = .none
            }
        }
    }

    /// La pianta coi vani degli ingressi chiusi: i fantasmi nascono gia' dentro, e senza questo il piu'
    /// lontano faceva il giro dal giardino passando per la vetrata accanto.
    public func closing(_ gates: [GhostGate]) -> FloorPlan {
        var plan = self
        for gate in gates {
            let middle = SIMD2<Float>(gate.center.x, gate.center.z)
            let normal = SIMD2<Float>(gate.normal.x, gate.normal.z)
            let reach = Int(((gate.width / 2 + 0.3) / FloorPlan.cell).rounded(.up))
            guard let home = plan.index(middle) else { continue }
            for j in max(0, home.z - reach)...min(plan.height - 1, home.z + reach) {
                for i in max(0, home.x - reach)...min(plan.width - 1, home.x + reach) {
                    let offset = plan.center(i, j) - middle
                    let ahead = simd_dot(offset, normal)
                    let aside = abs(offset.x * normal.y - offset.y * normal.x)
                    let n: Int = j * plan.width + i
                    guard abs(ahead) <= 0.15, aside <= gate.width / 2 + 0.1, plan.cells[n] != .wall else { continue }
                    plan.cells[n] = .wall
                    plan.barriers[n] = .gate
                }
            }
        }
        return plan
    }

    /// Allarga la griglia fin oltre un punto: chi gioca puo' entrare dove nessuno ha mappato.
    mutating func grow(to point: SIMD2<Float>) {
        guard !cells.isEmpty, FloorPlan.usable([point.x, 0, point.y]) else { return }
        let lowest: SIMD2<Float> = simd_min(low, point - FloorPlan.margin)
        let highest: SIMD2<Float> = simd_max(high, point + FloorPlan.margin)
        guard lowest != low || highest != high else { return }
        let firstX: Int = min(grid0X, Int(((lowest.x - FloorPlan.margin) / FloorPlan.cell).rounded(.down)))
        let firstZ: Int = min(grid0Z, Int(((lowest.y - FloorPlan.margin) / FloorPlan.cell).rounded(.down)))
        let lastX: Int = max(grid0X + width - 1, Int(((highest.x + FloorPlan.margin) / FloorPlan.cell).rounded(.up)))
        let lastZ: Int = max(grid0Z + height - 1, Int(((highest.y + FloorPlan.margin) / FloorPlan.cell).rounded(.up)))
        let wide: Int = lastX - firstX + 1
        let deep: Int = lastZ - firstZ + 1
        var kinds = [FloorKind](repeating: .wall, count: wide * deep)
        var limits = [Barrier](repeating: .unseen, count: wide * deep)
        for j in 0..<height {
            for i in 0..<width {
                let n: Int = (j + grid0Z - firstZ) * wide + i + grid0X - firstX
                kinds[n] = cells[j * width + i]
                limits[n] = barriers[j * width + i]
            }
        }
        grid0X = firstX
        grid0Z = firstZ
        width = wide
        height = deep
        cells = kinds
        barriers = limits
        low = lowest
        high = highest
    }

    private static func usable(_ point: SIMD3<Float>) -> Bool {
        // Falso anche con NaN.
        abs(point.x) <= reach && abs(point.y) <= reach && abs(point.z) <= reach
    }

    private static func sample(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ c: SIMD3<Float>,
                               floor: Float, grid: Grid, layers: inout Layers) {
        guard usable(a), usable(b), usable(c) else { return }
        let bottom: Float = min(a.y, min(b.y, c.y)) - floor
        let top: Float = max(a.y, max(b.y, c.y)) - floor
        // Soffitti e sotterranei non contano: saltarli risparmia quasi tutto il lavoro.
        if top < groundBand.lowerBound || bottom > tallBand.upperBound { return }

        let ab: SIMD3<Float> = b - a
        let ac: SIMD3<Float> = c - a
        let longest: Float = max(simd_length(ab), max(simd_length(ac), simd_length(c - b)))
        let steps: Int = max(1, Int((longest / spacing).rounded(.up)))
        let step: Float = 1 / Float(steps)
        for i in 0...steps {
            let along: SIMD3<Float> = a + ab * (Float(i) * step)
            for j in 0...(steps - i) {
                let point: SIMD3<Float> = along + ac * (Float(j) * step)
                mark(point, floor: floor, grid: grid, layers: &layers)
            }
        }
        let centroid: SIMD3<Float> = (a + b + c) / Float(3)
        mark(centroid, floor: floor, grid: grid, layers: &layers)
    }

    private static func mark(_ point: SIMD3<Float>, floor: Float, grid: Grid, layers: inout Layers) {
        let i: Int = Int((point.x / cell).rounded()) - grid.originX
        let j: Int = Int((point.z / cell).rounded()) - grid.originZ
        guard i >= 0, j >= 0, i < grid.width, j < grid.height else { return }
        let n: Int = j * grid.width + i
        let lift: Float = point.y - floor
        if tallBand.contains(lift) { layers.tall[n] = true }
        if bodyBand.contains(lift) { layers.body[n] = true }
        if groundBand.contains(lift) { layers.ground[n] = true }
    }

    /// Allarga ogni cella segnata di un disco di raggio dato.
    private static func dilate(_ layer: [Bool], grid: Grid, radius: Float) -> [Bool] {
        let span = Int((radius / cell).rounded(.up))
        var offsets: [(x: Int, z: Int)] = []
        for dz in -span...span {
            for dx in -span...span {
                let squared: Float = Float(dx * dx + dz * dz) * cell * cell
                if squared <= radius * radius + 1e-6 { offsets.append((x: dx, z: dz)) }
            }
        }
        var result = [Bool](repeating: false, count: layer.count)
        for j in 0..<grid.height {
            for i in 0..<grid.width where layer[j * grid.width + i] {
                for offset in offsets {
                    let x: Int = i + offset.x
                    let z: Int = j + offset.z
                    if x >= 0 && z >= 0 && x < grid.width && z < grid.height {
                        result[z * grid.width + x] = true
                    }
                }
            }
        }
        return result
    }

    /// I mobili a ridosso di un muro noto diventano muro. Si guarda solo il riquadro del segmento.
    private static func reinforce(_ wall: Wall, grid: Grid, kinds: inout [FloorKind]) {
        let limit: Float = 2 * reach
        guard abs(wall.a.x) <= limit, abs(wall.a.y) <= limit,
              abs(wall.b.x) <= limit, abs(wall.b.y) <= limit else { return }
        let lower: SIMD2<Float> = simd_min(wall.a, wall.b)
        let upper: SIMD2<Float> = simd_max(wall.a, wall.b)
        let fromX: Int = max(0, Int(((lower.x - wallReach) / cell).rounded(.down)) - grid.originX)
        let fromZ: Int = max(0, Int(((lower.y - wallReach) / cell).rounded(.down)) - grid.originZ)
        let toX: Int = min(grid.width - 1, Int(((upper.x + wallReach) / cell).rounded(.up)) - grid.originX)
        let toZ: Int = min(grid.height - 1, Int(((upper.y + wallReach) / cell).rounded(.up)) - grid.originZ)
        guard fromX <= toX, fromZ <= toZ else { return }

        let line: SIMD2<Float> = wall.b - wall.a
        let lengthSquared: Float = simd_length_squared(line)
        for j in fromZ...toZ {
            for i in fromX...toX {
                let n: Int = j * grid.width + i
                if kinds[n] == .wall || (kinds[n] == .free && wall.glass != true) { continue }
                let worldX: Float = Float(i + grid.originX) * cell
                let worldZ: Float = Float(j + grid.originZ) * cell
                let point = SIMD2<Float>(worldX, worldZ)
                var t: Float = 0
                if lengthSquared > 0 {
                    t = min(max(simd_dot(point - wall.a, line) / lengthSquared, 0), 1)
                }
                let nearest: SIMD2<Float> = wall.a + line * t
                if simd_distance(point, nearest) <= wallReach { kinds[n] = .wall }
            }
        }
    }
}
