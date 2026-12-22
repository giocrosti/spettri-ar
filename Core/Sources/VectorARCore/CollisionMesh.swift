import Foundation

typealias Point3 = SIMD3<Float>

extension SIMD3 where Scalar == Float {
    var isFinitePoint: Bool { x.isFinite && y.isFinite && z.isFinite }
}

/// Broad phase only. Contact with the boundaries counts as overlap.
struct CollisionBounds: Sendable {
    private var low = Point3(repeating: .infinity)
    private var high = Point3(repeating: -.infinity)

    mutating func include(_ point: Point3) {
        low = Point3(min(low.x, point.x), min(low.y, point.y), min(low.z, point.z))
        high = Point3(max(high.x, point.x), max(high.y, point.y), max(high.z, point.z))
    }

    mutating func include(_ other: Self) {
        include(other.low)
        include(other.high)
    }

    var longestAxis: Int {
        let extent = SIMD3<Double>(high) - SIMD3<Double>(low)
        if extent.x >= extent.y && extent.x >= extent.z { return 0 }
        return extent.y >= extent.z ? 1 : 2
    }

    func center(along axis: Int) -> Double {
        (Double(low[axis]) + Double(high[axis])) * 0.5
    }

    /// Clip a finite segment to the radius-expanded box. This is a conservative
    /// broad phase for a swept sphere, including stationary overlaps.
    func intersects(from: SIMD3<Double>, to: SIMD3<Double>, padding: Double) -> Bool {
        var lower = 0.0
        var upper = 1.0
        for axis in 0..<3 {
            let minimum = Double(low[axis]) - padding
            let maximum = Double(high[axis]) + padding
            let delta = to[axis] - from[axis]
            if delta == 0 {
                guard from[axis] >= minimum && from[axis] <= maximum else { return false }
                continue
            }
            let first = (minimum - from[axis]) / delta
            let last = (maximum - from[axis]) / delta
            lower = max(lower, min(first, last))
            upper = min(upper, max(first, last))
            guard lower <= upper else { return false }
        }
        return true
    }
}

public struct CollisionTriangle: Sendable {
    let a: Point3
    let b: Point3
    let c: Point3
    let bounds: CollisionBounds

    public init(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ c: SIMD3<Float>) {
        self.a = a
        self.b = b
        self.c = c
        var box = CollisionBounds()
        box.include(a)
        box.include(b)
        box.include(c)
        bounds = box
    }

    var isValid: Bool { a.isFinitePoint && b.isFinitePoint && c.isFinitePoint }
}

/// Keep one immutable BVH per AR anchor. Replacing an anchor rebuilds only its tree.
public struct CollisionMesh: Sendable {
    private let hierarchy: Node?
    private(set) var isValid: Bool
    private var solid: Box?

    public init(triangles: [CollisionTriangle]) {
        let valid = triangles.allSatisfy(\.isValid)
        isValid = valid
        hierarchy = valid && !triangles.isEmpty ? Node.build(triangles) : nil
    }

    private indirect enum Node: Sendable {
        case leaf(CollisionBounds, [CollisionTriangle])
        case branch(CollisionBounds, Node, Node)

        static func build(_ triangles: [CollisionTriangle]) -> Self {
            var bounds = CollisionBounds()
            for triangle in triangles { bounds.include(triangle.bounds) }
            guard triangles.count > 8 else { return .leaf(bounds, triangles) }

            let axis = bounds.longestAxis
            let sorted = triangles.sorted { $0.bounds.center(along: axis) < $1.bounds.center(along: axis) }
            let middle = sorted.count / 2
            return .branch(bounds, build(Array(sorted[..<middle])), build(Array(sorted[middle...])))
        }

        func anyTriangle(from: SIMD3<Double>, to: SIMD3<Double>, padding: Double,
                         where test: (CollisionTriangle) -> Bool) -> Bool {
            switch self {
            case let .leaf(bounds, triangles):
                guard bounds.intersects(from: from, to: to, padding: padding) else { return false }
                return triangles.contains {
                    $0.bounds.intersects(from: from, to: to, padding: padding) && test($0)
                }
            case let .branch(bounds, left, right):
                guard bounds.intersects(from: from, to: to, padding: padding) else { return false }
                return left.anyTriangle(from: from, to: to, padding: padding, where: test)
                    || right.anyTriangle(from: from, to: to, padding: padding, where: test)
            }
        }
    }

    func anyTriangle(from: SIMD3<Double>, to: SIMD3<Double>, padding: Double,
                     where test: (CollisionTriangle) -> Bool) -> Bool {
        hierarchy?.anyTriangle(from: from, to: to, padding: padding, where: test) ?? false
    }

    private struct Box: Sendable {
        let center: Point3
        let half: Point3
        let cosine: Float
        let sine: Float

        func vertex(_ x: Float, _ y: Float, _ z: Float) -> Point3 {
            let p = Point3(x, y, z) * half
            return center + Point3(cosine * p.x + sine * p.z, p.y, -sine * p.x + cosine * p.z)
        }

        func contains(_ point: Point3) -> Bool {
            let p = point - center
            return abs(cosine * p.x - sine * p.z) <= half.x
                && abs(p.y) <= half.y && abs(sine * p.x + cosine * p.z) <= half.z
        }
    }

    func contains(_ point: Point3) -> Bool { solid?.contains(point) ?? false }

    /// Full side lengths in meters. Yaw follows the right-handed rotation around +Y.
    public static func box(center: SIMD3<Float>, size: SIMD3<Float>, yaw: Float) -> CollisionMesh {
        guard center.isFinitePoint, size.isFinitePoint, yaw.isFinite,
              size.x > 0, size.y > 0, size.z > 0 else {
            var invalid = Self(triangles: [])
            invalid.isValid = false
            return invalid
        }
        let box = Box(center: center, half: size * 0.5, cosine: cos(yaw), sine: sin(yaw))
        let vertices = [
            box.vertex(-1, -1, -1), box.vertex(1, -1, -1), box.vertex(1, 1, -1), box.vertex(-1, 1, -1),
            box.vertex(-1, -1,  1), box.vertex(1, -1,  1), box.vertex(1, 1,  1), box.vertex(-1, 1,  1)
        ]
        var faces: [CollisionTriangle] = []
        for (a, b, c, d) in [(0,1,2,3), (4,7,6,5), (0,4,5,1), (3,2,6,7), (0,3,7,4), (1,5,6,2)] {
            faces.append(CollisionTriangle(vertices[a], vertices[b], vertices[c]))
            faces.append(CollisionTriangle(vertices[a], vertices[c], vertices[d]))
        }
        var mesh = Self(triangles: faces)
        mesh.solid = box
        return mesh
    }
}
