private typealias Vector = SIMD3<Double>

private func dot(_ a: Vector, _ b: Vector) -> Double {
    a.x * b.x + a.y * b.y + a.z * b.z
}

private func cross(_ a: Vector, _ b: Vector) -> Vector {
    Vector(a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x)
}

private func squared(_ a: Vector) -> Double { dot(a, a) }

private func unit(_ direction: Point3) -> Vector? {
    let d = Vector(direction)
    let length = squared(d).squareRoot()
    guard length.isFinite, length > 0 else { return nil }
    return d / length
}

private struct Segment {
    let start: Vector
    let end: Vector
    var delta: Vector { end - start }

    func squaredDistance(to point: Vector) -> Double {
        let lengthSquared = squared(delta)
        guard lengthSquared > 0 else { return squared(point - start) }
        let t = min(1, max(0, dot(point - start, delta) / lengthSquared))
        return squared(point - (start + delta * t))
    }

    func touches(edge: Segment, squaredRadius: Double) -> Bool {
        // The constrained minimum is either an endpoint against the other
        // segment, or the common perpendicular of the two infinite lines.
        if squaredDistance(to: edge.start) <= squaredRadius || squaredDistance(to: edge.end) <= squaredRadius
            || edge.squaredDistance(to: start) <= squaredRadius || edge.squaredDistance(to: end) <= squaredRadius {
            return true
        }
        let perpendicular = cross(delta, edge.delta)
        let denominator = squared(perpendicular)
        guard denominator > 0 else { return false }
        let offset = edge.start - start
        let t = dot(cross(offset, edge.delta), perpendicular) / denominator
        let u = dot(cross(offset, delta), perpendicular) / denominator
        guard (0...1).contains(t), (0...1).contains(u) else { return false }
        return squared((start + delta * t) - (edge.start + edge.delta * u)) <= squaredRadius
    }

    /// Clip t in [0,1] to the triangular prism, then to the two planes at
    /// ±radius. For radius zero this also finds the first coplanar ray contact.
    func faceContact(_ a: Vector, _ b: Vector, _ c: Vector, radius: Double) -> Double? {
        let normal = cross(b - a, c - a)
        let length = squared(normal).squareRoot()
        guard length > 0 else { return nil }
        let n = normal / length
        var lower = 0.0
        var upper = 1.0
        func clip(_ offset: Double, _ slope: Double) -> Bool {
            // Keep offset + t*slope >= 0.
            if slope > 0 { lower = max(lower, -offset / slope) }
            else if slope < 0 { upper = min(upper, -offset / slope) }
            else if offset < 0 { return false }
            return lower <= upper
        }
        func inside(_ p: Vector, _ q: Vector) -> Bool {
            let inward = cross(n, q - p)
            let epsilon = 1e-9 * squared(inward).squareRoot()
            return clip(dot(start - p, inward) + epsilon, dot(delta, inward))
        }
        guard inside(a, b), inside(b, c), inside(c, a) else { return nil }
        let distance = dot(start - a, n)
        let slope = dot(delta, n)
        guard clip(radius + distance, slope), clip(radius - distance, -slope) else { return nil }
        return lower
    }

    func touches(_ triangle: CollisionTriangle, radius: Double) -> Bool {
        let a = Vector(triangle.a)
        let b = Vector(triangle.b)
        let c = Vector(triangle.c)
        if faceContact(a, b, c, radius: radius) != nil { return true }
        // The remainder of the triangle's radius expansion consists of the
        // three edge capsules, which also cover vertices and degenerate faces.
        let r2 = radius * radius
        return touches(edge: Segment(start: a, end: b), squaredRadius: r2)
            || touches(edge: Segment(start: b, end: c), squaredRadius: r2)
            || touches(edge: Segment(start: c, end: a), squaredRadius: r2)
    }
}

public enum ShotResult: String, Sendable, Equatable {
    case hit, blocked, miss
}

/// A straight, non-homing flight. Proposing the next point never moves the
/// projectile, so a delayed or discarded geometry result cannot advance it.
public struct ProjectileFlight: Sendable {
    public private(set) var position: SIMD3<Float>
    public let speed: Float
    public let radius: Float
    private let origin: Vector
    private let axis: Vector
    private let range: Double
    private var traveled = 0.0

    public init?(origin: SIMD3<Float>, direction: SIMD3<Float>, speed: Float, maxDistance: Float, radius: Float) {
        guard origin.isFinitePoint, let axis = unit(direction), speed.isFinite, speed > 0,
              maxDistance.isFinite, maxDistance > 0, radius.isFinite, radius > 0 else { return nil }
        let end = Point3(Vector(origin) + axis * Double(maxDistance))
        guard end.isFinitePoint, end != origin else { return nil }
        self.origin = Vector(origin)
        self.axis = axis
        self.range = Double(maxDistance)
        self.position = origin
        self.speed = speed
        self.radius = radius
    }

    public var direction: SIMD3<Float> { Point3(axis) }
    public var remainingDistance: Float { Float(range - traveled) }
    public var isFinished: Bool { traveled >= range }

    public func nextPosition(deltaTime: Float) -> SIMD3<Float>? {
        guard !isFinished, deltaTime.isFinite, deltaTime > 0 else { return nil }
        let distance = min(range, traveled + Double(speed) * Double(deltaTime))
        return Point3(origin + axis * distance)
    }

    /// Commit only a verified point ahead on the launch ray, within range.
    @discardableResult
    public mutating func advance(to point: SIMD3<Float>) -> Bool {
        guard !isFinished, point.isFinitePoint, point != position else { return false }
        let offset = Vector(point) - origin
        let distance = dot(offset, axis)
        // Allow sub-millimeter rounding from the world-space Float endpoint.
        guard distance > traveled, distance <= range + 0.00001,
              squared(offset - axis * distance) <= 1e-10 else { return false }
        let end = Point3(origin + axis * range)
        if point == end || distance >= range {
            position = end
            traveled = range
        } else {
            position = point
            traveled = distance
        }
        return true
    }
}

public enum ProjectileCollision {
    /// Endpoints describe the same time interval. For a clipped flight,
    /// shorten the player's motion to the same fraction of the interval.
    public static func intersectsPlayer(
        from: SIMD3<Float>, to: SIMD3<Float>, projectileRadius: Float,
        playerFrom: SIMD3<Float>, playerTo: SIMD3<Float>, playerRadius: Float
    ) -> Bool {
        guard from.isFinitePoint, to.isFinitePoint, playerFrom.isFinitePoint, playerTo.isFinitePoint,
              projectileRadius.isFinite, projectileRadius > 0, playerRadius.isFinite, playerRadius > 0
        else { return false }
        let relative = Segment(start: Vector(from) - Vector(playerFrom), end: Vector(to) - Vector(playerTo))
        let radius = Double(projectileRadius) + Double(playerRadius)
        return relative.squaredDistance(to: .zero) <= radius * radius
    }
}

public enum ArenaCollision {
    /// All distances and radii are meters. Directions need not be normalized.
    /// Being inside the solid sphere counts as immediate contact.
    public static func raySphere(
        origin: SIMD3<Float>, direction: SIMD3<Float>, center: SIMD3<Float>,
        radius: Float, maxDistance: Float
    ) -> Float? {
        guard origin.isFinitePoint, center.isFinitePoint, radius.isFinite, radius > 0,
              maxDistance.isFinite, maxDistance >= 0, let axis = unit(direction) else { return nil }
        let offset = Vector(center) - Vector(origin)
        let r2 = Double(radius) * Double(radius)
        if squared(offset) <= r2 { return 0 }
        let projection = dot(offset, axis)
        let discriminant = r2 - squared(cross(offset, axis))
        guard projection > 0, discriminant >= 0 else { return nil }
        let distance = max(0, projection - discriminant.squareRoot())
        return distance <= Double(maxDistance) ? Float(distance) : nil
    }

    public static func rayTriangle(
        origin: SIMD3<Float>, direction: SIMD3<Float>, triangle: CollisionTriangle, maxDistance: Float
    ) -> Float? {
        guard origin.isFinitePoint, triangle.isValid, maxDistance.isFinite, maxDistance >= 0,
              let axis = unit(direction) else { return nil }
        let start = Vector(origin)
        let ray = Segment(start: start, end: start + axis * Double(maxDistance))
        guard let t = ray.faceContact(Vector(triangle.a), Vector(triangle.b), Vector(triangle.c), radius: 0)
        else { return nil }
        return Float(t * Double(maxDistance))
    }

    public static func shot(
        origin: SIMD3<Float>, direction: SIMD3<Float>, targetCenter: SIMD3<Float>, targetRadius: Float,
        meshes: [CollisionMesh], grid: ScanOccupancyGrid, maxDistance: Float
    ) -> ShotResult {
        guard origin.isFinitePoint, targetCenter.isFinitePoint, targetRadius.isFinite, targetRadius > 0,
              maxDistance.isFinite, maxDistance > 0, let axis = unit(direction) else { return .blocked }
        guard let entry = raySphere(origin: origin, direction: direction, center: targetCenter,
                                    radius: targetRadius, maxDistance: maxDistance) else { return .miss }
        guard entry > 0 else { return .blocked }
        // A blocker up to 25 mm behind the target's front surface wins a
        // depth tie. The 5 mm lateral tolerance also rejects grazing seams.
        let end = Point3(Vector(origin) + axis * (Double(entry) + 0.025))
        guard clear(from: origin, to: end, radius: 0.005, meshes: meshes) else { return .blocked }
        return .hit
    }

    /// Zero-length segments validate spawn positions with identical clearance.
    public static func canMove(
        from: SIMD3<Float>, to: SIMD3<Float>, radius: Float, margin: Float,
        meshes: [CollisionMesh], grid: ScanOccupancyGrid
    ) -> Bool {
        guard radius.isFinite, radius > 0, margin.isFinite, margin >= 0 else { return false }
        let padding = radius + margin
        return clear(from: from, to: to, radius: padding, meshes: meshes)
    }

    /// Return the longest tested free prefix in meters. Unlike a beam, the
    /// entire projectile must clear triangle edges and solids.
    public static func projectileTravelDistance(
        from: SIMD3<Float>, to: SIMD3<Float>, radius: Float,
        meshes: [CollisionMesh], grid: ScanOccupancyGrid
    ) -> Float {
        guard from.isFinitePoint, to.isFinitePoint, radius.isFinite, radius > 0 else { return 0 }
        let delta = Vector(to) - Vector(from)
        let length = squared(delta).squareRoot()
        guard length > 0, Float(length).isFinite else { return 0 }
        func clearTo(_ point: Point3) -> Bool {
            canMove(from: from, to: point, radius: radius, margin: 0, meshes: meshes, grid: grid)
        }
        if clearTo(to) { return Float(length) }
        guard clearTo(from) else { return 0 }
        var low = 0.0
        var high = 1.0
        for _ in 0..<12 {
            let t = (low + high) / 2
            if clearTo(Point3(Vector(from) + delta * t)) { low = t }
            else { high = t }
        }
        return Float(length * low)
    }

    /// Radius in meters of an observed free sphere for diagnostics. Binary
    /// search returns a tested lower bound constrained by mesh and scan evidence.
    public static func verifiedClearance(at point: SIMD3<Float>, meshes: [CollisionMesh],
                                         grid: ScanOccupancyGrid, maxRadius: Float = 1) -> Float {
        guard point.isFinitePoint, maxRadius.isFinite, maxRadius > 0,
              grid.state(at: point) == .free, meshes.allSatisfy(\.isValid) else { return 0 }
        var low: Float = 0
        var high = min(maxRadius, grid.arenaRadiusBound(at: point))
        func verified(_ radius: Float) -> Bool {
            grid.isFreeSweep(from: point, to: point, radius: radius)
                && canMove(from: point, to: point, radius: radius, margin: 0, meshes: meshes, grid: grid)
        }
        if verified(high) { return high }
        for _ in 0..<12 {
            let midpoint = low + (high - low) * 0.5
            guard midpoint > low && midpoint < high else { break }
            if verified(midpoint) { low = midpoint }
            else { high = midpoint }
        }
        return low
    }

    /// Distance usable for rendering a beam. It stops at the nearest collider,
    /// even for an untargeted shot.
    public static func visibleRayLength(origin: SIMD3<Float>, direction: SIMD3<Float>, maxDistance: Float,
                                        meshes: [CollisionMesh], grid: ScanOccupancyGrid) -> Float {
        guard origin.isFinitePoint, maxDistance.isFinite, maxDistance > 0,
              let axis = unit(direction), meshes.allSatisfy(\.isValid) else { return 0 }
        var distance = maxDistance
        let start = Vector(origin)
        for mesh in meshes {
            if mesh.contains(origin) { return 0 }
            _ = mesh.anyTriangle(from: start, to: start + axis * Double(distance), padding: 1e-9) { triangle in
                let ray = Segment(start: start, end: start + axis * Double(distance))
                if let contact = ray.faceContact(Vector(triangle.a), Vector(triangle.b), Vector(triangle.c), radius: 0) {
                    distance = min(distance, Float(contact * Double(distance)))
                }
                return distance == 0
            }
        }
        return distance
    }

    private static func clear(from: Point3, to: Point3, radius: Float, meshes: [CollisionMesh]) -> Bool {
        guard from.isFinitePoint, to.isFinitePoint, radius.isFinite, radius >= 0 else { return false }
        let path = Segment(start: Vector(from), end: Vector(to))
        let padding = Double(radius) + 0.00001
        for mesh in meshes {
            guard mesh.isValid else { return false }
            if mesh.contains(from) || mesh.contains(to) { return false }
            if mesh.anyTriangle(from: path.start, to: path.end, padding: padding, where: {
                path.touches($0, radius: padding)
            }) { return false }
        }
        return true
    }
}
