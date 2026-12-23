import Dispatch
import Foundation
import simd

/// Posa del corpo invisibile che sta sotto il lenzuolo. Le mani sono in
/// coordinate locali, con +Z davanti al fantasma e l'origine sul pavimento.
public struct GhostPose: Sendable, Equatable {
    public var position: SIMD3<Float>
    public var yaw: Float
    public var lean: Float
    public var leftHand: SIMD3<Float>
    public var rightHand: SIMD3<Float>
    /// Uno per tutti, meno per i fantasmini.
    public var scale: Float = 1

    public init(position: SIMD3<Float> = .zero, yaw: Float = 0, lean: Float = 0,
                leftHand: SIMD3<Float> = [-0.30, 0.95, 0.20],
                rightHand: SIMD3<Float> = [0.30, 0.92, 0.20]) {
        self.position = position
        self.yaw = yaw
        self.lean = lean
        self.leftHand = leftHand
        self.rightHand = rightHand
    }

    public func world(_ local: SIMD3<Float>) -> SIMD3<Float> {
        // Il busto si inclina attorno alle anche, l'orlo resta dov'e'.
        let height: Float = local.y - 0.8
        let leanCos: Float = cos(lean), leanSin: Float = sin(lean)
        let yawCos: Float = cos(yaw), yawSin: Float = sin(yaw)
        let y: Float = 0.8 + height * leanCos - local.z * leanSin
        let z: Float = local.z * leanCos + height * leanSin
        let x: Float = local.x * yawCos + z * yawSin
        let depth: Float = z * yawCos - local.x * yawSin
        return position + SIMD3<Float>(x, y, depth) * scale
    }

    /// La stessa posa in un mondo ingrandito, dove il fantasmino e' alto come gli altri: cosi' la
    /// stoffa ha una taglia sola, e a rimpicciolirla ci pensa chi disegna.
    public var enlarged: GhostPose {
        var pose = self
        pose.position /= scale
        pose.scale = 1
        return pose
    }
}

/// Lenzuolo simulato a posizioni: una griglia di punti legati fra loro che cade
/// su testa, spalle e braccia. Pieghe, ritardo nelle virate e afflosciamento
/// finale nascono dalla simulazione, non da animazioni registrate.
public struct GhostCloth: Sendable {
    public struct Anchor: Sendable, Equatable {
        public let cell: Int
        public let u: Float
        public let v: Float
    }

    private struct Link: Sendable {
        let a: Int
        let b: Int
        let length: Float
        let stretch: Float
        let compress: Float
        let order: Float
    }

    private struct Shape: Sendable {
        var positions: [SIMD3<Float>]
        var normals: [SIMD3<Float>]
    }

    private struct Capsule: Sendable {
        var a: SIMD3<Float>
        var b: SIMD3<Float>
        var radius: Float
    }

    public static let headCenter = SIMD3<Float>(0, 1.50, 0.03)
    public static let sheetExtent: Float = 1.35
    /// Quanto resta della larghezza naturale. Si stringe la figura gia' simulata:
    /// rimpicciolendo corpo e stoffa l'orlo si riapre e il guadagno sparisce.
    public static let slimness: Float = 0.8
    /// Passo della stoffa. Meta' dei fotogrammi: quelli in mezzo li riempie `present`.
    /// Con passi piu' corti e' piu' rigida e si allarga, oltre a costare il doppio.
    public static let tick: Float = 1.0 / 30
    private static let headRadius: Float = 0.158
    private static let substeps = 5
    private static let maxSpeed: Float = 4

    public let side: Int
    public let rest: [SIMD2<Float>]
    public let triangles: [UInt32]
    public private(set) var positions: [SIMD3<Float>]
    public private(set) var normals: [SIMD3<Float>]
    public private(set) var collapsed = false
    /// Le ultime due forme calcolate, fra cui si muove quella mostrata.
    private var earlier: Shape
    private var latest: Shape
    /// La stoffa come la vede la simulazione, prima di essere stretta.
    private var simulated: [SIMD3<Float>]
    private var previous: [SIMD3<Float>]
    private var velocities: [SIMD3<Float>]
    /// Punti che seguono la testa, con la loro posizione locale.
    private let pins: [(cell: Int, local: SIMD3<Float>)]
    /// Zero per i punti legati alla testa, uno per gli altri.
    private let freedom: [Float]
    private let links: [Link]
    /// Senza i legami fra due punti fissi, che non correggono niente.
    private let livingLinks: [Link]
    private var body: [Capsule]
    private var pose: GhostPose
    private var time: Float = 0

    public init(side requested: Int = 31, pose: GhostPose) {
        let side = max(9, requested)
        self.side = side
        self.pose = pose
        let count = side * side
        var rest = [SIMD2<Float>](repeating: .zero, count: count)
        var points = [SIMD3<Float>](repeating: .zero, count: count)
        var pins: [(cell: Int, local: SIMD3<Float>)] = []
        var freedom = [Float](repeating: 1, count: count)
        let radius = Self.headRadius
        let head = Self.headCenter
        let dome = radius * 1.35

        for j in 0..<side {
            for i in 0..<side {
                let k = j * side + i
                let a: Float = 2 * Float(i) / Float(side - 1) - 1
                let b: Float = 2 * Float(j) / Float(side - 1) - 1
                let roundA: Float = a * (1 - b * b / 2).squareRoot()
                let roundB: Float = b * (1 - a * a / 2).squareRoot()
                // Fra quadrato e cerchio: angoli che pendono, ma non a punta.
                var point = SIMD2<Float>(roundA, roundB) * 0.6 + SIMD2<Float>(a, b) * 0.4
                point *= 1.24
                let noise = Self.noise(i, j)
                if max(abs(a), abs(b)) > 0.99 { point *= 1 - 0.07 * noise }
                rest[k] = point

                let r = simd_length(point)
                let angle: Float = atan2(point.x, point.y)
                let sine: Float = sin(angle), cosine: Float = cos(angle)
                let brow: Float = sin(1.35), crown: Float = cos(1.35)
                let spread: Float
                let height: Float
                if r < dome {
                    spread = sin(r / radius) * radius
                    height = head.y + cos(r / radius) * radius
                } else {
                    let drop = r - dome
                    let fold: Float = 1 + 0.16 * sin(angle * 9 + noise * 0.6)
                    spread = brow * radius + drop * 0.27 * fold
                    height = head.y + crown * radius - drop * 0.96
                }
                points[k] = pose.world(SIMD3<Float>(sine * spread * 1.15, height, cosine * spread))

                // Calotta e volto seguono la testa: senza, una piega copre gli occhi.
                let face = abs(angle) < 1.05 && r < 0.40 - 0.10 * abs(angle)
                if r < 0.19 || face {
                    let arc = min(r / radius, 1.62)
                    let below = max(0, r - 1.62 * radius)
                    let out: Float = sin(arc) * radius - below * 0.10
                    let level: Float = head.y + cos(arc) * radius - below * 0.99
                    pins.append((k, SIMD3<Float>(sine * out * 0.93, level, head.z + cosine * out * 1.04)))
                    freedom[k] = 0
                }
            }
        }

        var links: [Link] = []
        links.reserveCapacity(count * 6)
        func link(_ i: Int, _ j: Int, _ x: Int, _ y: Int, _ stiffness: Float) {
            guard i >= 0, x >= 0, i < side, j < side, x < side, y < side else { return }
            let a = j * side + i
            let b = y * side + x
            links.append(Link(a: a, b: b, length: simd_distance(rest[a], rest[b]),
                              stretch: stiffness, compress: stiffness * 0.45,
                              order: min(simd_length(rest[a]), simd_length(rest[b]))))
        }
        for j in 0..<side {
            for i in 0..<side {
                link(i, j, i + 1, j, 1)
                link(i, j, i, j + 1, 1)
                link(i, j, i + 1, j + 1, 0.6)
                link(i + 1, j, i, j + 1, 0.6)
                link(i, j, i + 2, j, 0.06)
                link(i, j, i, j + 2, 0.06)
            }
        }
        // Dalla testa verso l'orlo: il peso si propaga in poche iterazioni.
        links.sort { ($0.order, $0.a, $0.b) < ($1.order, $1.a, $1.b) }

        var triangles: [UInt32] = []
        for j in 0..<(side - 1) {
            for i in 0..<(side - 1) {
                let edge = min(min(i, j), min(side - 2 - i, side - 2 - j))
                if edge < 1 && Self.noise(i + 9, j + 2) < 0.42 { continue }
                if edge < 2 && Self.noise(i / 2 + 7, j / 2 + 3) < 0.10 { continue }
                let a = UInt32(j * side + i)
                let c = a + UInt32(side)
                triangles += [a, c, a + 1, a + 1, c, c + 1]
            }
        }

        self.rest = rest
        self.positions = points
        self.simulated = points
        self.previous = points
        self.velocities = [SIMD3<Float>](repeating: .zero, count: count)
        self.normals = [SIMD3<Float>](repeating: [0, 1, 0], count: count)
        self.pins = pins
        self.freedom = freedom
        self.links = links
        self.livingLinks = links.filter { freedom[$0.a] + freedom[$0.b] > 0 }
        self.triangles = triangles
        self.body = Self.capsules(pose)
        self.earlier = Shape(positions: points, normals: normals)
        self.latest = earlier
        refresh()
        earlier = latest
    }

    /// Il corpo svanisce: resta un lenzuolo vuoto che cade.
    public mutating func collapse() { collapsed = true }

    /// Spinta locale del proiettile, attenuata con la distanza dal foro.
    public mutating func push(at point: SIMD3<Float>, velocity: SIMD3<Float>, radius: Float = 0.24) {
        guard radius > 0 else { return }
        let wide = point + sideways(point, 1 / Self.slimness - 1)
        for k in simulated.indices {
            let distance = simd_distance(simulated[k], wide)
            guard distance < radius else { continue }
            velocities[k] += velocity * (1 - distance / radius)
        }
    }

    public mutating func step(_ dt: Float, pose next: GhostPose, floor: Float) {
        guard dt.isFinite, dt > 0 else { return }
        let h = min(dt, 1.0 / 30) / Float(Self.substeps)
        let target = Self.capsules(next)
        // Copie locali: i buffer mutabili non possono convivere con altri accessi a self.
        var x = simulated
        var p = previous
        var v = velocities
        simulated = []
        previous = []
        velocities = []
        let settings = Step(h: h, clock: time, dead: collapsed, from: pose, to: next, floor: floor)
        x.withUnsafeMutableBufferPointer { x in
            p.withUnsafeMutableBufferPointer { p in
                v.withUnsafeMutableBufferPointer { v in
                    Self.advance(settings, x: x, p: p, v: v, rest: rest, pins: pins, freedom: freedom,
                                 links: collapsed ? links : livingLinks, start: body, target: target)
                }
            }
        }
        simulated = x
        previous = p
        velocities = v
        time += h * Float(Self.substeps)
        body = target
        pose = next
        earlier = latest
        refresh()
    }

    /// Forma da mostrare fra gli ultimi due passi: zero il penultimo, uno l'ultimo.
    public mutating func present(_ blend: Float) {
        let t = min(1, max(0, blend))
        for k in positions.indices {
            positions[k] = earlier.positions[k] + (latest.positions[k] - earlier.positions[k]) * t
            normals[k] = earlier.normals[k] + (latest.normals[k] - earlier.normals[k]) * t
        }
    }

    /// Un passo per ogni lenzuolo, ognuno su un core: e' il conto piu' caro del fotogramma.
    public static func stepAll(_ cloths: inout [GhostCloth], dt: Float, poses: [GhostPose], floor: Float) {
        precondition(cloths.count == poses.count)
        guard cloths.count > 1 else {
            if !cloths.isEmpty { cloths[0].step(dt, pose: poses[0], floor: floor) }
            return
        }
        cloths.withUnsafeMutableBufferPointer { buffer in
            // Ogni indice tocca solo il proprio lenzuolo.
            nonisolated(unsafe) let sheets = buffer
            DispatchQueue.concurrentPerform(iterations: sheets.count) { index in
                sheets[index].step(dt, pose: poses[index], floor: floor)
            }
        }
    }

    /// Porta il lenzuolo di peso per gran parte del tragitto, prima del passo. Nel suo mondo
    /// ingrandito un fantasmino va piu' svelto di quanto la stoffa regga: resterebbe indietro.
    /// Le forme gia' mostrate non si toccano, o il movimento andrebbe a scatti.
    public mutating func lift(toward next: GhostPose, share: Float = 0.8) {
        let offset = (next.position - pose.position) * share
        for k in simulated.indices {
            simulated[k] += offset
            previous[k] += offset
        }
        pose.position += offset
        body = Self.capsules(pose)
    }

    /// Lo stesso lenzuolo, in quiete, spostato di peso su un'altra posa: serve a chi compare
    /// lontano dal suo ingresso senza aver mosso la stoffa fin li'.
    public func carried(to next: GhostPose) -> GhostCloth {
        var copy = self
        let turn = simd_quatf(angle: next.yaw - pose.yaw, axis: [0, 1, 0])
        let from = pose.position
        func place(_ point: SIMD3<Float>) -> SIMD3<Float> { turn.act(point - from) + next.position }
        copy.simulated = simulated.map(place)
        copy.previous = copy.simulated
        copy.velocities = velocities.map { _ in SIMD3<Float>.zero }
        copy.pose = next
        copy.body = Self.capsules(next)
        copy.refresh()
        copy.earlier = copy.latest
        return copy
    }

    /// Sfasa il vento: copie dello stesso lenzuolo ondeggerebbero all'unisono.
    public mutating func desynchronize(_ seconds: Float) { time += seconds }

    /// Spostamento lungo le spalle, in proporzione alla distanza dall'asse del corpo.
    private func sideways(_ point: SIMD3<Float>, _ amount: Float) -> SIMD3<Float> {
        let axis = SIMD3<Float>(cos(pose.yaw), 0, -sin(pose.yaw))
        return axis * (simd_dot(point - pose.position, axis) * amount)
    }

    /// Forma stretta e normali dell'ultimo passo.
    private mutating func refresh() {
        let axis = SIMD3<Float>(cos(pose.yaw), 0, -sin(pose.yaw))
        let center = pose.position
        for k in simulated.indices {
            let point = simulated[k]
            positions[k] = point + axis * (simd_dot(point - center, axis) * (Self.slimness - 1))
        }
        updateNormals()
        latest = Shape(positions: positions, normals: normals)
    }

    private struct Step {
        let h: Float
        let clock: Float
        let dead: Bool
        let from: GhostPose
        let to: GhostPose
        let floor: Float
    }

    private static func advance(_ step: Step, x: UnsafeMutableBufferPointer<SIMD3<Float>>,
                                p: UnsafeMutableBufferPointer<SIMD3<Float>>,
                                v: UnsafeMutableBufferPointer<SIMD3<Float>>,
                                rest: [SIMD2<Float>], pins: [(cell: Int, local: SIMD3<Float>)], freedom: [Float],
                                links: [Link], start: [Capsule], target: [Capsule]) {
        let h = step.h, dead = step.dead, floor = step.floor
        let gravity: Float = dead ? -7.5 : -6
        let drag: Float = (dead ? 0.9 : 1.5) * h
        let count = x.count
        let inverseStep = 1 / h
        // Vento e testa si calcolano una volta per passo: seni e coseni pesavano
        // quanto i legami, e in un trentesimo di secondo cambiano appena.
        let wind = rest.map { r -> SIMD3<Float> in
            let phaseX: Float = step.clock * 1.3 + r.y * 4 + r.x * 2
            let phaseY: Float = step.clock * 1.7 + r.x * 3 - r.y * 3
            let phaseZ: Float = step.clock * 1.05 + r.x * 5
            return SIMD3<Float>(0.42 * sin(phaseX), 0.25 * sin(phaseY), 0.42 * sin(phaseZ))
        }
        let held: [(cell: Int, from: SIMD3<Float>, to: SIMD3<Float>)] = dead ? [] : pins.map { pin in
            (cell: pin.cell, from: step.from.world(pin.local), to: step.to.world(pin.local))
        }
        let weights = dead ? [Float](repeating: 1, count: count) : freedom
        var colliders = target
        wind.withUnsafeBufferPointer { wind in
        weights.withUnsafeBufferPointer { weights in
        links.withUnsafeBufferPointer { links in
        colliders.withUnsafeMutableBufferPointer { colliders in
            for substep in 1...Self.substeps {
                let fraction = Float(substep) / Float(Self.substeps)
                for index in 0..<colliders.count {
                    colliders[index].a = start[index].a + (target[index].a - start[index].a) * fraction
                    colliders[index].b = start[index].b + (target[index].b - start[index].b) * fraction
                    colliders[index].radius = target[index].radius + 0.010
                }

                for k in 0..<count {
                    var speed = v[k]
                    speed += (wind[k] - speed) * drag
                    speed.y += gravity * h
                    p[k] = x[k]
                    x[k] += speed * h
                }
                for pin in held { x[pin.cell] = pin.from + (pin.to - pin.from) * fraction }

                for _ in 0..<2 {
                    for index in 0..<links.count {
                        let link = links[index]
                        let freeA = weights[link.a], freeB = weights[link.b]
                        let delta = x[link.b] - x[link.a]
                        let distance = max(1e-6, simd_length(delta))
                        let stiffness = distance < link.length ? link.compress : link.stretch
                        let correction = delta * ((distance - link.length) * stiffness / (distance * (freeA + freeB)))
                        x[link.a] += correction * freeA
                        x[link.b] -= correction * freeB
                    }
                }

                for k in 0..<count {
                    if !dead && weights[k] > 0 {
                        for index in 0..<colliders.count {
                            let capsule = colliders[index]
                            let axis = capsule.b - capsule.a
                            let offset = x[k] - capsule.a
                            let squared = simd_length_squared(axis)
                            let t = squared > 1e-9 ? min(1, max(0, simd_dot(offset, axis) / squared)) : 0
                            let away = offset - axis * t
                            let near = simd_length_squared(away)
                            // Quasi tutti i punti sono lontani: la radice solo per chi tocca.
                            guard near < capsule.radius * capsule.radius, near > 1e-12 else { continue }
                            let distance = near.squareRoot()
                            x[k] += away * ((capsule.radius - distance) / distance)
                            p[k] += (x[k] - p[k]) * 0.25
                        }
                    }
                    if x[k].y < floor + 0.008 {
                        x[k].y = floor + 0.008
                        p[k].x += (x[k].x - p[k].x) * 0.6
                        p[k].z += (x[k].z - p[k].z) * 0.6
                    }
                    var speed = (x[k] - p[k]) * inverseStep
                    let length = simd_length(speed)
                    // Una correzione brusca non deve diventare un'esplosione.
                    if length > Self.maxSpeed { speed *= Self.maxSpeed / length }
                    v[k] = speed
                }
            }
        }
        }
        }
        }
    }

    /// Porta la stoffa a riposo prima che il fantasma si veda.
    public mutating func settle(pose: GhostPose, floor: Float, seconds: Float = 1.5) {
        for _ in 0..<Int(max(0, seconds) / Self.tick) { step(Self.tick, pose: pose, floor: floor) }
    }

    public func anchor(at point: SIMD2<Float>) -> Anchor {
        var nearest = 0
        var best = Float.infinity
        for k in rest.indices {
            let distance = simd_distance_squared(rest[k], point)
            if distance < best { best = distance; nearest = k }
        }
        let column = nearest % side
        let row = nearest / side
        for (i, j) in [(column, row), (column - 1, row), (column, row - 1), (column - 1, row - 1)] {
            guard i >= 0, j >= 0, i < side - 1, j < side - 1 else { continue }
            let cell = j * side + i
            let e1 = rest[cell + 1] - rest[cell]
            let e2 = rest[cell + side] - rest[cell]
            let determinant = e1.x * e2.y - e1.y * e2.x
            guard abs(determinant) > 1e-9 else { continue }
            let q = point - rest[cell]
            let u = (q.x * e2.y - q.y * e2.x) / determinant
            let v = (e1.x * q.y - e1.y * q.x) / determinant
            if u > -0.05, u < 1.05, v > -0.05, v < 1.05 { return Anchor(cell: cell, u: u, v: v) }
        }
        return Anchor(cell: min(row, side - 2) * side + min(column, side - 2), u: 0, v: 0)
    }

    public func surface(_ anchor: Anchor, offset: Float) -> SIMD3<Float> {
        func blend(_ values: [SIMD3<Float>]) -> SIMD3<Float> {
            let k = anchor.cell
            let top = values[k] * (1 - anchor.u) + values[k + 1] * anchor.u
            let bottom = values[k + side] * (1 - anchor.u) + values[k + side + 1] * anchor.u
            return top * (1 - anchor.v) + bottom * anchor.v
        }
        return blend(positions) + blend(normals) * offset
    }

    /// Coordinate sul lenzuolo del punto piu' vicino, per lasciarci un foro.
    /// Il lato si sceglie da chi spara, o il buco finirebbe sulla schiena.
    public func sheetPoint(near point: SIMD3<Float>, facing direction: SIMD3<Float>) -> SIMD2<Float> {
        var nearest = 0
        var best = Float.infinity
        for k in positions.indices {
            let hidden: Float = simd_dot(normals[k], direction) > 0 ? 0.15 : 0
            let distance = simd_distance(positions[k], point) + hidden
            if distance < best { best = distance; nearest = k }
        }
        return rest[nearest]
    }

    /// Allungamento massimo dei legami strutturali, per i test.
    var worstStretch: Float {
        links.filter { $0.stretch == 1 }
            .map { simd_distance(simulated[$0.a], simulated[$0.b]) / $0.length }.max() ?? 1
    }

    private mutating func updateNormals() {
        for k in normals.indices { normals[k] = .zero }
        for index in stride(from: 0, to: triangles.count, by: 3) {
            let a = Int(triangles[index]), b = Int(triangles[index + 1]), c = Int(triangles[index + 2])
            let face = simd_cross(positions[b] - positions[a], positions[c] - positions[a])
            normals[a] += face
            normals[b] += face
            normals[c] += face
        }
        for k in normals.indices {
            let length = simd_length(normals[k])
            normals[k] = length > 1e-9 ? normals[k] / length : [0, 1, 0]
        }
    }

    private static func capsules(_ pose: GhostPose) -> [Capsule] {
        var result: [Capsule] = []
        func add(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ radius: Float) {
            result.append(Capsule(a: pose.world(a), b: pose.world(b), radius: radius))
        }
        add(headCenter, headCenter, 0.145)
        add([0, 1.40, 0], [0, 1.28, -0.01], 0.07)
        add([-0.155, 1.27, -0.01], [0.155, 1.27, -0.01], 0.075)
        add([0, 1.15, -0.01], [0, 0.75, -0.02], 0.135)
        for (sign, hand) in [(Float(-1), pose.leftHand), (Float(1), pose.rightHand)] {
            let shoulder = SIMD3<Float>(sign * 0.17, 1.27, 0)
            let elbow = SIMD3<Float>((shoulder.x + hand.x) / 2 + sign * 0.07,
                                     (shoulder.y + hand.y) / 2 - 0.07, hand.z * 0.42)
            add(shoulder, elbow, 0.05)
            add(elbow, hand, 0.043)
            add(hand, SIMD3<Float>(hand.x * 0.95, hand.y - 0.02, hand.z + 0.07), 0.052)
        }
        return result
    }

    static func noise(_ i: Int, _ j: Int) -> Float {
        var hash = UInt32(truncatingIfNeeded: i &* 374_761_393 &+ j &* 668_265_263)
        hash = (hash ^ (hash >> 13)) &* 1_274_126_177
        return Float(hash ^ (hash >> 16)) / Float(UInt32.max)
    }
}
