import simd

/// A visible centre alone does not establish clearance for a drone.
public enum DroneEntry {
    public static func observed(camera: SIMD3<Float>, center: SIMD3<Float>, radius: Float,
                                grid: ScanOccupancyGrid) -> Bool {
        radius > 0 && grid.state(at: center) == .free &&
        grid.isFreeSweep(from: center, to: center, radius: radius) &&
        grid.hasNoKnownBarrier(from: camera, to: center)
    }

    public static func insideFrame(_ pixel: SIMD2<Float>, inset: Float) -> Bool {
        pixel.x >= inset && pixel.y >= inset && pixel.x <= 1 - inset && pixel.y <= 1 - inset
    }

    /// The entry envelope includes the camera-facing corners and a depth margin.
    /// Reject on the first missing observation, including at the frame edges.
    public static func fits(center: SIMD3<Float>, radius: Float, right: SIMD3<Float>, up: SIMD3<Float>,
                            accepts: (SIMD3<Float>) -> Bool) -> Bool {
        guard accepts(center) else { return false }
        for x in -1...1 {
            for y in -1...1 where x != 0 || y != 0 {
                let sample = center + right * (Float(x) * radius) + up * (Float(y) * radius)
                guard accepts(sample) else { return false }
            }
        }
        return true
    }

    public static func depthConfirms(distance: Float, margin: Float, measured: Float?) -> Bool {
        guard let measured, measured.isFinite, distance > 0, margin >= 0 else { return false }
        return measured > distance + margin
    }
}
