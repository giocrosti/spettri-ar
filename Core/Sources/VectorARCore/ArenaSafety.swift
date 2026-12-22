/// Platform-independent gate shared by firing, movement and the game's automatic pause.
public struct ArenaSafety: Sendable, Equatable {
    public let trackingNormal: Bool
    public let scanReady: Bool
    public let nearBoundary: Bool

    public init(trackingNormal: Bool, scanReady: Bool, nearBoundary: Bool) {
        self.trackingNormal = trackingNormal
        self.scanReady = scanReady
        self.nearBoundary = nearBoundary
    }

    /// Quick play needs local sensor evidence. Each spawn and trajectory still
    /// requires an independent free-volume check against the live grid.
    public static func localSpaceReady(freshGeometry: Bool, recentDepth: Bool, freeCells: Int) -> Bool {
        freshGeometry && recentDepth && freeCells > 0
    }

    public var allowsPlay: Bool { trackingNormal && scanReady && !nearBoundary }

    public func requiresPause(matchActive: Bool, alreadyPaused: Bool) -> Bool {
        matchActive && !alreadyPaused && !allowsPlay
    }
}
