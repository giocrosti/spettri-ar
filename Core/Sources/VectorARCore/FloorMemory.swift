import simd

/// Che cosa c'e' in un punto del pavimento. La differenza conta: un fantasma puo'
/// attraversare un divano, mai un muro, o esce dalla stanza e rientra da dove vuole.
public enum FloorKind: Sendable, Equatable { case free, furniture, wall }

/// Ricorda cosa ha risposto la stanza. Interrogare la mesh del LiDAR costa, e i
/// fantasmi di un gruppo chiedono sempre degli stessi punti.
public struct FloorMemory: Sendable {
    private struct Entry: Sendable { let kind: FloorKind; let expires: Double }
    public static let cell: Float = 0.1
    public static let lifetime = 5.0
    private static let explored = 6_000
    private var entries: [SIMD2<Int32>: Entry] = [:]
    private var stale: Set<SIMD2<Int32>> = []
    private var frontier: [SIMD2<Int32>] = []
    private var next = 0
    /// Domande arrivate davvero alla stanza, per le misure.
    public private(set) var queries = 0

    public init() {}

    private static func key(_ point: SIMD2<Float>) -> SIMD2<Int32>? {
        let scaled = point / cell
        guard abs(scaled.x) < 1e6, abs(scaled.y) < 1e6 else { return nil }
        return SIMD2<Int32>(Int32(scaled.x.rounded()), Int32(scaled.y.rounded()))
    }

    public mutating func kind(_ point: SIMD2<Float>, now: Double, query: (SIMD2<Float>) -> FloorKind) -> FloorKind {
        guard let key = Self.key(point) else { return .wall }
        if let known = entries[key] {
            // Una risposta vecchia va bene ancora un attimo: la rinnova `refresh`, poche per
            // volta. Rifarle tutte insieme durante una ricerca fermava il fotogramma.
            if known.expires <= now { stale.insert(key) }
            return known.kind
        }
        return ask(key, now: now, query: query)
    }

    /// Da dove cominciare a conoscere la stanza, prima che i fantasmi chiedano.
    public mutating func explore(from points: [SIMD2<Float>]) {
        frontier += points.compactMap(Self.key)
    }

    /// Un po' di lavoro per fotogramma: rinnova le risposte vecchie, poi esplora.
    public mutating func refresh(limit: Int, now: Double, query: (SIMD2<Float>) -> FloorKind) {
        var left = limit
        while left > 0, let key = stale.popFirst() {
            _ = ask(key, now: now, query: query)
            left -= 1
        }
        while left > 0, next < frontier.count, entries.count < Self.explored {
            let key = frontier[next]
            next += 1
            guard entries[key] == nil else { continue }
            left -= 1
            guard ask(key, now: now, query: query) != .wall else { continue }
            for step in [SIMD2<Int32>(1, 0), SIMD2<Int32>(-1, 0), SIMD2<Int32>(0, 1), SIMD2<Int32>(0, -1)]
            where entries[key &+ step] == nil { frontier.append(key &+ step) }
        }
    }

    private mutating func ask(_ key: SIMD2<Int32>, now: Double, query: (SIMD2<Float>) -> FloorKind) -> FloorKind {
        if entries.count > 20_000 { entries.removeAll(keepingCapacity: true) }
        queries += 1
        let answer = query(SIMD2<Float>(Float(key.x), Float(key.y)) * Self.cell)
        entries[key] = Entry(kind: answer, expires: now + Self.lifetime)
        return answer
    }
}
