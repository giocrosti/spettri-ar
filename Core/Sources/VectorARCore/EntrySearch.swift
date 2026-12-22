import simd

public struct EntrySearch: Sendable {
    public enum Stage: String, Sendable { case normal, close, live }
    public static let minimum: Float = 1
    public static let budget = 3
    public static let fan: [SIMD2<Float>] = [[0,0],[-0.22,0],[0.22,0],[0,0.16],[0,-0.16],
        [-0.38,0.15],[0.38,0.15],[-0.38,-0.15],[0.38,-0.15]]
    public private(set) var stage = Stage.normal
    public private(set) var waiting: Double = 0
    public private(set) var cursor = 0
    public private(set) var kindIndex = 0
    public private(set) var best: (index: Int, distance: Float)?
    private var kinds: [DroneKind] = []
    public init() {}

    public mutating func advance(seconds: Double, kinds available: [DroneKind]) {
        guard !available.isEmpty else { self = Self(); return }
        if kinds != available { restart(); kinds = available }
        waiting += max(0, seconds)
        let next: Stage = waiting >= 2 ? .live : waiting >= 1 ? .close : .normal
        if stage != next { stage = next; restart() }
    }

    private mutating func restart() { cursor = 0; kindIndex = 0; best = nil }
    public var kind: DroneKind? { kinds.indices.contains(kindIndex) ? kinds[kindIndex] : nil }
    public mutating func next() { cursor += 1 }
    public mutating func nextKind() {
        cursor = 0; best = nil
        kindIndex = (kindIndex + 1) % max(1, kinds.count)
    }
    public mutating func consider(index: Int, distance: Float) {
        if distance > (best?.distance ?? 0) { best = (index, distance) }
    }
    public static func liveDistance(depth: Float?, mesh: Float?, radius: Float) -> Float? {
        guard let depth, depth.isFinite, depth > 0, radius > 0 else { return nil }
        let d = min(4, min(depth, mesh ?? .infinity) - radius - 0.15)
        return d >= minimum ? d : nil
    }
    public func distances(tuning: GameplayTuning) -> [Float] {
        let low = max(2, tuning.spawnMinimum), high = tuning.spawnMaximum
        if stage == .normal { return [3, (low + 3) / 2, low, (3 + high) / 2, high] }
        if stage == .live { return [] }
        return [high, 3, low, 2, 1.75, 1.5, 1.25, 1]
    }
}
