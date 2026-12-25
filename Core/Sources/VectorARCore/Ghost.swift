import Foundation
import simd

/// Porta o finestra scelta dal giocatore. Si definisce mirando i due stipiti:
/// il vetro e un vano aperto non danno al LiDAR una superficie affidabile.
public struct GhostGate: Sendable, Equatable, Codable {
    public enum Kind: String, CaseIterable, Codable, Sendable { case door, window }

    public let kind: Kind
    /// Centro del varco, alla quota del pavimento.
    public let center: SIMD3<Float>
    /// Orizzontale, rivolta verso la stanza.
    public let normal: SIMD3<Float>
    public let width: Float
    /// Quota del bordo basso del vano. Zero per una porta.
    public let bottom: Float
    /// Altezza del vano, dal bordo basso a quello alto.
    public let height: Float

    public static let heights: ClosedRange<Float> = 0.4...3
    public static let bottoms: ClosedRange<Float> = 0...2.2

    /// Altezza da cui esce il fantasma. Un tetto, o da una finestra alta uscirebbe con la testa nel soffitto.
    public var sill: Float { kind == .door ? 0 : min(1.1, max(0, bottom - 0.35)) }
    /// Quota del bordo alto.
    public var top: Float { bottom + height }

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
        bottom = kind == .door ? 0 : 0.35 + min(1.1, max(0, middle.y - floor - 0.9))
        height = Self.standardHeight(kind)
    }

    private init(kind: Kind, center: SIMD3<Float>, normal: SIMD3<Float>, width: Float, bottom: Float, height: Float) {
        self.kind = kind
        self.center = center
        self.normal = normal
        self.width = width
        self.bottom = kind == .door ? 0 : min(Self.bottoms.upperBound, max(Self.bottoms.lowerBound, bottom))
        self.height = min(Self.heights.upperBound, max(Self.heights.lowerBound, height))
    }

    private static func standardHeight(_ kind: Kind) -> Float { kind == .door ? 2.05 : 1.25 }

    /// Lo stesso ingresso con altre misure. Numeri senza senso lo lasciano com'e'.
    public func shaped(bottom: Float, height: Float) -> GhostGate {
        guard bottom.isFinite, height.isFinite else { return self }
        return GhostGate(kind: kind, center: center, normal: normal, width: width, bottom: bottom, height: height)
    }

    /// Da porta a finestra e viceversa, con le misure consuete del nuovo tipo.
    public func changed(to kind: Kind) -> GhostGate {
        guard kind != self.kind else { return self }
        return GhostGate(kind: kind, center: center, normal: normal, width: width, bottom: 0.9, height: Self.standardHeight(kind))
    }

    /// La quota a cui uno sguardo attraversa il piano del vano. Assente se guarda altrove.
    public func level(origin: SIMD3<Float>, direction: SIMD3<Float>) -> Float? {
        let across = simd_dot(direction, normal)
        guard abs(across) > 0.05 else { return nil }
        let distance = simd_dot(center - origin, normal) / across
        guard distance.isFinite, distance > 0 else { return nil }
        let point = origin + direction * distance
        let side = SIMD3<Float>(normal.z, 0, -normal.x)
        guard abs(simd_dot(point - center, side)) < width / 2 + 0.5 else { return nil }
        return point.y - center.y
    }

    private enum CodingKeys: String, CodingKey { case kind, center, normal, width, bottom, height, sill }

    /// Le case salvate prima della 0.10.0 hanno solo `sill`: vano di misure fisse sopra quella quota.
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        kind = try values.decode(Kind.self, forKey: .kind)
        center = try values.decode(SIMD3<Float>.self, forKey: .center)
        normal = try values.decode(SIMD3<Float>.self, forKey: .normal)
        width = try values.decode(Float.self, forKey: .width)
        let old = try values.decodeIfPresent(Float.self, forKey: .sill) ?? 0
        bottom = try values.decodeIfPresent(Float.self, forKey: .bottom) ?? (kind == .door ? 0 : old + 0.35)
        height = try values.decodeIfPresent(Float.self, forKey: .height) ?? Self.standardHeight(kind)
    }

    public func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(kind, forKey: .kind)
        try values.encode(center, forKey: .center)
        try values.encode(normal, forKey: .normal)
        try values.encode(width, forKey: .width)
        try values.encode(bottom, forKey: .bottom)
        try values.encode(height, forKey: .height)
    }

    /// Un salvataggio rovinato non deve portare in partita numeri senza senso.
    public var isValid: Bool {
        let values = [center.x, center.y, center.z, normal.x, normal.y, normal.z, width, bottom, height]
        return values.allSatisfy(\.isFinite) && (0.35...3.5).contains(width) && Self.bottoms.contains(bottom)
            && Self.heights.contains(height) && abs(simd_length(normal) - 1) < 0.01
    }

    /// Dove il fantasma finisce di entrare e comincia a muoversi.
    public var landing: SIMD2<Float> {
        let inside = center + normal * Ghost.emergeDepth
        return [inside.x, inside.z]
    }

    /// Positivo dentro la stanza.
    public func side(of point: SIMD3<Float>) -> Float { simd_dot(point - center, normal) }
}

/// Il lenzuolo comune colpisce da vicino; l'urlatore resta lontano e urla; il rosso e' il piu'
/// resistente e lancia i fantasmini, piccoli e svelti.
public enum GhostKind: Sendable, Equatable, CaseIterable { case shroud, screamer, crimson, mini }

public struct GhostTuning: Sendable {
    public var kind = GhostKind.shroud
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
    /// L'urlatore si tiene in questa fascia, e urla solo se vede il giocatore.
    public var screamRange: Float = 3.4
    public var screamComfort: ClosedRange<Float> = 2.2...2.9
    public var screamWindup: Float = 0.9
    public var screamRecovery: Float = 2
    /// Ogni quanto il rosso lancia, e da che distanze. Anche da vicinissimo: col minimo sopra la distanza
    /// delle manate, arrivato addosso a chi sta fermo non lanciava piu'.
    public var castInterval: Float = 8
    public var castRange: ClosedRange<Float> = 0.4...7
    public var castWindup: Float = 0.9
    public var scale: Float = 1
    public init() {}
}

public enum GhostEvent: Sendable, Equatable {
    case emerged, windup, slap(Float), missed, scream, cast, gone
    /// Non c'e' modo di arrivare al giocatore senza passare un muro.
    case lost
}

/// Comportamento di un fantasma, senza ARKit ne' RealityKit.
public struct Ghost: Sendable {
    public enum Phase: Sendable, Equatable { case emerging, hunting, windingUp, striking, recovering, dying, gone }

    public private(set) var gate: GhostGate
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
    private var bornAt: Float = 0
    private var route: [SIMD2<Float>] = []
    private var nextPlan: Float = 0
    private var withoutRoute: Float = 0
    /// Attraversa l'ostacolo invece di girarci attorno.
    private var phasing = false
    private var insideFurniture = false
    /// La strada trovata arriva davvero al giocatore.
    private var complete = false
    private var guided = false
    private var unreachable: Float = 0
    private var phased: Float = 0
    /// Dove si trovava l'ultima volta che ha fatto strada davvero.
    private var milestone: SIMD2<Float>
    private var sinceMilestone: Float = 0
    /// Lontano e fuori vista: segue la strada piu' breve della casa, senza stoffa ne' controlli fini.
    public private(set) var remote = false
    private var unseen: Float = 0
    private var nextLook: Float = 0
    /// Un fantasmino in volo: da dove, fin dove.
    private var flight: (from: SIMD3<Float>, to: SIMD3<Float>)?
    /// Sta caricando un lancio, non una manata.
    public private(set) var casting = false
    private var untilCast: Float

    public static let flightTime: Float = 1.15

    /// Chi e' fuori vista si sbriga: attraversare mezza casa al passo lascerebbe vuota l'ondata.
    public static let remotePace: Float = 1.6
    /// Entro questa distanza valgono sempre le regole di vicinato, vista o no.
    private static let vicinity: Float = 3

    public static let emergeDepth: Float = 0.65
    public static let waitingGap: Float = 0.6
    private var elbowRoom: Float { kind == .mini ? 0.45 : 1 }
    private var waitingGap: Float { kind == .mini ? 0.35 : Self.waitingGap }

    /// `offset` sfasa ondeggiamento e ricerca del percorso fra compagni di gruppo;
    /// `side` dice da che parte allargarsi quando un compagno e' vicino.
    public init(gate: GhostGate, tuning: GhostTuning = GhostTuning(), offset: Float = 0, side: Float = 0) {
        self.gate = gate
        self.side = side
        age = offset
        bornAt = offset
        self.tuning = tuning
        floor = gate.center.y
        health = tuning.health
        // Il primo lancio arriva presto, o molti rossi cadrebbero senza averne fatto uno.
        untilCast = tuning.castInterval * 0.3
        let start = gate.center - gate.normal * Self.emergeDepth
        ground = [start.x, start.z]
        milestone = ground
        pose = GhostPose(position: [start.x, floor + gate.sill + 0.02, start.z], yaw: atan2(gate.normal.x, gate.normal.z))
        pose.scale = tuning.scale
    }

    /// Un fantasmino lanciato: vola fino a `landing` e da li' si muove come gli altri.
    public init(thrown from: SIMD3<Float>, landing: SIMD3<Float>, gate: GhostGate, tuning: GhostTuning,
                offset: Float = 0, side: Float = 0) {
        self.init(gate: gate, tuning: tuning, offset: offset, side: side)
        flight = (from, landing)
        ground = [from.x, from.z]
        milestone = ground
        pose.position = from
        pose.yaw = atan2(landing.x - from.x, landing.z - from.z)
    }

    /// Dove sta per cadere, finche' e' in volo.
    public var landing: SIMD3<Float>? { flight?.to }
    /// Quanto manca all'atterraggio, da zero a uno.
    public var falling: Float { flight == nil ? 1 : min(1, phaseTime / Self.flightTime) }
    /// Il rosso e' pronto a lanciare: resta da vedere se c'e' posto.
    public var readyToCast: Bool { kind == .crimson && phase == .hunting && untilCast <= 0 && !remote }

    public var alive: Bool { phase != .dying && phase != .gone }
    /// Zero a riposo, uno quando sta per colpire. Guida occhi, bocca e suono.
    public var menace: Float {
        switch phase {
        case .windingUp: min(1, phaseTime / windup)
        case .striking: 1
        case .recovering: max(0, 1 - phaseTime / 0.5)
        default: 0
        }
    }
    /// Dissolvenza finale del lenzuolo vuoto.
    public var opacity: Float {
        phase == .gone ? 0 : phase == .dying ? min(1, max(0, (tuning.remains - phaseTime) / 0.8)) : 1
    }

    public var kind: GhostKind { tuning.kind }
    private var windup: Float { kind == .screamer ? tuning.screamWindup : casting ? tuning.castWindup : tuning.windup }
    /// Da dove esce l'urlo.
    public var mouth: SIMD3<Float> { pose.world([0, 1.5, 0.19]) }

    public var attacking: Bool { phase == .windingUp || phase == .striking }

    /// `blocked` risponde se il corpo non puo' stare in quel punto della stanza.
    /// Senza `mayAttack` aspetta il suo turno un passo indietro; `others` sono i
    /// compagni da cui tenersi scostato. `wall` dice dove non si passa mai, neppure da fantasmi.
    public mutating func update(_ dt: Float, player: SIMD3<Float>, mayAttack: Bool = true, others: [SIMD2<Float>] = [],
                                sight: Bool = true, mayCast: Bool = false,
                                wall: (SIMD2<Float>) -> Bool = { _ in false },
                                guide: (SIMD2<Float>) -> SIMD2<Float>? = { _ in nil },
                                blocked: (SIMD2<Float>) -> Bool) -> [GhostEvent] {
        guard dt.isFinite, dt > 0, phase != .gone else { return [] }
        var events: [GhostEvent] = []
        phaseTime += dt
        age += dt
        flinch = max(0, flinch - dt * 3.2)
        if kind == .crimson && phase != .emerging { untilCast -= dt }
        let target = SIMD2<Float>(player.x, player.z)
        let toPlayer = target - ground
        let distance = simd_length(toPlayer)

        switch phase {
        case .emerging where flight != nil:
            guard let flight else { break }
            let t = falling
            let flat = flight.from + (flight.to - flight.from) * t
            ground = [flat.x, flat.z]
            pose.position = flat + [0, 4 * 0.55 * t * (1 - t), 0]
            if t >= 1 {
                self.flight = nil
                milestone = ground
                bornAt = age
                // Atterrato, si riprende un attimo: chi ha visto il segno a terra deve poter reagire.
                enter(.recovering)
                events.append(.emerged)
            }
        case .emerging:
            let t = min(1, phaseTime / tuning.emergeDuration)
            let eased = t * t * (3 - 2 * t)
            let point = gate.center + gate.normal * (Self.emergeDepth * (2 * eased - 1))
            ground = [point.x, point.z]
            if t >= 1 { enter(.hunting); events.append(.emerged) }
        case .hunting:
            let toward = distance > 0.001 ? toPlayer / distance : .zero
            let apart = separation(from: others, toward: toward) * (mayAttack ? 0.35 : 1)
            let ring = tuning.attackDistance + waitingGap
            var lost = false
            if remote {
                lost = roam(dt, guide: guide)
            } else if mayCast && sight && untilCast <= 0 && tuning.castRange.contains(distance) {
                velocity = .zero
                casting = true
                enter(.windingUp)
                events.append(.windup)
            } else if kind == .screamer {
                if mayAttack && sight && distance <= tuning.screamRange {
                    velocity = .zero
                    enter(.windingUp)
                    events.append(.windup)
                } else if sight && distance <= tuning.screamComfort.upperBound {
                    let retreat = distance < tuning.screamComfort.lowerBound ? toward * (-0.8 * tuning.speed) : .zero
                    drift(dt, wanted: apart + retreat, wall: wall, blocked: blocked)
                } else {
                    lost = hunt(dt, target: target, apart: apart, wall: wall, guide: guide, blocked: blocked)
                }
            } else if !mayAttack && distance <= ring {
                // Chi ha gia' colpito arretra e lascia il posto, o toccherebbe sempre a lui.
                let retreat = distance < ring - 0.2 ? toward * (-0.6 * tuning.speed) : .zero
                drift(dt, wanted: apart + retreat, wall: wall, blocked: blocked)
            } else if distance <= tuning.attackDistance && GhostPath.unwalled(ground, target, wall: wall) {
                velocity = .zero
                enter(.windingUp)
                events.append(.windup)
            } else {
                lost = hunt(dt, target: target, apart: apart, wall: wall, guide: guide, blocked: blocked)
            }
            if lost { events.append(.lost) }
        case .windingUp:
            if phaseTime >= windup {
                enter(.striking)
                if kind == .screamer { events.append(.scream) }
                if casting { events.append(.cast) }
            }
        case .striking:
            if kind == .screamer {
                if phaseTime >= 0.4 { enter(.recovering) }
            } else if casting {
                if phaseTime >= 0.35 {
                    casting = false
                    untilCast = tuning.castInterval
                    enter(.recovering)
                }
            } else if phaseTime >= tuning.strike {
                // Fare un passo indietro in tempo deve bastare a salvarsi.
                let reached = distance <= tuning.slapReach && GhostPath.unwalled(ground, target, wall: wall)
                events.append(reached ? .slap(tuning.slapDamage) : .missed)
                enter(.recovering)
            }
        case .recovering:
            if phaseTime >= (kind == .screamer ? tuning.screamRecovery : tuning.recovery) { enter(.hunting) }
        case .dying:
            if phaseTime >= tuning.remains { enter(.gone); events.append(.gone) }
        case .gone:
            break
        }
        if alive { animate(dt, toPlayer: toPlayer, distance: distance) }
        return events
    }

    /// Decide se per il giocatore questo fantasma c'e' gia'. `visible` risponde se un punto si vede
    /// da dove sta il giocatore: si prova anche poco piu' avanti, o comparirebbe gia' sulla porta.
    mutating func look(_ dt: Float, player: SIMD3<Float>, visible: (SIMD3<Float>) -> Bool,
                       guide: (SIMD2<Float>) -> SIMD2<Float>?) {
        nextLook -= dt
        guard nextLook <= 0, alive, flight == nil else { return }
        nextLook = 0.2
        let distance = simd_distance(ground, SIMD2<Float>(player.x, player.z))
        var seen = distance < Self.vicinity || visible([ground.x, floor + 1.3, ground.y])
        if !seen && remote, let ahead = guide(ground) { seen = visible([ahead.x, floor + 1.3, ahead.y]) }
        if seen {
            unseen = 0
            remote = false
        } else {
            unseen += 0.2
            // Chi si e' appena visto resta vero ancora un po': potrebbe riaffacciarsi.
            if age - bornAt < 0.3 || (unseen > 2 && distance > 5) { remote = true }
        }
    }

    /// Restituisce vero se il colpo lo elimina.
    @discardableResult
    public mutating func hit(damage: Float, head: Bool) -> Bool {
        guard alive, damage.isFinite, damage > 0 else { return false }
        health = max(0, health - damage * (head ? tuning.headMultiplier : 1))
        flinch = 1
        velocity *= 0.15
        // Sotto una raffica sta fermo per i colpi, non perche' e' incastrato.
        sinceMilestone = 0
        guard health == 0 else { return false }
        flight = nil
        casting = false
        enter(.dying)
        return true
    }

    /// `girth` allarga il corpo ma non la testa: un raggio grosso prende chi sfiora, non regala colpi in fronte.
    public func intersection(origin: SIMD3<Float>, direction: SIMD3<Float>, range: Float,
                             girth: Float = 0) -> (distance: Float, head: Bool)? {
        guard alive else { return nil }
        // Alto mezzo metro, a misura vera un fantasmino sarebbe quasi impossibile da colpire.
        let ease: Float = kind == .mini ? 1.5 : 1
        func ray(_ local: SIMD3<Float>, _ radius: Float) -> Float? {
            ArenaCollision.raySphere(origin: origin, direction: direction, center: pose.world(local),
                                     radius: radius * pose.scale * ease, maxDistance: range)
        }
        if girth > 0, let exact = intersection(origin: origin, direction: direction, range: range) { return exact }
        let grown = girth / (pose.scale * ease)
        let head = girth > 0 ? nil : ray(GhostCloth.headCenter, 0.15)
        let body = [Float(0.45), 0.65, 0.85, 1.05, 1.22].compactMap { ray([0, $0, 0], 0.23 + grown) }.min()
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
        sinceMilestone = 0
    }

    private func separation(from others: [SIMD2<Float>], toward: SIMD2<Float>) -> SIMD2<Float> {
        var push = SIMD2<Float>.zero
        var crowd: Float = 0
        for other in others {
            let away = ground - other
            let distance = simd_length(away)
            guard distance < elbowRoom, distance > 0.001 else { continue }
            let closeness = 1 - distance / elbowRoom
            push += away / distance * closeness
            crowd += closeness
        }
        // Usciti in fila dallo stesso varco, la sola repulsione non li allargherebbe mai.
        push += SIMD2<Float>(-toward.y, toward.x) * (side * crowd)
        let length = simd_length(push)
        return length > 1 ? push / length * tuning.speed : push * tuning.speed
    }

    /// Un passo e' lecito se non finisce in un muro. I mobili fermano solo chi non li sta gia' attraversando.
    private func may(_ next: SIMD2<Float>, wall: (SIMD2<Float>) -> Bool, blocked: (SIMD2<Float>) -> Bool) -> Bool {
        !wall(next) && (phasing || !blocked(next) || blocked(ground))
    }

    /// Davanti c'e' solo una scheggia di muro: subito dopo si torna sul libero. Una parete vera e' piu' spessa.
    private func grazes(_ direction: SIMD2<Float>, wall: (SIMD2<Float>) -> Bool) -> Bool {
        !wall(ground + direction * (wall(ground) ? 0.3 : 0.2))
    }

    private mutating func drift(_ dt: Float, wanted: SIMD2<Float>, wall: (SIMD2<Float>) -> Bool,
                                blocked: (SIMD2<Float>) -> Bool) {
        velocity += (wanted - velocity) * min(1, dt * 3)
        let next = ground + velocity * dt
        if may(next, wall: wall, blocked: blocked) { ground = next } else { velocity = .zero }
    }

    /// Fuori vista: avanti lungo la strada della casa, senza chiedere altro.
    private mutating func roam(_ dt: Float, guide: (SIMD2<Float>) -> SIMD2<Float>?) -> Bool {
        phasing = false
        route = []
        nextPlan = age
        sinceMilestone = 0
        milestone = ground
        withoutRoute = 0
        guard let next = guide(ground) else {
            unreachable += dt
            return unreachable > 2
        }
        unreachable = 0
        let delta = next - ground
        let length = simd_length(delta)
        guard length > 0.001 else { return false }
        let step = min(length, tuning.speed * Self.remotePace * dt)
        velocity = delta / length * tuning.speed
        ground += delta / length * step
        return false
    }

    /// Vero quando il giocatore non si raggiunge da qui senza passare un muro.
    private mutating func hunt(_ dt: Float, target: SIMD2<Float>, apart: SIMD2<Float>, wall: (SIMD2<Float>) -> Bool,
                               guide: (SIMD2<Float>) -> SIMD2<Float>?,
                               blocked: (SIMD2<Float>) -> Bool) -> Bool {
        if phasing {
            phased += dt
            let inside = blocked(ground)
            insideFurniture = insideFurniture || inside
            if !inside && (insideFurniture || phased > 2.5) {
                phasing = false
                withoutRoute = 0
                nextPlan = age
                milestone = ground
                sinceMilestone = 0
            }
        }
        if age >= nextPlan {
            let through = phasing
            let found = GhostPath.search(from: ground, to: target, reach: tuning.attackDistance * 0.9,
                                         blocked: { through ? wall($0) : blocked($0) }, wall: wall)
            complete = found.complete
            // Verso un punto irraggiungibile ci si avvicina soltanto quando anche i mobili si attraversano.
            route = complete || through ? found.points : []
            // Una ricerca a vuoto e' la piu' lunga: con piu' fantasmi non va ripetuta di continuo.
            nextPlan = age + (complete ? 0.6 : 1.2)
            // Il giocatore e' in un'altra stanza: qui attorno la strada non si trova, quella della casa si'.
            guided = false
            if !complete && !through, let way = guide(ground) {
                route = [way]
                guided = true
                nextPlan = age + 0.25
            }
            if complete { withoutRoute = 0 }
        }
        while let next = route.first, route.count > 1, simd_distance(next, ground) < 0.18 { route.removeFirst() }
        // Una strada puo' esistere sulla carta e non lasciarlo passare: conta quanta ne fa.
        sinceMilestone += dt
        let advanced = simd_distance(ground, milestone) > 0.25
        if advanced {
            milestone = ground
            sinceMilestone = 0
        }
        let stuck = sinceMilestone > 1.2 && simd_distance(ground, target) > tuning.attackDistance
        if !complete && !phasing && !guided { withoutRoute += dt }
        if phasing && (stuck || !complete) { unreachable += dt } else if complete && advanced { unreachable = 0 }
        if !phasing && (withoutRoute > 0.3 || stuck) {
            // E' un fantasma: piuttosto che restare fermo dietro un divano, lo attraversa.
            phasing = true
            insideFurniture = false
            phased = 0
            nextPlan = age
            route = []
        }
        let destination = complete && route.count == 1 ? target : route.first ?? ground
        let delta = destination - ground
        let length = simd_length(delta)
        let forward = length > 0.01 ? delta / length * tuning.speed * (phasing ? 0.8 : 1) : .zero
        let wanted = forward + apart
        velocity += (wanted - velocity) * min(1, dt * 3)
        // Contro uno spigolo scivola di lato invece di piantarsi.
        let ways = [velocity, forward, SIMD2<Float>(velocity.x, 0), SIMD2<Float>(0, velocity.y)]
        if let way = ways.first(where: { simd_length($0) > 0.02 && may(ground + $0 * dt, wall: wall, blocked: blocked) }) {
            ground += way * dt
        } else if complete || guided, sinceMilestone > 0.6, length > 0.01, grazes(delta / length, wall: wall) {
            // Uno spigolo su una strada che arriva davvero: mezzo passo e lo ha superato. Senza strada e' una parete.
            ground += delta / length * (tuning.speed * dt)
        } else if simd_length(velocity) > 0.02 {
            velocity = .zero
            nextPlan = min(nextPlan, age + 0.1)
        }
        return unreachable > 4
    }

    /// Ricomincia da un altro ingresso, con la vita che gli resta.
    mutating func reenter(from next: GhostGate) {
        gate = next
        let start = next.center - next.normal * Self.emergeDepth
        ground = [start.x, start.z]
        milestone = ground
        velocity = .zero
        route = []
        complete = false
        guided = false
        remote = false
        bornAt = age
        nextLook = 0
        phasing = false
        withoutRoute = 0
        unreachable = 0
        nextPlan = age
        pose = GhostPose(position: [start.x, floor + next.sill + 0.02, start.z], yaw: atan2(next.normal.x, next.normal.z))
        pose.scale = tuning.scale
        enter(.emerging)
    }

    private mutating func animate(_ dt: Float, toPlayer: SIMD2<Float>, distance: Float) {
        let target: SIMD3<Float>
        let lean: Float
        let rate: Float
        switch phase {
        // Prende fiato all'indietro con le mani al volto, poi si butta avanti.
        case .windingUp where kind == .screamer: target = [0.21, 1.40, 0.24]; lean = -0.24; rate = 7
        case .striking where kind == .screamer: target = [0.34, 1.18, 0.12]; lean = 0.30; rate = 20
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
        // In volo l'altezza la decide la parabola.
        guard flight == nil else { return }
        var height = (0.02 + 0.035 * sin(age * 2)) * tuning.scale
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

    /// Quanto spazio attorno al giocatore non conta neanche come muro: puo' stare appoggiato a una parete.
    private static let personal: Float = 0.3

    public static func find(from: SIMD2<Float>, to: SIMD2<Float>, reach: Float, cell size: Float = 0.25,
                            limit: Int = 800, wall: (SIMD2<Float>) -> Bool = { _ in false },
                            blocked: (SIMD2<Float>) -> Bool) -> [SIMD2<Float>]? {
        let found = search(from: from, to: to, reach: reach, cell: size, limit: limit, blocked: blocked, wall: wall)
        return found.complete ? found.points : nil
    }

    /// Fra due punti non c'e' nessun muro.
    public static func unwalled(_ a: SIMD2<Float>, _ b: SIMD2<Float>, wall: (SIMD2<Float>) -> Bool) -> Bool {
        clear(a, b, reach: personal, target: b, wall, wall: wall)
    }

    /// Senza una strada intera restituisce quella che porta piu' vicino.
    static func search(from: SIMD2<Float>, to: SIMD2<Float>, reach: Float, cell size: Float = 0.25, limit: Int = 800,
                       blocked: (SIMD2<Float>) -> Bool,
                       wall: (SIMD2<Float>) -> Bool) -> (points: [SIMD2<Float>], complete: Bool) {
        guard size > 0, limit > 0, simd_distance(from, to).isFinite else { return ([], false) }
        if clear(from, to, reach: reach, target: to, blocked, wall: wall) { return ([to], true) }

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
        var nearest = start
        func trail(to cell: Cell) -> [SIMD2<Float>] {
            var cells = [cell]
            while let parent = parents[cells[cells.count - 1]] { cells.append(parent) }
            return [from] + cells.reversed().dropFirst().map(point)
        }

        while let current = open.min(by: { ($0.value, $0.key.x, $0.key.z) < ($1.value, $1.key.x, $1.key.z) })?.key {
            open[current] = nil
            closed.insert(current)
            let distance = simd_distance(point(current), to)
            // Vicino ma dall'altra parte di un muro non e' arrivato.
            if distance <= reach && unwalled(point(current), to, wall: wall) {
                return (smooth(trail(to: current) + [to], reach: reach, target: to, blocked, wall: wall), true)
            }
            if distance < simd_distance(point(nearest), to) { nearest = current }
            guard closed.count < limit else { break }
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
                    // Fra una cella e l'altra ci stava un muro sottile, e la strada gli passava attraverso.
                    guard !wall((point(current) + point(next)) / 2) else { continue }
                    costs[next] = cost
                    parents[next] = current
                    // Un po' di fretta verso l'arrivo: meno celle visitate, giri lunghi ancora possibili.
                    open[next] = cost + 1.3 * simd_distance(point(next), to)
                }
            }
        }
        return (smooth(trail(to: nearest), reach: 0, target: to, blocked, wall: wall), false)
    }

    private static func smooth(_ points: [SIMD2<Float>], reach: Float, target: SIMD2<Float>,
                               _ blocked: (SIMD2<Float>) -> Bool, wall: (SIMD2<Float>) -> Bool) -> [SIMD2<Float>] {
        var result: [SIMD2<Float>] = []
        var anchor = 0
        while anchor < points.count - 1 {
            var next = points.count - 1
            while next > anchor + 1 && !clear(points[anchor], points[next], reach: reach, target: target, blocked, wall: wall) { next -= 1 }
            result.append(points[next])
            anchor = next
        }
        return result
    }

    /// Attorno al giocatore i mobili non contano: la sua sagoma puo' finire nella mesh. I muri si'.
    private static func clear(_ a: SIMD2<Float>, _ b: SIMD2<Float>, reach: Float, target: SIMD2<Float>,
                              _ blocked: (SIMD2<Float>) -> Bool, wall: (SIMD2<Float>) -> Bool) -> Bool {
        let length = simd_distance(a, b)
        // Piu' fitto della pianta: a passi lunghi si saltava uno spigolo, e il fantasma ci restava piantato.
        let steps = max(1, Int((length / 0.06).rounded(.up)))
        for index in 1...steps {
            let point = a + (b - a) * (Float(index) / Float(steps))
            let left = simd_distance(point, target)
            if left > personal && wall(point) { return false }
            if left > reach && blocked(point) { return false }
        }
        return true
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

    /// Fra un'ondata e l'altra.
    public mutating func restore() {
        guard !dead else { return }
        value = 100
    }
}
