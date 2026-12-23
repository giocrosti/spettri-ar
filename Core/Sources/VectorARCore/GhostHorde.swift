import Foundation
import simd

/// Difficolta' scelta prima di iniziare: decide da dove si parte e quanto si sale.
public enum GhostLevel: String, CaseIterable, Sendable {
    case normal, hard, nightmare

    public var title: String {
        switch self {
        case .normal: "Normale"
        case .hard: "Difficile"
        case .nightmare: "Incubo"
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
                    slap: Float, count: Float, more: Float, crowd: Int, attackers: Int, screams: Int, interval: Float)
        switch level {
        case .normal: start = (40, 0.12, 0.80, 0.030, 1.30, 0.60, 25, 4, 1.5, 2, 1, 4, 2.4)
        case .hard: start = (44, 0.16, 0.95, 0.035, 1.45, 0.50, 30, 5, 2, 3, 1, 3, 1.9)
        case .nightmare: start = (60, 0.20, 1.15, 0.040, 1.60, 0.42, 34, 6, 2.5, 4, 2, 2, 1.4)
        }
        count = min(36, Int(start.count + start.more * step))
        crowd = min(GhostHorde.crowd, start.crowd + max(1, wave) / 3)
        attackers = min(4, start.attackers + Int(step) / 4)
        screamersAtOnce = 1 + wave / 7
        screamShare = wave < start.screams ? 0 : min(0.35, 0.15 + 0.03 * Float(wave - start.screams))
        entryInterval = max(0.6, start.interval - 0.1 * step)
        breather = max(0.1, 0.4 - 0.03 * step)
        screamSpeed = min(4.5, 3 + 0.1 * step)
        var tuning = GhostTuning()
        tuning.health = start.health * (1 + start.growth * step)
        tuning.speed = Self.calm * min(start.limit, start.speed + start.pace * step)
        tuning.windup = max(0.3, start.windup - 0.012 * step)
        tuning.slapDamage = start.slap
        tuning.emergeDuration = max(1.2, 1.9 - 0.07 * step)
        base = tuning
    }

    public func tuning(_ kind: GhostKind) -> GhostTuning {
        var tuning = base
        tuning.kind = kind
        if kind == .screamer {
            tuning.health *= 0.8
            tuning.speed *= 0.85
        }
        return tuning
    }

    /// Urlatori distribuiti lungo l'ondata, mai tutti insieme.
    public var lineup: [GhostKind] {
        var screamers: Float = 0
        return (0..<count).map { index in
            guard Float(index + 1) * screamShare - screamers >= 0.999 else { return .shroud }
            screamers += 1
            return .screamer
        }
    }
}

/// I fantasmi di un'ondata, da uno o piu' ingressi. Escono a turno, si tengono
/// scostati e si alternano nel colpire: tutti insieme non lascerebbero scampo.
public struct GhostHorde: Sendable {
    public static let crowd = 6
    /// Due posti in piu' per i lenzuoli che stanno ancora cadendo.
    public static let capacity = crowd + 2
    private static let bodyWidth: Float = 0.6

    public let rules: WaveRules
    public let gates: [GhostGate]
    /// Posti fissi: chi disegna tiene un lenzuolo per posto e lo riusa.
    public private(set) var slots = [Ghost?](repeating: nil, count: GhostHorde.capacity)
    /// Cambia a ogni nuovo occupante del posto.
    public private(set) var serials = [Int](repeating: 0, count: GhostHorde.capacity)
    public private(set) var waiting: [GhostKind]
    private var sinceEntry: [Float]
    private var lastTurn = [Int](repeating: 0, count: GhostHorde.capacity)
    private var turns = 0
    private var rest: Float = 0
    private var hush: Float = 0
    private var spawned = 0

    public init(gates: [GhostGate], rules: WaveRules) {
        self.gates = gates
        self.rules = rules
        waiting = gates.isEmpty ? [] : rules.lineup
        // Il primo entra subito, gli altri ingressi si svegliano sfalsati.
        sinceEntry = gates.indices.map { rules.entryInterval * (1 - 0.5 * Float($0)) }
    }

    public var living: Int { slots.filter { $0?.alive == true }.count }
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
        hush = max(0, hush - dt)
        for index in slots.indices { slots[index]?.look(dt, player: player, visible: visible, guide: guide) }

        let chosen = nextAttackers(player: player) + nextScreamers(player: player)
        let places = slots.map { ghost in ghost.map { SIMD2<Float>($0.pose.position.x, $0.pose.position.z) } }
        // Chi e' in un'altra stanza non fa posto a nessuno.
        let standing = present.filter { slots[$0]?.remote == false }
        var events: [(slot: Int, event: GhostEvent)] = []
        for index in slots.indices {
            guard var ghost = slots[index] else { continue }
            let others = standing.filter { $0 != index }.compactMap { places[$0] }
            // Il raggio verso il giocatore serve solo a chi sta per decidere se urlare.
            let near = simd_distance(ghost.pose.position, player) < ghost.tuning.screamRange + 1.5
            let sees = ghost.kind == .screamer && ghost.phase == .hunting ? near && sight(ghost.mouth) : true
            for event in ghost.update(dt, player: player, mayAttack: chosen.contains(index), others: others,
                                      sight: sees, wall: wall, guide: guide, blocked: blocked) {
                switch event {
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
        keepApart(dt, player: SIMD2<Float>(player.x, player.z), blocked: blocked)
        return events
    }

    private mutating func admit(_ dt: Float) {
        for gate in gates.indices {
            sinceEntry[gate] += dt
            guard !waiting.isEmpty, living < rules.crowd, sinceEntry[gate] >= rules.entryInterval,
                  let slot = slots.firstIndex(where: { $0 == nil }) else { continue }
            // Andature diverse, o avanzerebbero in fila come soldatini.
            let pace: [Float] = [1, 0.88, 1.12, 0.94, 1.06]
            let sides: [Float] = [1, -1, 0.5, -0.5, 0.8]
            var tuning = rules.tuning(waiting.removeFirst())
            tuning.speed *= pace[spawned % pace.count]
            slots[slot] = Ghost(gate: gates[gate], tuning: tuning, offset: Float(spawned % 7) * 1.7,
                                side: sides[spawned % sides.count])
            serials[slot] += 1
            lastTurn[slot] = 0
            spawned += 1
            sinceEntry[gate] = 0
        }
    }

    private func distance(_ index: Int, _ player: SIMD3<Float>) -> Float {
        guard let place = slots[index]?.pose.position else { return .infinity }
        return simd_distance(SIMD2<Float>(place.x, place.z), SIMD2<Float>(player.x, player.z))
    }

    /// Fra quelli a tiro tocca a chi aspetta da piu' tempo, senza superare quanti
    /// possono colpire insieme. Se nessuno e' arrivato, avanzano i piu' vicini.
    private func nextAttackers(player: SIMD3<Float>) -> [Int] {
        let shrouds = present.filter { slots[$0]?.kind == .shroud }
        let places = rules.attackers - shrouds.filter { slots[$0]?.attacking == true }.count
        guard rest == 0, places > 0 else { return [] }
        let free = shrouds.filter { slots[$0]?.phase == .hunting }
        let range = GhostTuning().attackDistance + Ghost.waitingGap + 0.15
        let ready = free.filter { distance($0, player) <= range }
        let ordered = ready.isEmpty ? free.sorted { distance($0, player) < distance($1, player) }
            : ready.sorted { (lastTurn[$0], distance($0, player)) < (lastTurn[$1], distance($1, player)) }
        return Array(ordered.prefix(places))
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
                guard distance < Self.bodyWidth else { continue }
                // Di fianco rispetto al giocatore, o si scavalcherebbero avanti e indietro.
                let toward = player - (a + b) / 2
                let reach = max(simd_length(toward), 1e-6)
                var across = SIMD2<Float>(-toward.y, toward.x) / reach
                if simd_dot(across, delta) < 0 { across = -across }
                let direction = simd_normalize((distance > 0.001 ? delta / distance : .zero) + across)
                let amount = min(Self.bodyWidth - distance, 1.2 * dt) / 2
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
    public func intersections(origin: SIMD3<Float>, direction: SIMD3<Float>,
                              range: Float) -> [(slot: Int, distance: Float, head: Bool)] {
        var found: [(slot: Int, distance: Float, head: Bool)] = []
        for index in slots.indices {
            guard let ghost = slots[index], !ghost.remote,
                  let hit = ghost.intersection(origin: origin, direction: direction, range: range) else { continue }
            if ghost.phase == .emerging && ghost.gate.side(of: origin + direction * hit.distance) < 0 { continue }
            found.append((index, hit.distance, hit.head))
        }
        return found.sorted { $0.distance < $1.distance }
    }
}
