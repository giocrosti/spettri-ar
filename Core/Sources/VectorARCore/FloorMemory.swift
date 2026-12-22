import simd

/// Ricorda per qualche secondo dove il pavimento e' occupato. Ogni risposta costa
/// due prove di collisione con la mesh della stanza, e piu' fantasmi rifanno le
/// stesse domande decine di volte al secondo.
public struct FloorMemory: Sendable {
    private struct Entry: Sendable { let blocked: Bool; let expires: Double }
    public static let cell: Float = 0.1
    public static let lifetime = 3.0
    private var entries: [SIMD2<Int32>: Entry] = [:]
    /// Domande arrivate davvero alla stanza, per le misure.
    public private(set) var queries = 0

    public init() {}

    public mutating func blocked(_ point: SIMD2<Float>, now: Double, query: (SIMD2<Float>) -> Bool) -> Bool {
        let scaled = point / Self.cell
        guard abs(scaled.x) < 1e6, abs(scaled.y) < 1e6 else { return true }
        let key = SIMD2<Int32>(Int32(scaled.x.rounded()), Int32(scaled.y.rounded()))
        // La mesh del LiDAR cambia: una sedia spostata non deve restare per sempre.
        if let known = entries[key], known.expires > now { return known.blocked }
        if entries.count > 4_000 { entries.removeAll(keepingCapacity: true) }
        queries += 1
        let answer = query(SIMD2<Float>(Float(key.x), Float(key.y)) * Self.cell)
        entries[key] = Entry(blocked: answer, expires: now + Self.lifetime)
        return answer
    }
}
