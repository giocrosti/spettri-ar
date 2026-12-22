/// A translating upright player capsule. `halfHeight` is the half-length of
/// its vertical line segment, excluding the spherical end caps.
public enum PlayerCapsule {
    public struct ClosestApproach: Sendable, Equatable {
        public let fraction: Float
        /// Distance between the two solid surfaces, or zero when touching.
        public let clearance: Float
    }

    private typealias Vector = SIMD3<Double>

    /// Earliest contact over the shared time interval, including fast relative
    /// motion and grazing hits. The projectile is represented by its radius.
    public static func contactFraction(from: SIMD3<Float>, to: SIMD3<Float>, projectileRadius: Float,
                                       playerFrom: SIMD3<Float>, playerTo: SIMD3<Float>,
                                       radius: Float = 0.22, halfHeight: Float = 0.18) -> Float? {
        guard let motion = motion(from: from, to: to, projectileRadius: projectileRadius,
                                  playerFrom: playerFrom, playerTo: playerTo, radius: radius, halfHeight: halfHeight) else { return nil }
        let a = motion.start, d = motion.delta, r = motion.radius, h = motion.halfHeight
        let initialOffset = a - Vector(0, min(h, max(-h, a.y)), 0)
        if dot(initialOffset, initialOffset) <= r * r { return 0 }
        var first: Double?

        // The middle of the capsule is a closed upright cylinder.
        let radialA = Vector(a.x, 0, a.z), radialD = Vector(d.x, 0, d.z)
        if let t = entry(start: radialA, delta: radialD, radius: r),
           (0...1).contains(t), abs(a.y + d.y * t) <= h {
            first = t
        }
        // Full spheres at both ends, together with the cylinder, are exactly a capsule.
        for y in [-h, h] {
            if let t = entry(start: a - Vector(0, y, 0), delta: d, radius: r), (0...1).contains(t) {
                first = min(first ?? t, t)
            }
        }
        return first.map(Float.init)
    }

    /// Closest approach to the swept capsule over the same shared time interval.
    public static func closestApproach(from: SIMD3<Float>, to: SIMD3<Float>, projectileRadius: Float,
                                       playerFrom: SIMD3<Float>, playerTo: SIMD3<Float>,
                                       radius: Float = 0.22, halfHeight: Float = 0.18) -> ClosestApproach? {
        guard let motion = motion(from: from, to: to, projectileRadius: projectileRadius,
                                  playerFrom: playerFrom, playerTo: playerTo, radius: radius, halfHeight: halfHeight) else { return nil }
        let a = motion.start, d = motion.delta, h = motion.halfHeight
        // The distance from a point to the capsule's axis is quadratic in
        // each of the three vertical regions separated by the two end caps.
        var cuts = [0.0, 1.0]
        if d.y != 0 {
            for y in [-h, h] {
                let t = (y - a.y) / d.y
                if t > 0 && t < 1 { cuts.append(t) }
            }
        }
        cuts.sort()
        var bestTime = 0.0
        var bestDistance = Double.infinity
        for (lower, upper) in zip(cuts, cuts.dropFirst()) {
            let y = a.y + d.y * (lower + upper) * 0.5
            let start: Vector, delta: Vector
            if abs(y) <= h {
                start = Vector(a.x, 0, a.z)
                delta = Vector(d.x, 0, d.z)
            } else {
                start = a - Vector(0, y > h ? h : -h, 0)
                delta = d
            }
            let lengthSquared = dot(delta, delta)
            let t = lengthSquared > 0 ? min(upper, max(lower, -dot(start, delta) / lengthSquared)) : lower
            let closest = start + delta * t
            let distance = dot(closest, closest)
            if distance < bestDistance { bestDistance = distance; bestTime = t }
        }
        return ClosestApproach(fraction: Float(bestTime), clearance: Float(max(0, bestDistance.squareRoot() - motion.radius)))
    }

    private struct Motion {
        let start: Vector
        let delta: Vector
        let radius: Double
        let halfHeight: Double
    }

    private static func motion(from: SIMD3<Float>, to: SIMD3<Float>, projectileRadius: Float,
                               playerFrom: SIMD3<Float>, playerTo: SIMD3<Float>, radius: Float, halfHeight: Float) -> Motion? {
        guard [from, to, playerFrom, playerTo].allSatisfy({ $0.x.isFinite && $0.y.isFinite && $0.z.isFinite }),
              projectileRadius.isFinite, projectileRadius >= 0, radius.isFinite, radius > 0,
              halfHeight.isFinite, halfHeight >= 0 else { return nil }
        let start = Vector(from) - Vector(playerFrom)
        let end = Vector(to) - Vector(playerTo)
        return Motion(start: start, delta: end - start, radius: Double(radius) + Double(projectileRadius), halfHeight: Double(halfHeight))
    }

    private static func entry(start: Vector, delta: Vector, radius: Double) -> Double? {
        let a = dot(delta, delta)
        guard a > 0 else { return nil }
        let b = dot(start, delta)
        let c = dot(start, start) - radius * radius
        let discriminant = b * b - a * c
        guard discriminant >= 0 else { return nil }
        return (-b - discriminant.squareRoot()) / a
    }

    private static func dot(_ a: Vector, _ b: Vector) -> Double { a.x * b.x + a.y * b.y + a.z * b.z }
}
