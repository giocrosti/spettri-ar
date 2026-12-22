import Foundation
import simd

/// Piu' fantasmi dallo stesso ingresso. Escono uno dopo l'altro, si tengono
/// scostati e colpiscono a turno: tutti insieme non lascerebbero scampo.
public struct GhostPack: Sendable {
    public static let sizes = 1...5
    /// Il primo ha gia' lasciato libero il varco quando spunta il secondo.
    public static let entryInterval: Float = 2
    public static let breather: Float = 0.8

    public private(set) var members: [Ghost]
    /// Quanti hanno gia' cominciato a entrare; gli altri aspettano fuori.
    public private(set) var entered = 1
    private var sinceEntry: Float = 0
    private var rest: Float = 0
    private var turns = 0
    /// Quando ha colpito l'ultima volta ciascuno, contando i turni.
    private var lastTurn: [Int]

    public init(gate: GhostGate, count: Int, tuning: GhostTuning = GhostTuning()) {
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
        if entered < members.count && sinceEntry >= Self.entryInterval {
            entered += 1
            sinceEntry = 0
        }
        rest = max(0, rest - dt)
        let turn = nextAttacker(player: player)
        let places = (0..<entered).map { SIMD2<Float>(members[$0].pose.position.x, members[$0].pose.position.z) }
        var events: [(member: Int, event: GhostEvent)] = []
        for index in 0..<entered {
            let others = (0..<entered).filter { $0 != index && members[$0].alive }.map { places[$0] }
            for event in members[index].update(dt, player: player, mayAttack: turn == index, others: others, blocked: blocked) {
                switch event {
                case .slap, .missed:
                    rest = Self.breather
                    turns += 1
                    lastTurn[index] = turns
                default: break
                }
                events.append((index, event))
            }
        }
        return events
    }

    /// Fra quelli a tiro tocca a chi aspetta da piu' tempo, e mai mentre un altro
    /// sta colpendo. Se nessuno e' arrivato, avanza il piu' vicino.
    private func nextAttacker(player: SIMD3<Float>) -> Int? {
        guard rest == 0, !members.contains(where: \.attacking) else { return nil }
        func distance(_ index: Int) -> Float {
            let place = members[index].pose.position
            return simd_distance(SIMD2<Float>(place.x, place.z), SIMD2<Float>(player.x, player.z))
        }
        let free = (0..<entered).filter { members[$0].phase == .hunting }
        let ready = free.filter { distance($0) <= members[$0].tuning.attackDistance + Ghost.waitingGap + 0.15 }
        if ready.isEmpty { return free.min { distance($0) < distance($1) } }
        return ready.min { (lastTurn[$0], distance($0)) < (lastTurn[$1], distance($1)) }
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
