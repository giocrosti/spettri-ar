import Foundation
import simd

/// Porta o finestra scelta dal giocatore. Si definisce mirando i due stipiti:
/// il vetro e un vano aperto non danno al LiDAR una superficie affidabile.
public struct GhostGate: Sendable, Equatable {
    public enum Kind: String, CaseIterable, Sendable { case door, window }

    public let kind: Kind
    /// Centro del varco, alla quota del pavimento.
    public let center: SIMD3<Float>
    /// Orizzontale, rivolta verso la stanza.
    public let normal: SIMD3<Float>
    public let width: Float
    /// Altezza da cui esce il fantasma. Zero per una porta.
    public let sill: Float

    public init?(kind: Kind, first: SIMD3<Float>, second: SIMD3<Float>, viewer: SIMD3<Float>, floor: Float) {
        let values = [first.x, first.y, first.z, second.x, second.y, second.z, viewer.x, viewer.y, viewer.z, floor]
        guard values.allSatisfy(\.isFinite) else { return nil }
        let across = SIMD3<Float>(second.x - first.x, 0, second.z - first.z)
        let width = simd_length(across)
        guard (0.35...3.5).contains(width) else { return nil }
        let middle = (first + second) / 2
        var normal = simd_normalize(SIMD3<Float>(-across.z, 0, across.x))
        let distance = simd_dot(viewer - middle, normal)
        guard abs(distance) >= 0.5 else { return nil }
        if distance < 0 { normal = -normal }
        self.kind = kind
        self.normal = normal
        self.width = width
        center = SIMD3<Float>(middle.x, floor, middle.z)
        sill = kind == .door ? 0 : min(1.1, max(0, middle.y - floor - 0.9))
    }

    /// Positivo dentro la stanza.
    public func side(of point: SIMD3<Float>) -> Float { simd_dot(point - center, normal) }
}

public struct GhostTuning: Sendable {
    /// Due colpi della P9 (22 punti) bastano; uno solo mai, neppure in testa.
    public var health: Float = 40
    public var headMultiplier: Float = 1.5
    public var speed: Float = 0.65
    public var emergeDuration: Float = 2.6
    public var attackDistance: Float = 1.05
    public var slapReach: Float = 1.4
    public var slapDamage: Float = 25
    public var windup: Float = 0.7
    public var strike: Float = 0.18
    public var recovery: Float = 1.3
    public var remains: Float = 3.2
    public init() {}
}

public enum GhostEvent: Sendable, Equatable {
    case emerged, windup, slap(Float), missed, gone
}

/// Comportamento di un fantasma, senza ARKit ne' RealityKit.
public struct Ghost: Sendable {
    public enum Phase: Sendable, Equatable { case emerging, hunting, windingUp, striking, recovering, dying, gone }

    public let gate: GhostGate
    public let tuning: GhostTuning
    public private(set) var phase = Phase.emerging
    public private(set) var phaseTime: Float = 0
    public private(set) var health: Float
    public private(set) var pose: GhostPose
    private let floor: Float
    private let side: Float
    private var ground: SIMD2<Float>
    private var velocity = SIMD2<Float>.zero
    private var hands = SIMD3<Float>(0.30, 0.95, 0.20)
    private var flinch: Float = 0
    private var age: Float = 0
    private var route: [SIMD2<Float>] = []
    private var nextPlan: Float = 0
    private var withoutRoute: Float = 0

    public static let emergeDepth: Float = 0.65
    public static let waitingGap: Float = 0.6
    private static let elbowRoom: Float = 1

    /// `offset` sfasa ondeggiamento e ricerca del percorso fra compagni di gruppo;
    /// `side` dice da che parte allargarsi quando un compagno e' vicino.
    public init(gate: GhostGate, tuning: GhostTuning = GhostTuning(), offset: Float = 0, side: Float = 0) {
        self.gate = gate
        self.side = side
        age = offset
        self.tuning = tuning
        floor = gate.center.y
        health = tuning.health
        let start = gate.center - gate.normal * Self.emergeDepth
        ground = [start.x, start.z]
        pose = GhostPose(position: [start.x, floor + gate.sill + 0.02, start.z], yaw: atan2(gate.normal.x, gate.normal.z))
    }

    public var alive: Bool { phase != .dying && phase != .gone }
    /// Zero a riposo, uno quando sta per colpire. Guida occhi, bocca e suono.
    public var menace: Float {
        switch phase {
        case .windingUp: min(1, phaseTime / tuning.windup)
        case .striking: 1
        case .recovering: max(0, 1 - phaseTime / 0.5)
        default: 0
        }
    }
    /// Dissolvenza finale del lenzuolo vuoto.
    public var opacity: Float {
        phase == .gone ? 0 : phase == .dying ? min(1, max(0, (tuning.remains - phaseTime) / 0.8)) : 1
    }

    public var attacking: Bool { phase == .windingUp || phase == .striking }

    /// `blocked` risponde se il corpo non puo' stare in quel punto della stanza.
    /// Senza `mayAttack` aspetta il suo turno un passo indietro; `others` sono i
    /// compagni da cui tenersi scostato.
    public mutating func update(_ dt: Float, player: SIMD3<Float>, mayAttack: Bool = true, others: [SIMD2<Float>] = [],
                                blocked: (SIMD2<Float>) -> Bool) -> [GhostEvent] {
        guard dt.isFinite, dt > 0, phase != .gone else { return [] }
        var events: [GhostEvent] = []
        phaseTime += dt
        age += dt
        flinch = max(0, flinch - dt * 3.2)
        let target = SIMD2<Float>(player.x, player.z)
        let toPlayer = target - ground
        let distance = simd_length(toPlayer)

        switch phase {
        case .emerging:
            let t = min(1, phaseTime / tuning.emergeDuration)
            let eased = t * t * (3 - 2 * t)
            let point = gate.center + gate.normal * (Self.emergeDepth * (2 * eased - 1))
            ground = [point.x, point.z]
            if t >= 1 { enter(.hunting); events.append(.emerged) }
        case .hunting:
            let toward = distance > 0.001 ? toPlayer / distance : .zero
            let apart = separation(from: others, toward: toward) * (mayAttack ? 0.35 : 1)
            let ring = tuning.attackDistance + Self.waitingGap
            if !mayAttack && distance <= ring {
                // Chi ha gia' colpito arretra e lascia il posto, o toccherebbe sempre a lui.
                let retreat = distance < ring - 0.2 ? toward * (-0.6 * tuning.speed) : .zero
                drift(dt, wanted: apart + retreat, blocked: blocked)
            } else if distance <= tuning.attackDistance {
                velocity = .zero
                enter(.windingUp)
                events.append(.windup)
            } else {
                hunt(dt, target: target, apart: apart, blocked: blocked)
            }
        case .windingUp:
            if phaseTime >= tuning.windup { enter(.striking) }
        case .striking:
            if phaseTime >= tuning.strike {
                // Fare un passo indietro in tempo deve bastare a salvarsi.
                events.append(distance <= tuning.slapReach ? .slap(tuning.slapDamage) : .missed)
                enter(.recovering)
            }
        case .recovering:
            if phaseTime >= tuning.recovery { enter(.hunting) }
        case .dying:
            if phaseTime >= tuning.remains { enter(.gone); events.append(.gone) }
        case .gone:
            break
        }
        if alive { animate(dt, toPlayer: toPlayer, distance: distance) }
        return events
    }

    /// Restituisce vero se il colpo lo elimina.
    @discardableResult
    public mutating func hit(damage: Float, head: Bool) -> Bool {
        guard alive, damage.isFinite, damage > 0 else { return false }
        health = max(0, health - damage * (head ? tuning.headMultiplier : 1))
        flinch = 1
        velocity *= 0.15
        guard health == 0 else { return false }
        enter(.dying)
        return true
    }

    public func intersection(origin: SIMD3<Float>, direction: SIMD3<Float>, range: Float) -> (distance: Float, head: Bool)? {
        guard alive else { return nil }
        func ray(_ local: SIMD3<Float>, _ radius: Float) -> Float? {
            ArenaCollision.raySphere(origin: origin, direction: direction, center: pose.world(local),
                                     radius: radius, maxDistance: range)
        }
        let head = ray(GhostCloth.headCenter, 0.15)
        let body = [Float(0.45), 0.65, 0.85, 1.05, 1.22].compactMap { ray([0, $0, 0], 0.23) }.min()
        // Le sfere del busto arrivano fin sotto il mento: a parita' vince la testa.
        if let head, head <= (body ?? .infinity) + 0.10 { return (head, true) }
        return body.map { ($0, false) }
    }

    /// Spostamento imposto dal gruppo per non finire uno dentro l'altro.
    mutating func nudge(_ offset: SIMD2<Float>, blocked: (SIMD2<Float>) -> Bool) {
        let next = ground + offset
        guard !blocked(next) else { return }
        ground = next
        pose.position.x = next.x
        pose.position.z = next.y
    }

    private mutating func enter(_ next: Phase) {
        phase = next
        phaseTime = 0
    }

    private func separation(from others: [SIMD2<Float>], toward: SIMD2<Float>) -> SIMD2<Float> {
        var push = SIMD2<Float>.zero
        var crowd: Float = 0
        for other in others {
            let away = ground - other
            let distance = simd_length(away)
            guard distance < Self.elbowRoom, distance > 0.001 else { continue }
            let closeness = 1 - distance / Self.elbowRoom
            push += away / distance * closeness
            crowd += closeness
        }
        // Usciti in fila dallo stesso varco, la sola repulsione non li allargherebbe mai.
        push += SIMD2<Float>(-toward.y, toward.x) * (side * crowd)
        let length = simd_length(push)
        return length > 1 ? push / length * tuning.speed : push * tuning.speed
    }

    private mutating func drift(_ dt: Float, wanted: SIMD2<Float>, blocked: (SIMD2<Float>) -> Bool) {
        velocity += (wanted - velocity) * min(1, dt * 3)
        let next = ground + velocity * dt
        if blocked(next) && !blocked(ground) { velocity = .zero } else { ground = next }
    }

    private mutating func hunt(_ dt: Float, target: SIMD2<Float>, apart: SIMD2<Float>, blocked: (SIMD2<Float>) -> Bool) {
        if age >= nextPlan {
            nextPlan = age + 0.6
            if let found = GhostPath.find(from: ground, to: target, reach: tuning.attackDistance * 0.9, blocked: blocked) {
                route = found
                withoutRoute = 0
            } else {
                route = []
                // Una ricerca a vuoto e' la piu' lunga: con piu' fantasmi non va ripetuta di continuo.
                nextPlan = age + 1.2
            }
        }
        while let next = route.first, route.count > 1, simd_distance(next, ground) < 0.18 { route.removeFirst() }
        let ghosting: Bool
        let destination: SIMD2<Float>
        if let next = route.first {
            destination = route.count == 1 ? target : next
            ghosting = false
        } else {
            withoutRoute += dt
            // Dopo un po' attraversa l'ostacolo: e' un fantasma, e un nemico
            // incastrato dietro una sedia fermerebbe la partita.
            ghosting = withoutRoute > 3
            destination = ghosting ? target : ground
        }
        let delta = destination - ground
        let length = simd_length(delta)
        let forward = length > 0.01 ? delta / length * tuning.speed * (ghosting ? 0.6 : 1) : .zero
        let wanted = forward + apart
        velocity += (wanted - velocity) * min(1, dt * 3)
        let next = ground + velocity * dt
        if ghosting || !blocked(next) || blocked(ground) {
            ground = next
        } else {
            velocity = .zero
            nextPlan = min(nextPlan, age + 0.1)
        }
    }

    private mutating func animate(_ dt: Float, toPlayer: SIMD2<Float>, distance: Float) {
        let target: SIMD3<Float>
        let lean: Float
        let rate: Float
        switch phase {
        case .windingUp: target = [0.40, 1.74, 0.34]; lean = -0.12; rate = 9
        case .striking: target = [0.17, 1.05, 0.74]; lean = 0.32; rate = 22
        case .emerging: target = [0.30, 0.95, 0.20]; lean = 0.04; rate = 6
        default:
            // Le braccia si alzano solo avvicinandosi: da lontano e' una sagoma ferma.
            let near = min(1, max(0, (3.2 - distance) / 1.8))
            target = SIMD3<Float>(0.30, 0.95, 0.20) + SIMD3<Float>(-0.03, 0.27, 0.34) * near
            lean = 0.08
            rate = 5
        }
        let blend = 1 - exp(-rate * dt)
        hands += (target - hands) * blend
        pose.lean += (lean - 0.34 * flinch - pose.lean) * (1 - exp(-12 * dt))
        let sway = 0.05 * sin(age * 1.3)
        pose.leftHand = [-hands.x, hands.y + sway * 0.6, hands.z]
        pose.rightHand = [hands.x, hands.y - 0.03 - sway * 0.6, hands.z]

        if phase != .emerging && distance > 0.05 {
            var turn = atan2(toPlayer.x, toPlayer.y) - pose.yaw
            turn = atan2(sin(turn), cos(turn))
            pose.yaw += min(2.4 * dt, max(-2.4 * dt, turn))
        }
        var height = 0.02 + 0.035 * sin(age * 2)
        if phase == .emerging {
            height += gate.sill
        } else {
            let above = pose.position.y - floor - height
            height += max(0, above - dt * 0.7)
        }
        pose.position = [ground.x, floor + height, ground.y]
    }
}

/// Ricerca A* sul pavimento, con un numero limitato di celle visitate.
public enum GhostPath {
    private struct Cell: Hashable { var x: Int; var z: Int }

    public static func find(from: SIMD2<Float>, to: SIMD2<Float>, reach: Float, cell size: Float = 0.25,
                            limit: Int = 500, blocked: (SIMD2<Float>) -> Bool) -> [SIMD2<Float>]? {
        guard size > 0, limit > 0, simd_distance(from, to).isFinite else { return nil }
        if clear(from, to, reach: reach, target: to, blocked) { return [to] }

        func point(_ cell: Cell) -> SIMD2<Float> { from + SIMD2<Float>(Float(cell.x), Float(cell.z)) * size }
        var known: [Cell: Bool] = [:]
        func solid(_ cell: Cell) -> Bool {
            if let value = known[cell] { return value }
            let value = blocked(point(cell))
            known[cell] = value
            return value
        }
        let start = Cell(x: 0, z: 0)
        var costs = [start: Float(0)]
        var parents: [Cell: Cell] = [:]
        var open = [start: simd_distance(from, to)]
        var closed: Set<Cell> = []

        while let current = open.min(by: { ($0.value, $0.key.x, $0.key.z) < ($1.value, $1.key.x, $1.key.z) })?.key {
            open[current] = nil
            closed.insert(current)
            if simd_distance(point(current), to) <= reach {
                var cells = [current]
                while let parent = parents[cells[cells.count - 1]] { cells.append(parent) }
                var points: [SIMD2<Float>] = [from]
                for cell in cells.reversed().dropFirst() { points.append(point(cell)) }
                points.append(to)
                return smooth(points, reach: reach, target: to, blocked)
            }
            guard closed.count < limit else { return nil }
            for dx in -1...1 {
                for dz in -1...1 where dx != 0 || dz != 0 {
                    let next = Cell(x: current.x + dx, z: current.z + dz)
                    guard !closed.contains(next), !solid(next) else { continue }
                    // Niente diagonali che tagliano lo spigolo di un mobile.
                    if dx != 0 && dz != 0 && (solid(Cell(x: current.x + dx, z: current.z)) ||
                                              solid(Cell(x: current.x, z: current.z + dz))) { continue }
                    let step = size * (dx != 0 && dz != 0 ? 1.4142 : 1)
                    let cost = costs[current, default: 0] + step
                    guard cost < costs[next, default: .infinity] else { continue }
                    costs[next] = cost
                    parents[next] = current
                    open[next] = cost + simd_distance(point(next), to)
                }
            }
        }
        return nil
    }

    private static func smooth(_ points: [SIMD2<Float>], reach: Float, target: SIMD2<Float>,
                               _ blocked: (SIMD2<Float>) -> Bool) -> [SIMD2<Float>] {
        var result: [SIMD2<Float>] = []
        var anchor = 0
        while anchor < points.count - 1 {
            var next = points.count - 1
            while next > anchor + 1 && !clear(points[anchor], points[next], reach: reach, target: target, blocked) { next -= 1 }
            result.append(points[next])
            anchor = next
        }
        return result
    }

    /// Lo spazio attorno al giocatore non conta: la sua sagoma puo' finire nella mesh.
    private static func clear(_ a: SIMD2<Float>, _ b: SIMD2<Float>, reach: Float, target: SIMD2<Float>,
                              _ blocked: (SIMD2<Float>) -> Bool) -> Bool {
        let length = simd_distance(a, b)
        let steps = max(1, Int((length / 0.12).rounded(.up)))
        for index in 1...steps {
            let point = a + (b - a) * (Float(index) / Float(steps))
            if simd_distance(point, target) <= reach { continue }
            if blocked(point) { return false }
        }
        return true
    }
}

/// Pistola di partenza: caricatore, cadenza e ricarica, con i dati di WeaponSpec.
public struct Sidearm: Sendable {
    public enum Outcome: Sendable, Equatable { case fired, empty, busy }
    public let spec: WeaponSpec
    public private(set) var ammo: Int
    public private(set) var reloadRemaining: Float = 0
    private var reloadTotal: Float = 1
    private var cooldown: Float = 0
    private var seed: UInt64 = 0x5EED

    public init(_ kind: WeaponKind = .p9) {
        spec = kind.configuration
        ammo = spec.magazineCapacity
    }

    public var reloading: Bool { reloadRemaining > 0 }
    public var reloadProgress: Float { reloading ? 1 - reloadRemaining / reloadTotal : 0 }

    public mutating func fire() -> Outcome {
        guard !reloading, cooldown <= 0 else { return .busy }
        guard ammo > 0 else { return .empty }
        ammo -= 1
        cooldown = 1 / spec.shotsPerSecond
        return .fired
    }

    /// Apertura del cono sparando dal fianco. Mirando il colpo va dove si guarda.
    public var hipCone: Float { spec.dispersionDegrees * 1.8 }

    /// Scarto del colpo in gradi, orizzontale e verticale.
    public mutating func deviation(aiming: Bool) -> SIMD2<Float> {
        guard !aiming else { return .zero }
        let radius = random().squareRoot() * hipCone
        let angle = random() * 2 * Float.pi
        return SIMD2<Float>(cos(angle), sin(angle)) * radius
    }

    private mutating func random() -> Float {
        seed = seed &* 6_364_136_223_846_793_005 &+ 1
        return Float(seed >> 40) / 16_777_216
    }

    @discardableResult
    public mutating func reload() -> Bool {
        guard !reloading, ammo < spec.magazineCapacity else { return false }
        reloadTotal = ammo == 0 ? spec.reloadDuration : spec.tacticalReload
        reloadRemaining = reloadTotal
        return true
    }

    public mutating func update(_ dt: Float) {
        guard dt.isFinite, dt > 0 else { return }
        cooldown = max(0, cooldown - dt)
        guard reloading else { return }
        reloadRemaining = max(0, reloadRemaining - dt)
        if !reloading { ammo = spec.magazineCapacity }
    }
}

/// Vita del giocatore: torna da sola dopo qualche secondo senza manate.
public struct SurvivorHealth: Sendable {
    public private(set) var value: Float = 100
    private var sinceHit: Float = 0
    public init() {}
    public var dead: Bool { value <= 0 }

    public mutating func take(_ damage: Float) {
        guard damage.isFinite, damage > 0 else { return }
        value = max(0, value - damage)
        sinceHit = 0
    }

    public mutating func update(_ dt: Float) {
        guard dt.isFinite, dt > 0, !dead else { return }
        sinceHit += dt
        if sinceHit > 6 { value = min(100, value + 8 * dt) }
    }
}
