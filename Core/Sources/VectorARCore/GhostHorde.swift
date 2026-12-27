import Foundation
import simd

/// Difficolta' scelta prima di iniziare: decide da dove si parte e quanto si sale.
public enum GhostLevel: String, CaseIterable, Sendable {
    case normal, hard, nightmare

    public var title: String {
        switch self {
        case .normal: tr("Normale", "Normal")
        case .hard: tr("Difficile", "Hard")
        case .nightmare: tr("Incubo", "Nightmare")
        }
    }
}

/// Un'ondata. I numeri vengono da partite simulate: con questa crescita un giocatore
/// esperto arriva verso la nona a Normale, la sesta a Difficile, la terza a Incubo.
public struct WaveRules: Sendable {
    public let count: Int
    /// Quanti possono stare in piedi insieme.
    public let crowd: Int
    public let attackers: Int
    public let screamersAtOnce: Int
    public let screamShare: Float
    /// Fantasmi rossi nell'ondata, e quanti in piedi insieme.
    public let crimsons: Int
    public let crimsonsAtOnce: Int
    public let entryInterval: Float
    /// Respiro dopo ogni manata.
    public let breather: Float
    public let screamDamage: Float = 18
    public let screamSpeed: Float
    private let base: GhostTuning
    /// Provata sul telefono, l'andatura calcolata era troppo svelta del dieci per cento.
    private static let calm: Float = 0.9

    public init(level: GhostLevel, wave: Int) {
        let step = Float(max(1, wave) - 1)
        let start: (health: Float, growth: Float, speed: Float, pace: Float, limit: Float, windup: Float,
                    slap: Float, count: Float, more: Float, crowd: Int, attackers: Int, screams: Int, crimson: Int, interval: Float)
        switch level {
        case .normal: start = (40, 0.12, 0.80, 0.030, 1.30, 0.60, 25, 4, 1.5, 2, 1, 4, 8, 2.4)
        case .hard: start = (44, 0.16, 0.95, 0.035, 1.45, 0.50, 30, 5, 2, 3, 1, 3, 6, 1.9)
        case .nightmare: start = (60, 0.20, 1.15, 0.040, 1.60, 0.42, 34, 6, 2.5, 4, 2, 2, 4, 1.4)
        }
        // Quando salta la luce, meno fantasmi e piu' lenti: si impara a usare la torcia.
        let blackout = wave == Darkness.blackout(level)
        let full = min(36, Int(start.count + start.more * step))
        count = blackout ? Int((Float(full) * 0.75).rounded()) : full
        crowd = min(GhostHorde.crowd, start.crowd + max(1, wave) / 3)
        attackers = min(4, start.attackers + Int(step) / 4)
        screamersAtOnce = 1 + wave / 7
        screamShare = wave < start.screams ? 0 : min(0.35, 0.15 + 0.03 * Float(wave - start.screams))
        crimsons = wave < start.crimson ? 0 : min(4, 1 + (wave - start.crimson) / 2)
        crimsonsAtOnce = wave < start.crimson + 6 ? 1 : 2
        entryInterval = max(0.6, start.interval - 0.1 * step)
        breather = max(0.1, 0.4 - 0.03 * step)
        screamSpeed = min(4.5, 3 + 0.1 * step)
        var tuning = GhostTuning()
        tuning.health = start.health * (1 + start.growth * step)
        tuning.speed = Self.calm * min(start.limit, start.speed + start.pace * step) * (blackout ? 0.9 : 1)
        tuning.windup = max(0.3, start.windup - 0.012 * step)
        tuning.slapDamage = start.slap
        tuning.emergeDuration = max(1.2, 1.9 - 0.07 * step)
        base = tuning
    }

    public func tuning(_ kind: GhostKind) -> GhostTuning {
        var tuning = base
        tuning.kind = kind
        switch kind {
        case .shroud: break
        case .screamer:
            tuning.health *= 0.8
            tuning.speed *= 0.85
        case .crimson:
            tuning.health *= 3
            tuning.speed *= 0.9
            tuning.slapDamage *= 1.2
        case .mini:
            // La vita e' quella di un fantasma intero: sono la taglia e la fretta a renderli difficili.
            tuning.scale = 0.3
            tuning.speed *= 1.35
            tuning.slapDamage /= 3
            tuning.attackDistance = 0.75
            tuning.slapReach = 1.05
            tuning.windup *= 0.8
            tuning.recovery = 0.9
            tuning.remains = 1.8
        }
        return tuning
    }

    /// Urlatori e rossi distribuiti lungo l'ondata, mai tutti insieme.
    public var lineup: [GhostKind] {
        var screamers: Float = 0
        var result: [GhostKind] = (0..<count).map { index in
            guard Float(index + 1) * screamShare - screamers >= 0.999 else { return .shroud }
            screamers += 1
            return .screamer
        }
        for index in 0..<crimsons {
            // Mai fra i primi: si deve capire l'ondata prima che arrivi il peggio.
            let wanted = min(count, (2 * index + 1) * count / (2 * crimsons) + 1)
            guard let place = (wanted..<count).first(where: { result[$0] == .shroud }) else { continue }
            result[place] = .crimson
        }
        return result
    }
}

/// I fantasmi di un'ondata, da uno o piu' ingressi. Escono a turno, si tengono
/// scostati e si alternano nel colpire: tutti insieme non lascerebbero scampo.
public struct GhostHorde: Sendable {
    public static let crowd = 6
    /// Due posti in piu' per i lenzuoli che stanno ancora cadendo.
    public static let big = crowd + 2
    /// I fantasmini hanno posti loro, con una stoffa piu' leggera: quattro vivi e due che cadono.
    public static let minis = 4
    public static let capacity = big + minis + 2
    private static func bodyWidth(_ kind: GhostKind?) -> Float { kind == .mini ? 0.22 : 0.6 }

    public let rules: WaveRules
    public let gates: [GhostGate]
    /// Posti fissi: chi disegna tiene un lenzuolo per posto e lo riusa.
    public private(set) var slots = [Ghost?](repeating: nil, count: GhostHorde.capacity)
    /// Cambia a ogni nuovo occupante del posto.
    public private(set) var serials = [Int](repeating: 0, count: GhostHorde.capacity)
    public private(set) var waiting: [GhostKind]
    private var sinceEntry: [Float]
    /// A che entrata e' toccata a ogni ingresso; zero se ancora mai.
    private var lastEntry: [Int]
    /// L'ingresso da cui si comincia.
    private let first: Int
    private var lastTurn = [Int](repeating: 0, count: GhostHorde.capacity)
    private var turns = 0
    private var rest: Float = 0
    private var hush: Float = 0
    private var spawned = 0
    private var miniRest: Float = 0
    /// Secondi prima che entri il primo.
    private var delay: Float

    public init(gates: [GhostGate], rules: WaveRules, first: Int = 0, delay: Float = 0) {
        self.delay = delay
        self.gates = gates
        self.rules = rules
        waiting = gates.isEmpty ? [] : rules.lineup
        let first = gates.isEmpty ? 0 : max(0, first) % gates.count
        self.first = first
        lastEntry = [Int](repeating: 0, count: gates.count)
        // Il primo entra subito, gli altri ingressi si svegliano sfalsati.
        sinceEntry = gates.indices.map { rules.entryInterval * (1 - 0.5 * Float(($0 - first + gates.count) % gates.count)) }
    }

    public var living: Int { slots.filter { $0?.alive == true }.count }
    /// In piedi fra quelli dell'ondata: i fantasmini sono in piu'.
    private var standingCrowd: Int { living(where: { $0 != .mini }) }
    private func living(where match: (GhostKind) -> Bool) -> Int { slots.filter { $0.map { $0.alive && match($0.kind) } ?? false }.count }
    public var remaining: Int { waiting.count + living }
    public var finished: Bool { waiting.isEmpty && slots.allSatisfy { $0 == nil } }
    private var present: [Int] { slots.indices.filter { slots[$0]?.alive == true } }

    /// `sight` risponde se dal punto dato si vede il giocatore. `visible` e `guide` servono in una casa intera:
    /// chi non si vede segue `guide`, il prossimo punto della strada verso il giocatore.
    public mutating func update(_ dt: Float, player: SIMD3<Float>, sight: (SIMD3<Float>) -> Bool = { _ in true },
                                wall: (SIMD2<Float>) -> Bool = { _ in false },
                                visible: (SIMD3<Float>) -> Bool = { _ in true },
                                guide: (SIMD2<Float>) -> SIMD2<Float>? = { _ in nil },
                                blocked: (SIMD2<Float>) -> Bool) -> [(slot: Int, event: GhostEvent)] {
        guard dt.isFinite, dt > 0 else { return [] }
        for index in slots.indices where slots[index]?.phase == .gone { slots[index] = nil }
        admit(dt)
        rest = max(0, rest - dt)
        miniRest = max(0, miniRest - dt)
        hush = max(0, hush - dt)
        for index in slots.indices { slots[index]?.look(dt, player: player, visible: visible, guide: guide) }

        let chosen = nextAttackers(player: player) + nextScreamers(player: player) + nextMinis(player: player)
        let caster = nextCaster(player: player)
        let places = slots.map { ghost in ghost.map { SIMD2<Float>($0.pose.position.x, $0.pose.position.z) } }
        // Chi e' in un'altra stanza non fa posto a nessuno.
        let standing = present.filter { slots[$0]?.remote == false }
        var events: [(slot: Int, event: GhostEvent)] = []
        var thrown: [Ghost] = []
        var lost: [Int] = []
        for index in slots.indices {
            guard var ghost = slots[index] else { continue }
            // I grandi non si scansano per un fantasmino.
            let others = standing.filter { $0 != index && (ghost.kind == .mini || slots[$0]?.kind != .mini) }.compactMap { places[$0] }
            // Il raggio verso il giocatore serve solo a chi sta per decidere se urlare.
            let near = simd_distance(ghost.pose.position, player) < ghost.tuning.screamRange + 1.5
            let sees = ghost.kind == .screamer && ghost.phase == .hunting ? near && sight(ghost.mouth)
                : index == caster ? sight(ghost.mouth) : true
            for event in ghost.update(dt, player: player, mayAttack: chosen.contains(index), others: others,
                                      sight: sees, mayCast: index == caster, wall: wall, guide: guide, blocked: blocked) {
                switch event {
                case .slap where ghost.kind == .mini, .missed where ghost.kind == .mini:
                    miniRest = 0.35
                    turns += 1
                    lastTurn[index] = turns
                case .cast:
                    thrown.append(ghost)
                case .lost where ghost.kind == .mini:
                    lost.append(index)
                case .slap, .missed:
                    rest = rules.breather
                    turns += 1
                    lastTurn[index] = turns
                case .scream:
                    hush = 0.6
                    turns += 1
                    lastTurn[index] = turns
                case .lost:
                    // Riparte da un altro ingresso: chi non arriva mai terrebbe aperta l'ondata.
                    let current = gates.firstIndex(of: ghost.gate) ?? 0
                    ghost.reenter(from: gates[(current + 1) % gates.count])
                    serials[index] += 1
                default: break
                }
                events.append((index, event))
            }
            slots[index] = ghost
        }
        // Un fantasmino che non trova la strada svanisce: non ha un ingresso da cui ripartire.
        for index in lost { slots[index] = nil }
        for ghost in thrown { hurl(from: ghost, player: player, wall: wall, blocked: blocked) }
        keepApart(dt, player: SIMD2<Float>(player.x, player.z), blocked: blocked)
        return events
    }

    private mutating func admit(_ dt: Float) {
        guard delay <= 0 else { delay -= dt; return }
        for gate in gates.indices { sinceEntry[gate] += dt }
        // Tocca a chi non fa entrare nessuno da piu' tempo. Scorrendoli sempre dal primo, a stanza piena
        // ogni posto che si liberava andava a lui, e gli altri ingressi restavano deserti.
        let count = gates.count
        let queue = gates.indices.sorted {
            (lastEntry[$0], ($0 - first + count) % count) < (lastEntry[$1], ($1 - first + count) % count)
        }
        for gate in queue {
            guard standingCrowd < rules.crowd, sinceEntry[gate] >= rules.entryInterval,
                  let slot = slots[..<Self.big].firstIndex(where: { $0 == nil }),
                  let next = waiting.firstIndex(where: {
                      $0 != .crimson || living(where: { $0 == .crimson }) < rules.crimsonsAtOnce
                  }) else { continue }
            // Andature diverse, o avanzerebbero in fila come soldatini.
            let pace: [Float] = [1, 0.88, 1.12, 0.94, 1.06]
            let sides: [Float] = [1, -1, 0.5, -0.5, 0.8]
            var tuning = rules.tuning(waiting.remove(at: next))
            tuning.speed *= pace[spawned % pace.count]
            slots[slot] = Ghost(gate: gates[gate], tuning: tuning, offset: Float(spawned % 7) * 1.7,
                                side: sides[spawned % sides.count])
            serials[slot] += 1
            lastTurn[slot] = 0
            spawned += 1
            lastEntry[gate] = spawned
            sinceEntry[gate] = 0
        }
    }

    /// Due fantasmini attorno al giocatore, davanti a lui rispetto a chi li lancia: cadergli alle
    /// spalle, dove il segno a terra non si vede, sarebbe solo sfortuna.
    private mutating func hurl(from ghost: Ghost, player: SIMD3<Float>, wall: (SIMD2<Float>) -> Bool,
                               blocked: (SIMD2<Float>) -> Bool) {
        let center = SIMD2<Float>(player.x, player.z)
        let source = ghost.pose.world([0, 1.55, 0.35])
        let away = SIMD2<Float>(source.x, source.z) - center
        let base = atan2(away.y, away.x)
        let floor = ghost.gate.center.y
        for sign in [Float(1), -1] {
            guard let slot = slots.indices.dropFirst(Self.big).first(where: { slots[$0] == nil }) else { return }
            var free: SIMD2<Float>?
            search: for angle: Float in [0.75, 1.1, 0.4, 1.5, 1.9] {
                for distance: Float in [1, 1.3, 0.8] {
                    let turn = base + sign * angle
                    let place = center + SIMD2<Float>(cos(turn), sin(turn)) * distance
                    if !wall(place), !blocked(place), GhostPath.unwalled(place, center, wall: wall) {
                        free = place
                        break search
                    }
                }
            }
            guard let spot = free else { continue }
            slots[slot] = Ghost(thrown: source, landing: [spot.x, floor, spot.y], gate: ghost.gate,
                                tuning: rules.tuning(.mini), offset: Float(spawned % 7) * 1.7, side: sign)
            serials[slot] += 1
            lastTurn[slot] = 0
            spawned += 1
        }
    }

    private func distance(_ index: Int, _ player: SIMD3<Float>) -> Float {
        guard let place = slots[index]?.pose.position else { return .infinity }
        return simd_distance(SIMD2<Float>(place.x, place.z), SIMD2<Float>(player.x, player.z))
    }

    /// Fra quelli a tiro tocca a chi aspetta da piu' tempo, senza superare quanti
    /// possono colpire insieme. Se nessuno e' arrivato, avanzano i piu' vicini.
    private func nextAttackers(player: SIMD3<Float>) -> [Int] {
        let shrouds = present.filter { slots[$0]?.kind == .shroud || slots[$0]?.kind == .crimson }
        // Chi lancia sta lontano: non toglie il turno a chi e' arrivato.
        let places = rules.attackers - shrouds.filter { slots[$0].map { $0.attacking && !$0.casting } ?? false }.count
        guard rest == 0, places > 0 else { return [] }
        let free = shrouds.filter { slots[$0]?.phase == .hunting }
        let range = GhostTuning().attackDistance + Ghost.waitingGap + 0.15
        let ready = free.filter { distance($0, player) <= range }
        let ordered = ready.isEmpty ? free.sorted { distance($0, player) < distance($1, player) }
            : ready.sorted { (lastTurn[$0], distance($0, player)) < (lastTurn[$1], distance($1, player)) }
        return Array(ordered.prefix(places))
    }

    /// Due alla volta, con un turno loro: contati fra i grandi li farebbero stare a guardare.
    private func nextMinis(player: SIMD3<Float>) -> [Int] {
        let minis = present.filter { slots[$0]?.kind == .mini }
        let places = 2 - minis.filter { slots[$0]?.attacking == true }.count
        guard miniRest == 0, places > 0 else { return [] }
        let free = minis.filter { slots[$0]?.phase == .hunting }
        return Array(free.sorted { (lastTurn[$0], distance($0, player)) < (lastTurn[$1], distance($1, player)) }.prefix(places))
    }

    /// Uno solo per volta, e solo se ci stanno altri due fantasmini.
    private func nextCaster(player: SIMD3<Float>) -> Int? {
        guard living(where: { $0 == .mini }) <= Self.minis - 2,
              slots.dropFirst(Self.big).filter({ $0 == nil }).count >= 2,
              !present.contains(where: { slots[$0]?.casting == true }) else { return nil }
        return present.filter { slots[$0]?.readyToCast == true }.min { distance($0, player) < distance($1, player) }
    }

    private func nextScreamers(player: SIMD3<Float>) -> [Int] {
        let screamers = present.filter { slots[$0]?.kind == .screamer }
        let places = rules.screamersAtOnce - screamers.filter { slots[$0]?.attacking == true }.count
        guard hush == 0, places > 0 else { return [] }
        let free = screamers.filter { slots[$0]?.phase == .hunting }
        return Array(free.sorted { (lastTurn[$0], distance($0, player)) < (lastTurn[$1], distance($1, player)) }.prefix(places))
    }

    /// Chi colpisce insieme punta allo stesso posto e la sola repulsione non basta:
    /// sotto questa distanza i lenzuoli si compenetrano.
    private mutating func keepApart(_ dt: Float, player: SIMD2<Float>, blocked: (SIMD2<Float>) -> Bool) {
        func place(_ index: Int) -> SIMD2<Float> {
            let position = slots[index]?.pose.position ?? .zero
            return SIMD2<Float>(position.x, position.z)
        }
        let loose = present.filter { slots[$0]?.phase != .emerging && slots[$0]?.remote == false }
        for (order, first) in loose.enumerated() {
            for second in loose.dropFirst(order + 1) {
                let a = place(first), b = place(second)
                let delta = b - a
                let distance = simd_length(delta)
                let width = (Self.bodyWidth(slots[first]?.kind) + Self.bodyWidth(slots[second]?.kind)) / 2
                guard distance < width else { continue }
                // Di fianco rispetto al giocatore, o si scavalcherebbero avanti e indietro.
                let toward = player - (a + b) / 2
                let reach = max(simd_length(toward), 1e-6)
                var across = SIMD2<Float>(-toward.y, toward.x) / reach
                if simd_dot(across, delta) < 0 { across = -across }
                let direction = simd_normalize((distance > 0.001 ? delta / distance : .zero) + across)
                let amount = min(width - distance, 1.2 * dt) / 2
                slots[first]?.nudge(direction * -amount, blocked: blocked)
                slots[second]?.nudge(direction * amount, blocked: blocked)
            }
        }
    }

    mutating func carrySerials(from other: GhostHorde) { serials = other.serials }

    public mutating func hit(_ slot: Int, damage: Float, head: Bool) -> Bool {
        guard slots.indices.contains(slot) else { return false }
        return slots[slot]?.hit(damage: damage, head: head) ?? false
    }

    /// I fantasmi sulla linea di tiro, dal piu' vicino. Chi e' ancora dentro il muro non conta.
    public func intersections(origin: SIMD3<Float>, direction: SIMD3<Float>, range: Float,
                              girth: Float = 0) -> [(slot: Int, distance: Float, head: Bool)] {
        var found: [(slot: Int, distance: Float, head: Bool)] = []
        for index in slots.indices {
            guard let ghost = slots[index], !ghost.remote,
                  let hit = ghost.intersection(origin: origin, direction: direction, range: range, girth: girth),
                  exposed(ghost, at: origin + direction * hit.distance) else { continue }
            found.append((index, hit.distance, hit.head))
        }
        return found.sorted { $0.distance < $1.distance }
    }

    /// Chi e' ancora oltre la soglia sta dentro il muro.
    private func exposed(_ ghost: Ghost, at point: SIMD3<Float>) -> Bool {
        ghost.phase != .emerging || ghost.landing != nil || ghost.gate.side(of: point) >= 0
    }

    /// I fantasmi entro `radius` da un punto, dal piu' vicino, con la distanza dal corpo e il punto colpito.
    public func around(_ center: SIMD3<Float>, radius: Float) -> [(slot: Int, distance: Float, point: SIMD3<Float>)] {
        var found: [(slot: Int, distance: Float, point: SIMD3<Float>)] = []
        for index in slots.indices {
            guard let ghost = slots[index], ghost.alive, !ghost.remote else { continue }
            let nearest = [Float(0.3), 0.7, 1.1, 1.5].map { ghost.pose.world([0, $0, 0]) }
                .min { simd_distance_squared($0, center) < simd_distance_squared($1, center) }
            guard let nearest, exposed(ghost, at: nearest) else { continue }
            let distance = max(0, simd_distance(nearest, center) - 0.2 * ghost.pose.scale)
            if distance <= radius { found.append((index, distance, nearest)) }
        }
        return found.sorted { $0.distance < $1.distance }
    }
}
