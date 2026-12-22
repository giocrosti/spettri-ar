public struct DroneObstacle: Sendable, Equatable {
    public let center: SIMD3<Float>
    public let radius: Float

    public init(center: SIMD3<Float>, radius: Float) {
        self.center = center
        self.radius = radius
    }
}

/// Render one certified move while the arena validates the next one.
/// The caller certifies every segment from endPosition, including separation
/// from other drones. An invalidated path must be stopped immediately.
public struct DroneMotionTrack: Sendable {
    private struct Move: Sendable {
        let start: Point3
        let end: Point3
        let duration: Double
    }

    public private(set) var position: SIMD3<Float>
    private var moves: [Move] = []
    private var elapsed = 0.0

    public init(position: SIMD3<Float>) {
        self.position = position
    }

    public var endPosition: SIMD3<Float> { moves.last?.end ?? position }
    public var pendingDuration: Float { Float(moves.reduce(-elapsed) { $0 + $1.duration }) }
    public var canQueue: Bool { moves.count < 2 && endPosition.isFinitePoint }

    @discardableResult
    public mutating func enqueue(to: SIMD3<Float>, duration: Float) -> Bool {
        guard canQueue, to.isFinitePoint, to != endPosition, duration.isFinite, duration > 0 else { return false }
        let seconds = min(1, max(1.0 / 240, Double(duration)))
        let move = Move(start: endPosition, end: to, duration: seconds)
        moves.append(move)
        return true
    }

    @discardableResult
    public mutating func advance(deltaTime: Float) -> SIMD3<Float> {
        guard deltaTime.isFinite, deltaTime > 0 else { return position }
        elapsed += Double(deltaTime)
        while let move = moves.first {
            if elapsed < move.duration {
                // Linear time preserves the steering velocity across ticks.
                // Interpolate each leg separately so corners stay certified.
                let start = SIMD3<Double>(move.start)
                let delta = SIMD3<Double>(move.end) - start
                position = Point3(start + delta * (elapsed / move.duration))
                return position
            }
            position = move.end
            elapsed -= move.duration
            moves.removeFirst()
        }
        elapsed = 0
        return position
    }

    public mutating func stop(at verifiedPosition: SIMD3<Float>? = nil) {
        moves.removeAll(keepingCapacity: true)
        elapsed = 0
        if let verifiedPosition, verifiedPosition.isFinitePoint { position = verifiedPosition }
    }
}

/// Kinematic steering toward a waypoint. The caller must certify each proposal
/// against the latest arena geometry and stop the motion if that check fails.
public struct DroneMotion: Sendable {
    private typealias Vector = SIMD3<Double>
    private var velocity = Vector.zero

    public init() {}

    public mutating func stop() { velocity = .zero }

    public mutating func proposedPosition(
        from: SIMD3<Float>, towards: SIMD3<Float>, deltaTime: Float, speed: Float,
        acceleration: Float, radius: Float, otherDrones: [DroneObstacle],
        continuingTowards nextWaypoint: SIMD3<Float>? = nil
    ) -> SIMD3<Float> {
        guard from.isFinitePoint, towards.isFinitePoint, deltaTime.isFinite, deltaTime > 0,
              speed.isFinite, speed >= 0, acceleration.isFinite, acceleration > 0,
              radius.isFinite, radius > 0 else { stop(); return from }

        let origin = Vector(from)
        let offset = Vector(towards) - origin
        let distance = Self.length(offset)
        guard distance > 0 else { stop(); return from }
        let dt = Double(deltaTime)
        let a = Double(acceleration)
        let direction = offset / distance
        // Brake for the next turn. Straight continuations can retain full speed,
        // and a reversal has the same braking distance as a final destination.
        var cornerSpeed = 0.0
        if let nextWaypoint, nextWaypoint.isFinitePoint {
            let nextOffset = Vector(nextWaypoint) - Vector(towards)
            let nextDistance = Self.length(nextOffset)
            if nextDistance > 0 {
                let alignment = max(-1, min(1, Self.dot(direction, nextOffset) / nextDistance))
                cornerSpeed = Double(speed) * (1 + alignment) * 0.5
            }
        }
        let approachSpeed = (cornerSpeed * cornerSpeed + 2 * a * distance).squareRoot()
        let desired = direction * min(Double(speed), approachSpeed)
        let change = desired - velocity
        let changeLength = Self.length(change)
        let previousVelocity = velocity
        if changeLength > a * dt {
            velocity += change * ((a * dt) / changeLength)
        } else {
            velocity = desired
        }

        let step = (previousVelocity + velocity) * (0.5 * dt)
        let arrived = Self.dot(step, direction) >= distance
        let candidate = arrived ? towards : SIMD3<Float>(origin + step)
        guard candidate.isFinitePoint else { stop(); return from }
        let displacement = Vector(candidate) - origin

        // Reserve half the available separation along the line of centers for
        // each body. This keeps simultaneous converging moves safe as well as
        // moves against stationary bodies, including large single steps.
        for obstacle in otherDrones {
            guard obstacle.center.isFinitePoint, obstacle.radius.isFinite, obstacle.radius > 0 else {
                stop(); return from
            }
            let separation = Vector(obstacle.center) - origin
            let initialDistance = Self.length(separation)
            let required = Double(radius) + Double(obstacle.radius) + 0.00001
            guard initialDistance > required,
                  Self.dot(displacement, separation) / initialDistance < (initialDistance - required) * 0.5 else {
                stop(); return from
            }
        }
        if arrived { velocity = direction * min(cornerSpeed, Self.length(velocity)) }
        return candidate
    }

    private static func dot(_ a: Vector, _ b: Vector) -> Double {
        a.x * b.x + a.y * b.y + a.z * b.z
    }

    private static func length(_ vector: Vector) -> Double {
        dot(vector, vector).squareRoot()
    }
}
