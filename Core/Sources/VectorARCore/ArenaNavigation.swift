/// A bounded A* search preferring observed free space. Returned waypoints exclude
/// the original position and end at the exact requested destination.
public enum ArenaNavigation {
    public static func path(
        from: SIMD3<Float>, to: SIMD3<Float>, radius: Float, margin: Float,
        meshes: [CollisionMesh], grid: ScanOccupancyGrid, maxExpandedNodes: Int = 1200
    ) -> [SIMD3<Float>]? {
        guard maxExpandedNodes > 0,
              let start = grid.index(at: from), let goal = grid.index(at: to),
              meshes.allSatisfy(\.isValid) else { return nil }

        func canMove(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> Bool {
            ArenaCollision.canMove(from: a, to: b, radius: radius, margin: margin, meshes: meshes, grid: grid)
        }

        // The voxel map ranks otherwise passable nodes. Geometry alone
        // determines whether a segment is obstructed.
        func stepCost(from: SIMD3<Float>, to index: VoxelIndex) -> Double {
            let weight: Double
            switch grid.state(at: index) {
            case .free: weight = 1
            case .unknown: weight = 1.25
            case .occupied: weight = 2
            }
            return distance(from, grid.center(of: index)) * weight
        }

        if canMove(from, to) { return [to] }
        guard canMove(from, from), canMove(to, to) else { return nil }

        var frontier = Frontier()
        var costs: [VoxelIndex: Double] = [:]
        var parents: [VoxelIndex: VoxelIndex] = [:]
        var closed: Set<VoxelIndex> = []

        // The exact start and goal may be displaced from their cell centers.
        // Connect them to nearby safe centers, even if their own center is blocked.
        for index in [start] + neighbors(of: start) {
            let point = grid.center(of: index)
            guard grid.index(at: point) != nil else { continue }
            guard canMove(from, point) else { continue }
            let cost = stepCost(from: from, to: index)
            costs[index] = cost
            frontier.push(Node(index: index, cost: cost, estimate: distance(point, to)))
        }

        while let current = frontier.pop() {
            guard costs[current.index] == current.cost, !closed.contains(current.index) else { continue }
            guard closed.count < maxExpandedNodes else { return nil }
            closed.insert(current.index)
            let point = grid.center(of: current.index)
            if (0..<3).allSatisfy({ abs(current.index[$0] - goal[$0]) <= 1 }), canMove(point, to) {
                var reversePoints = [point]
                var index = current.index
                while let parent = parents[index] {
                    reversePoints.append(grid.center(of: parent))
                    index = parent
                }
                // Every original segment has already passed collision checks.
                // Remove unnecessary bends only if the whole shortcut is safe.
                var result: [SIMD3<Float>] = []
                var anchor = from
                var previous = from
                for waypoint in Array(reversePoints.reversed()) + [to] {
                    if !canMove(anchor, waypoint) {
                        guard previous != anchor, canMove(previous, waypoint) else { return nil }
                        result.append(previous)
                        anchor = previous
                    }
                    previous = waypoint
                }
                result.append(to)
                return result
            }

            for index in neighbors(of: current.index) {
                guard !closed.contains(index) else { continue }
                let next = grid.center(of: index)
                guard grid.index(at: next) != nil else { continue }
                let cost = current.cost + stepCost(from: point, to: index)
                guard cost < costs[index, default: .infinity] else { continue }
                // The same swept-volume check handles face and diagonal edges.
                // Triangle contacts block an edge, including diagonal shortcuts.
                guard canMove(point, next) else { continue }
                costs[index] = cost
                parents[index] = current.index
                frontier.push(Node(index: index, cost: cost, estimate: distance(next, to)))
            }
        }
        return nil
    }

    private static let offsets: [VoxelIndex] = {
        var result: [VoxelIndex] = []
        for x in -1...1 {
            for y in -1...1 {
                for z in -1...1 where x != 0 || y != 0 || z != 0 {
                    result.append(VoxelIndex(x: x, y: y, z: z))
                }
            }
        }
        return result
    }()

    private static func neighbors(of index: VoxelIndex) -> [VoxelIndex] {
        offsets.map { VoxelIndex(x: index.x + $0.x, y: index.y + $0.y, z: index.z + $0.z) }
    }

    private static func distance(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> Double {
        let d = SIMD3<Double>(a) - SIMD3<Double>(b)
        return (d.x * d.x + d.y * d.y + d.z * d.z).squareRoot()
    }

    private struct Node {
        let index: VoxelIndex
        let cost: Double
        let estimate: Double

        func precedes(_ other: Node) -> Bool {
            let total = cost + estimate
            let otherTotal = other.cost + other.estimate
            return total == otherTotal ? estimate < other.estimate : total < otherTotal
        }
    }

    private struct Frontier {
        private var nodes: [Node] = []

        mutating func push(_ node: Node) {
            nodes.append(node)
            var child = nodes.count - 1
            while child > 0 {
                let parent = (child - 1) / 2
                guard nodes[child].precedes(nodes[parent]) else { break }
                nodes.swapAt(child, parent)
                child = parent
            }
        }

        mutating func pop() -> Node? {
            guard let first = nodes.first else { return nil }
            let last = nodes.removeLast()
            guard !nodes.isEmpty else { return first }
            nodes[0] = last
            var parent = 0
            while parent * 2 + 1 < nodes.count {
                let left = parent * 2 + 1
                let right = left + 1
                let child = right < nodes.count && nodes[right].precedes(nodes[left]) ? right : left
                guard nodes[child].precedes(nodes[parent]) else { break }
                nodes.swapAt(child, parent)
                parent = child
            }
            return first
        }
    }
}
