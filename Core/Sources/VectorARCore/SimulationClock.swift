public struct SimulationClock: Sendable {
    public static let step = 1.0 / 60
    private var remainder = 0.0
    public private(set) var lostTime = 0.0
    public init() {}

    public mutating func advance(seconds: Double, tracking: Bool) -> Int {
        guard seconds.isFinite, seconds > 0 else { return 0 }
        guard tracking else {
            lostTime += seconds
            remainder = 0
            return 0
        }
        lostTime = 0
        remainder += min(2 * Self.step, seconds)
        let steps = min(2, Int((remainder + 1e-10) / Self.step))
        remainder = max(0, remainder - Double(steps) * Self.step)
        return steps
    }
}
