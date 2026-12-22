/// Unknown cells have never been observed. A missing depth return provides no free-space evidence.
public enum OccupancyState: Sendable, Equatable {
    case unknown
    case free
    case occupied
}

public struct DiagnosticVoxel: Sendable, Equatable {
    public let center: SIMD3<Float>
    public let state: OccupancyState
}

public struct ScanCoverage: Sendable, Equatable {
    public let freeCells: Int
    public let occupiedCells: Int
    public let totalCells: Int
    public let resolution: Float

    public var observedFraction: Double {
        Double(freeCells + occupiedCells) / Double(totalCells)
    }

    public var freeVolumeCubicMeters: Double {
        let edge = Double(resolution)
        return Double(freeCells) * edge * edge * edge
    }
}

struct VoxelIndex: Hashable, Sendable {
    var x: Int
    var y: Int
    var z: Int

    subscript(axis: Int) -> Int {
        get {
            switch axis {
            case 0: x
            case 1: y
            default: z
            }
        }
        set {
            switch axis {
            case 0: x = newValue
            case 1: y = newValue
            default: z = newValue
            }
        }
    }
}

/// A bounded, sparse voxel grid in AR world coordinates (meters).
/// Free cells require a valid LiDAR depth ray; only distinct timestamped depth frames can retire stale obstacles.
public struct ScanOccupancyGrid: Sendable {
    public let resolution: Float
    private let halfCells: SIMD3<Int>
    private var cells: [VoxelIndex: OccupancyState] = [:]
    private var freeCount = 0
    private var occupiedCount = 0
    private struct Crossing: Sendable {
        let first: Double
        var last: Double
        var count: Int
    }
    private var crossings: [VoxelIndex: Crossing] = [:]

    public init(resolution: Float = 0.15, halfExtent: SIMD3<Float> = SIMD3(5, 3, 5)) {
        precondition(resolution.isFinite && resolution > 0)
        precondition((0..<3).allSatisfy {
            halfExtent[$0].isFinite && halfExtent[$0] > 0 && halfExtent[$0] / resolution <= 1_000
        })
        self.resolution = resolution
        halfCells = SIMD3(
            Int((halfExtent.x / resolution).rounded(.up)),
            Int((halfExtent.y / resolution).rounded(.up)),
            Int((halfExtent.z / resolution).rounded(.up))
        )
    }

    /// Keep observations in world coordinates. Enlarging the bounds never
    /// creates free space. Shrinking drops evidence outside the new arena.
    public func resized(halfExtent: SIMD3<Float>) -> ScanOccupancyGrid {
        var result = ScanOccupancyGrid(resolution: resolution, halfExtent: halfExtent)
        if (0..<3).allSatisfy({ result.halfCells[$0] >= halfCells[$0] }) {
            result.cells = cells
            result.freeCount = freeCount
            result.occupiedCount = occupiedCount
        } else {
            for (index, state) in cells where result.contains(index) {
                result.cells[index] = state
                if state == .free { result.freeCount += 1 }
                if state == .occupied { result.occupiedCount += 1 }
            }
        }
        result.crossings = crossings.filter { result.contains($0.key) }
        return result
    }

    public var summary: ScanCoverage {
        ScanCoverage(
            freeCells: freeCount,
            occupiedCells: occupiedCount,
            totalCells: (2 * halfCells.x) * (2 * halfCells.y) * (2 * halfCells.z),
            resolution: resolution
        )
    }

    public func state(at point: SIMD3<Float>) -> OccupancyState {
        guard let index = index(at: point) else { return .unknown }
        return state(at: index)
    }

    func state(at index: VoxelIndex) -> OccupancyState { cells[index] ?? .unknown }

    func center(of index: VoxelIndex) -> SIMD3<Float> {
        (SIMD3(Float(index.x), Float(index.y), Float(index.z)) + SIMD3(repeating: 0.5)) * resolution
    }

    func arenaRadiusBound(at point: SIMD3<Float>) -> Float {
        guard index(at: point) != nil else { return 0 }
        let scaled = SIMD3<Double>(point) / Double(resolution)
        let distance = (0..<3).map { Double(halfCells[$0]) - abs(scaled[$0]) }.min() ?? 0
        return Float(max(0, distance) * Double(resolution))
    }

    /// Samples a local cube, balancing the available occupancy states. Large
    /// regions are sampled at a bounded number of deterministic positions.
    /// The output also has a fixed diagnostic cap of 2,048 cells.
    public func sampleDebug(around: SIMD3<Float>, halfExtent: Float, maxCount: Int,
                            includeUnknown: Bool = true) -> [DiagnosticVoxel] {
        guard isFinite(around), halfExtent.isFinite, halfExtent >= 0, maxCount > 0 else { return [] }
        var low = SIMD3<Int>(repeating: 0)
        var high = SIMD3<Int>(repeating: 0)
        for axis in 0..<3 {
            let r = Double(resolution)
            let minimum = (Double(around[axis]) - Double(halfExtent)) / r - 0.5
            let maximum = (Double(around[axis]) + Double(halfExtent)) / r - 0.5
            let first = max(Double(-halfCells[axis]), minimum.rounded(.up))
            let last = min(Double(halfCells[axis] - 1), maximum.rounded(.down))
            guard first <= last else { return [] }
            low[axis] = Int(first)
            high[axis] = Int(last)
        }

        let xCount = high.x - low.x + 1
        let yCount = high.y - low.y + 1
        let zCount = high.z - low.z + 1
        let volume = xCount * yCount * zCount
        let probeLimit = 32_768
        let probes = min(volume, probeLimit)
        var occupied: [DiagnosticVoxel] = []
        var free: [DiagnosticVoxel] = []
        var unknown: [DiagnosticVoxel] = []

        func withinRequestedCube(_ point: SIMD3<Float>) -> Bool {
            isFinite(point) && (0..<3).allSatisfy {
                abs(Double(point[$0]) - Double(around[$0])) <= Double(halfExtent)
            }
        }

        for sample in 0..<probes {
            // Choose the midpoint of each equal-sized stratum in linear index
            // order. If the region is small, this visits every cell exactly once.
            let linear = (sample * volume + volume / 2) / probes
            let index = VoxelIndex(x: low.x + linear / (yCount * zCount),
                                   y: low.y + (linear / zCount) % yCount, z: low.z + linear % zCount)
            let point = center(of: index)
            guard withinRequestedCube(point) else { continue }
            let voxel = DiagnosticVoxel(center: point, state: state(at: index))
            switch voxel.state {
            case .occupied: occupied.append(voxel)
            case .free: free.append(voxel)
            case .unknown: if includeUnknown { unknown.append(voxel) }
            }
        }

        // A sparse scan can have isolated observed cells between broad sample
        // strata. Recover a deterministic representative when the sparse map
        // itself is small enough to inspect within the same work bound.
        if volume > probes && cells.count <= probeLimit && (occupied.isEmpty || free.isEmpty) {
            var nearestOccupied: VoxelIndex?
            var nearestFree: VoxelIndex?
            func nearer(_ candidate: VoxelIndex, than previous: VoxelIndex?) -> Bool {
                guard let previous else { return true }
                func distance(_ index: VoxelIndex) -> Double {
                    let delta = SIMD3<Double>(center(of: index)) - SIMD3<Double>(around)
                    return delta.x * delta.x + delta.y * delta.y + delta.z * delta.z
                }
                let a = distance(candidate)
                let b = distance(previous)
                if a != b { return a < b }
                if candidate.x != previous.x { return candidate.x < previous.x }
                if candidate.y != previous.y { return candidate.y < previous.y }
                return candidate.z < previous.z
            }
            for (index, occupancy) in cells {
                guard (0..<3).allSatisfy({ index[$0] >= low[$0] && index[$0] <= high[$0] }),
                      withinRequestedCube(center(of: index)) else { continue }
                if occupied.isEmpty && occupancy == .occupied && nearer(index, than: nearestOccupied) {
                    nearestOccupied = index
                } else if free.isEmpty && occupancy == .free && nearer(index, than: nearestFree) {
                    nearestFree = index
                }
            }
            if let nearestOccupied { occupied.append(DiagnosticVoxel(center: center(of: nearestOccupied), state: .occupied)) }
            if let nearestFree { free.append(DiagnosticVoxel(center: center(of: nearestFree), state: .free)) }
        }

        let groups = [occupied, free, unknown].filter { !$0.isEmpty }
        let limit = min(2_048, maxCount, groups.reduce(0) { $0 + $1.count })
        var quotas = groups.map { _ in 0 }
        var remaining = limit
        while remaining > 0 {
            for group in groups.indices where remaining > 0 && quotas[group] < groups[group].count {
                quotas[group] += 1
                remaining -= 1
            }
        }
        var result: [DiagnosticVoxel] = []
        result.reserveCapacity(limit)
        for group in groups.indices where quotas[group] > 0 {
            let values = groups[group]
            let quota = quotas[group]
            for sample in 0..<quota {
                result.append(values[(sample * values.count + values.count / 2) / quota])
            }
        }
        return result
    }

    /// Certifies the entire swept volume, including a stationary sphere. Each
    /// subsegment is bounded by an AABB expanded by the radius. The subdivision
    /// limits excess volume on diagonals; it never leaves gaps between samples.
    public func isFreeSweep(from: SIMD3<Float>, to: SIMD3<Float>, radius: Float) -> Bool {
        checkSweep(from: from, to: to, radius: radius, requireObserved: true)
    }

    /// Additional veto for sight rays that already have current depth evidence.
    /// This alone never certifies a new spawn.
    public func hasNoKnownBarrier(from: SIMD3<Float>, to: SIMD3<Float>) -> Bool {
        checkSweep(from: from, to: to, radius: 0, requireObserved: false)
    }

    private func checkSweep(from: SIMD3<Float>, to: SIMD3<Float>, radius: Float, requireObserved: Bool) -> Bool {
        guard isFinite(from), isFinite(to), radius.isFinite, radius >= 0 else { return false }
        let start = SIMD3<Double>(from) / Double(resolution)
        let end = SIMD3<Double>(to) / Double(resolution)
        let r = Double(radius) / Double(resolution)
        for axis in 0..<3 {
            let limit = Double(halfCells[axis])
            guard min(start[axis], end[axis]) - r >= -limit,
                  max(start[axis], end[axis]) + r < limit else { return false }
        }
        let delta = end - start
        let length = max(abs(delta.x), max(abs(delta.y), abs(delta.z)))
        let steps = max(1, Int(length.rounded(.up)))
        var a = start
        for i in 1...steps {
            let b = i == steps ? end : start + delta * (Double(i) / Double(steps))
            var low = SIMD3<Int>(repeating: 0)
            var high = SIMD3<Int>(repeating: 0)
            for axis in 0..<3 {
                let lower = min(a[axis], b[axis]) - r
                let upper = max(a[axis], b[axis]) + r
                // A finite-radius collider touching a voxel face counts as contact.
                low[axis] = Int((r > 0 ? lower.nextDown : lower).rounded(.down))
                high[axis] = Int(upper.rounded(.down))
            }
            for x in low.x...high.x {
                for y in low.y...high.y {
                    for z in low.z...high.z {
                        let cell = VoxelIndex(x: x, y: y, z: z)
                        let state = cells[cell] ?? .unknown
                        if state == .free || (!requireObserved && state == .unknown) { continue }
                        // The expanded segment box overestimates the sphere near
                        // its corners. Skip cells proven farther than the radius.
                        var distanceSquared = 0.0
                        for axis in 0..<3 {
                            let minimum = Double(cell[axis])
                            let gap = max(0, max(minimum - max(a[axis], b[axis]),
                                                 min(a[axis], b[axis]) - (minimum + 1)))
                            distanceSquared += gap * gap
                        }
                        if distanceSquared <= r * r + 1e-12 { return false }
                    }
                }
            }
            a = b
        }
        return true
    }

    public mutating func markOccupied(at point: SIMD3<Float>) {
        guard let index = index(at: point) else { return }
        markOccupied(index)
    }

    /// Marks cells along the measured segment; the surface cell is occupied.
    /// Stops marking free space when the ray reaches previously observed occupied material.
    public mutating func observe(camera: SIMD3<Float>, surface: SIMD3<Float>,
                                 timestamp: Double? = nil, meshes: [CollisionMesh] = []) {
        guard isFinite(camera), isFinite(surface), camera != surface else { return }
        let surfaceIndex = index(at: surface)
        let direction = surface - camera
        guard isFinite(direction), let interval = clippedInterval(origin: camera, direction: direction) else {
            return
        }

        // Move clipped endpoints slightly toward the interior to handle the exclusive upper boundary.
        let span = interval.upperBound - interval.lowerBound
        guard span > 0 else {
            if let surfaceIndex { markOccupied(surfaceIndex) }
            return
        }
        let inset = min(span * 0.25, 0.00001)
        let start = camera + direction * (interval.lowerBound + inset)
        let end = camera + direction * (interval.upperBound - inset)
        guard var current = index(at: start), let final = index(at: end) else {
            if let surfaceIndex { markOccupied(surfaceIndex) }
            return
        }

        var step = SIMD3<Int>(repeating: 0)
        var next = SIMD3<Float>(repeating: .infinity)
        var delta = SIMD3<Float>(repeating: .infinity)
        for axis in 0..<3 where direction[axis] != 0 {
            step[axis] = direction[axis] > 0 ? 1 : -1
            let boundaryIndex = current[axis] + (step[axis] > 0 ? 1 : 0)
            let boundary = Float(boundaryIndex) * resolution
            next[axis] = (boundary - camera[axis]) / direction[axis]
            delta[axis] = resolution / abs(direction[axis])
        }

        let maximumSteps = 2 * (halfCells.x + halfCells.y + halfCells.z) + 3
        for _ in 0..<maximumSteps {
            guard contains(current) else { break }
            if current == surfaceIndex { break }
            if cells[current] == .occupied {
                let exit = min(next.x, min(next.y, next.z))
                let beyond = direction * max(0, 1 - exit)
                guard let timestamp, timestamp.isFinite,
                      beyond.x * beyond.x + beyond.y * beyond.y + beyond.z * beyond.z >= 0.04,
                      confirmCrossing(current, timestamp: timestamp, meshes: meshes) else { break }
            }
            if cells[current] == nil {
                cells[current] = .free
                freeCount += 1
            }
            if current == final { break }

            let boundary = min(next.x, min(next.y, next.z))
            // Advance all tied axes at an edge/corner rather than freeing cells only touched at one point.
            for axis in 0..<3 where abs(next[axis] - boundary) <= 0.000001 {
                current[axis] += step[axis]
                next[axis] += delta[axis]
            }
        }

        if let surfaceIndex { markOccupied(surfaceIndex) }
    }

    public mutating func reset() {
        crossings.removeAll(keepingCapacity: true)
        cells.removeAll(keepingCapacity: true)
        freeCount = 0
        occupiedCount = 0
    }

    private mutating func confirmCrossing(_ index: VoxelIndex, timestamp: Double,
                                          meshes: [CollisionMesh]) -> Bool {
        var proof = crossings[index] ?? Crossing(first: timestamp, last: -.infinity, count: 0)
        guard timestamp > proof.last else { return false }
        proof.last = timestamp
        proof.count += 1
        crossings[index] = proof
        guard proof.count >= 3, timestamp - proof.first >= 0.5 else { return false }
        crossings[index] = nil
        let p = center(of: index)
        // The circumscribed sphere protects triangle interiors, not just mesh vertices.
        guard ArenaCollision.canMove(from: p, to: p, radius: resolution * Float(3).squareRoot() / 2,
                                     margin: 0, meshes: meshes, grid: self) else { return false }
        cells[index] = .free
        occupiedCount -= 1
        freeCount += 1
        return true
    }

    private mutating func markOccupied(_ index: VoxelIndex) {
        crossings[index] = nil
        if cells[index] == .occupied { return }
        if cells[index] == .free { freeCount -= 1 }
        cells[index] = .occupied
        occupiedCount += 1
    }

    private func isFinite(_ point: SIMD3<Float>) -> Bool {
        point.x.isFinite && point.y.isFinite && point.z.isFinite
    }

    private func contains(_ index: VoxelIndex) -> Bool {
        (-halfCells.x..<halfCells.x).contains(index.x)
            && (-halfCells.y..<halfCells.y).contains(index.y)
            && (-halfCells.z..<halfCells.z).contains(index.z)
    }

    func index(at point: SIMD3<Float>) -> VoxelIndex? {
        guard isFinite(point) else { return nil }
        let scaled = point / resolution
        guard (0..<3).allSatisfy({
            scaled[$0] >= -Float(halfCells[$0]) && scaled[$0] < Float(halfCells[$0])
        }) else { return nil }
        return VoxelIndex(
            x: Int(scaled.x.rounded(.down)),
            y: Int(scaled.y.rounded(.down)),
            z: Int(scaled.z.rounded(.down))
        )
    }

    private func clippedInterval(origin: SIMD3<Float>, direction: SIMD3<Float>) -> ClosedRange<Float>? {
        var lower: Float = 0
        var upper: Float = 1
        for axis in 0..<3 {
            let extent = Float(halfCells[axis]) * resolution
            if direction[axis] == 0 {
                guard origin[axis] >= -extent && origin[axis] < extent else { return nil }
                continue
            }
            let near = (-extent - origin[axis]) / direction[axis]
            let far = (extent - origin[axis]) / direction[axis]
            lower = max(lower, min(near, far))
            upper = min(upper, max(near, far))
            guard lower <= upper else { return nil }
        }
        return lower...upper
    }
}
