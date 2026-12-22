import simd

/// Both endpoints must stay inside the swept capsule. Convexity then covers the full step.
public struct MotionCorridor: Sendable {
    private var start = SIMD3<Float>.zero
    private var axis = SIMD3<Float>.zero
    private var expiry = 0
    private var revision: UInt64 = 0
    private var nearSurface = false

    public init() {}

    public mutating func blocked(from: SIMD3<Float>, to: SIMD3<Float>, radius: Float,
                                 step: Int, geometry: UInt64,
                                 cast: (SIMD3<Float>, SIMD3<Float>, Float) -> Bool) -> Bool {
        let delta = to - from
        guard simd_length_squared(delta) > 0 else { return false }
        let padding: Float = 0.04
        func contains(_ point: SIMD3<Float>) -> Bool {
            let v = point - start
            let t = min(0.3, max(0, simd_dot(v, axis)))
            return simd_length_squared(v - axis * t) <= padding * padding
        }
        if geometry != revision || step >= expiry || (!nearSurface && (!contains(from) || !contains(to))) {
            revision = geometry
            expiry = step + 6
            start = from
            axis = simd_normalize(delta)
            nearSurface = cast(start, start + axis * 0.3, radius + padding)
        }
        return (nearSurface || !contains(to)) && cast(from, to, radius)
    }
}
