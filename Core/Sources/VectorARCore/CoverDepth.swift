import simd

/// Camera-space pinhole model scaled to the native, unrotated depth map.
public struct CoverDepth: Sendable {
    public let size: SIMD2<Int>
    public let focal: SIMD2<Float>
    public let principal: SIMD2<Float>

    public init(size: SIMD2<Int>, focal: SIMD2<Float>, principal: SIMD2<Float>) {
        self.size = size
        self.focal = focal
        self.principal = principal
    }

    public func pixel(_ p: SIMD3<Float>) -> SIMD2<Int>? {
        guard p.z < 0 else { return nil }
        let uv = principal + SIMD2(p.x, -p.y) * focal / -p.z
        guard uv.x >= 0, uv.y >= 0, uv.x < Float(size.x), uv.y < Float(size.y) else { return nil }
        return SIMD2(Int(uv.x), Int(uv.y))
    }

    /// Reject isolated returns at edges and low-confidence holes. Depth is
    /// measured along -Z, so an oblique ray must travel farther than this.
    public func distance(along direction: SIMD3<Float>, read: (Int, Int) -> Float?) -> Float? {
        guard let uv = pixel(direction) else { return nil }
        var values = [Float]()
        values.reserveCapacity(5)
        for offset in [SIMD2<Int>(0,0), SIMD2(1,0), SIMD2(-1,0), SIMD2(0,1), SIMD2(0,-1)] {
            let x = uv.x + offset.x, y = uv.y + offset.y
            guard x >= 0, x < size.x, y >= 0, y < size.y,
                  let d = read(x, y), d.isFinite, d >= 0.2 else { continue }
            values.append(d)
        }
        guard values.count >= 3 else { return nil }
        values.sort()
        return values[values.count / 2] * simd_length(direction) / -direction.z
    }

    public static func nearest(mesh: Float?, depth: Float?, length: Float) -> Float? {
        let nearest = min(mesh ?? .infinity, depth ?? .infinity)
        return nearest.isFinite && nearest >= 0 && nearest <= length ? nearest : nil
    }
}
