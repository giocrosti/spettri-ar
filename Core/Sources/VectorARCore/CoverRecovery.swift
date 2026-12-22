public struct CoverRecovery: Sendable {
    private var hiddenSeconds = 0.0
    public init() {}

    /// Only actual cover counts. Being outside the viewport is not cover.
    public mutating func update(seconds: Double, occluded: Bool, attacking: Bool, camouflaged: Bool) -> Bool {
        guard occluded && !attacking else { hiddenSeconds = 0; return false }
        // Pause (rather than reset) or periodic camouflage prevents recovery forever.
        guard !camouflaged, seconds.isFinite, seconds > 0 else { return false }
        hiddenSeconds += seconds
        return hiddenSeconds >= 8
    }
}
