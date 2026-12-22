import Foundation
import simd

/// Quanto e' dura la partita. Cambiano ritmo, resistenza e quanti colpiscono insieme.
public enum GhostLevel: String, CaseIterable, Sendable {
    case normal, hard, nightmare

    public var title: String {
        switch self {
        case .normal: "Normale"
        case .hard: "Difficile"
        case .nightmare: "Incubo"
        }
    }

    public var tuning: GhostTuning {
        var tuning = GhostTuning()
        tuning.slapDamage = 34
        switch self {
        case .normal:
            tuning.speed = 0.95; tuning.windup = 0.5; tuning.emergeDuration = 1.9
        case .hard:
            tuning.health = 60
            tuning.speed = 1.05; tuning.windup = 0.45; tuning.emergeDuration = 1.8
        case .nightmare:
            tuning.health = 82
            tuning.speed = 1.25; tuning.windup = 0.38; tuning.emergeDuration = 1.5
        }
        return tuning
    }

    /// Colpi al corpo con la pistola di partenza. Alla testa ne servono meno.
    public var shots: Int { Int((tuning.health / WeaponKind.p9.configuration.damage).rounded(.up)) }
    public var attackers: Int { self == .nightmare ? 3 : 2 }
    public var entryInterval: Float {
        switch self {
        case .normal, .hard: 1.2
        case .nightmare: 0.9
        }
    }
    /// Respiro dopo ogni manata.
    public var breather: Float {
        switch self {
        case .normal: 0.3
        case .hard: 0.25
        case .nightmare: 0.1
        }
    }
}

/// Piu' fantasmi dallo stesso ingresso. Escono uno dopo l'altro, si tengono
/// scostati e colpiscono a turno: tutti insieme non lascerebbero scampo.
public struct GhostPack: Sendable {
    public static let sizes = 1...5
    private static let bodyWidth: Float = 0.6

    public let level: GhostLevel
    public private(set) var members: [Ghost]
    /// Quanti hanno gia' cominciato a entrare; gli altri aspettano fuori.
    public private(set) var entered = 1
    private var sinceEntry: Float = 0
    private var rest: Float = 0
    private var turns = 0
    /// Quando ha colpito l'ultima volta ciascuno, contando i turni.
    private var lastTurn: [Int]

    public init(gate: GhostGate, count: Int, level: GhostLevel = .hard) {
        self.level = level
        let tuning = level.tuning
        let total = min(Self.sizes.upperBound, max(Self.sizes.lowerBound, count))
        // Andature diverse, o avanzerebbero in fila come soldatini.
        let pace: [Float] = [1, 0.88, 1.12, 0.94, 1.06]
        let sides: [Float] = [1, -1, 0.5, -0.5, 0.8]
        lastTurn = [Int](repeating: 0, count: total)
        members = (0..<total).map { index in
            var own = tuning
            own.speed *= pace[index % pace.count]
            return Ghost(gate: gate, tuning: own, offset: Float(index) * 1.7, side: sides[index % sides.count])
        }
    }

    public var living: Int { members.filter(\.alive).count }
    public var entering: Bool { entered < members.count || members.contains { $0.phase == .emerging } }
    public var finished: Bool { members.allSatisfy { $0.phase == .gone } }

    public mutating func update(_ dt: Float, player: SIMD3<Float>,
                                blocked: (SIMD2<Float>) -> Bool) -> [(member: Int, event: GhostEvent)] {
        guard dt.isFinite, dt > 0 else { return [] }
        sinceEntry += dt
        if entered < members.count && sinceEntry >= level.entryInterval {
            entered += 1
            sinceEntry = 0
        }
        rest = max(0, rest - dt)
        let chosen = nextAttackers(player: player)
        let places = (0..<entered).map { SIMD2<Float>(members[$0].pose.position.x, members[$0].pose.position.z) }
        var events: [(member: Int, event: GhostEvent)] = []
        for index in 0..<entered {
            let others = (0..<entered).filter { $0 != index && members[$0].alive }.map { places[$0] }
            for event in members[index].update(dt, player: player, mayAttack: chosen.contains(index), others: others, blocked: blocked) {
                switch event {
                case .slap, .missed:
                    rest = level.breather
                    turns += 1
                    lastTurn[index] = turns
                default: break
                }
                events.append((index, event))
            }
        }
        keepApart(dt, player: SIMD2<Float>(player.x, player.z), blocked: blocked)
        return events
    }

    /// Chi colpisce insieme punta allo stesso posto e la sola repulsione non basta:
    /// sotto questa distanza i lenzuoli si compenetrano.
    private mutating func keepApart(_ dt: Float, player: SIMD2<Float>, blocked: (SIMD2<Float>) -> Bool) {
        func place(_ index: Int) -> SIMD2<Float> {
            SIMD2<Float>(members[index].pose.position.x, members[index].pose.position.z)
        }
        let present = (0..<entered).filter { members[$0].alive && members[$0].phase != .emerging }
        for (order, first) in present.enumerated() {
            for second in present.dropFirst(order + 1) {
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
                members[first].nudge(direction * -amount, blocked: blocked)
                members[second].nudge(direction * amount, blocked: blocked)
            }
        }
    }

    /// Fra quelli a tiro tocca a chi aspetta da piu' tempo, senza superare quanti
    /// possono colpire insieme. Se nessuno e' arrivato, avanzano i piu' vicini.
    private func nextAttackers(player: SIMD3<Float>) -> [Int] {
        let places = level.attackers - members.filter(\.attacking).count
        guard rest == 0, places > 0 else { return [] }
        func distance(_ index: Int) -> Float {
            let place = members[index].pose.position
            return simd_distance(SIMD2<Float>(place.x, place.z), SIMD2<Float>(player.x, player.z))
        }
        let free = (0..<entered).filter { members[$0].phase == .hunting }
        let ready = free.filter { distance($0) <= members[$0].tuning.attackDistance + Ghost.waitingGap + 0.15 }
        let ordered = ready.isEmpty ? free.sorted { distance($0) < distance($1) }
            : ready.sorted { (lastTurn[$0], distance($0)) < (lastTurn[$1], distance($1)) }
        return Array(ordered.prefix(places))
    }

    public mutating func hit(_ member: Int, damage: Float, head: Bool) -> Bool {
        guard members.indices.contains(member) else { return false }
        return members[member].hit(damage: damage, head: head)
    }

    /// Il primo fantasma sulla linea di tiro. Chi e' ancora dentro il muro non conta.
    public func intersection(origin: SIMD3<Float>, direction: SIMD3<Float>,
                             range: Float) -> (member: Int, distance: Float, head: Bool)? {
        var best: (member: Int, distance: Float, head: Bool)?
        for index in 0..<entered {
            let ghost = members[index]
            guard let hit = ghost.intersection(origin: origin, direction: direction, range: range),
                  hit.distance < best?.distance ?? .infinity else { continue }
            if ghost.phase == .emerging && ghost.gate.side(of: origin + direction * hit.distance) < 0 { continue }
            best = (index, hit.distance, hit.head)
        }
        return best
    }
}
