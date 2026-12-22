import XCTest
import VectorARCore

final class DiagnosticGeometryTests: XCTestCase {
    private typealias P = SIMD3<Float>

    func testSampleRepresentsAvailableStatesAndHonorsUnknownFilter() {
        var grid = ScanOccupancyGrid(resolution: 1, halfExtent: P(3, 3, 3))
        grid.observe(camera: P(-1.5, 0.5, 0.5), surface: P(1.5, 0.5, 0.5))
        let center = P(0.5, 0.5, 0.5)
        let sample = grid.sampleDebug(around: center, halfExtent: 2, maxCount: 9)
        XCTAssertEqual(sample.count, 9)
        XCTAssertTrue(sample.contains { $0.state == .free })
        XCTAssertTrue(sample.contains { $0.state == .occupied })
        XCTAssertTrue(sample.contains { $0.state == .unknown })
        XCTAssertEqual(sample, grid.sampleDebug(around: center, halfExtent: 2, maxCount: 9))
        XCTAssertEqual(Set(sample.map(\.center)).count, sample.count)
        for voxel in sample {
            XCTAssertEqual(voxel.state, grid.state(at: voxel.center))
            for axis in 0..<3 { XCTAssertLessThanOrEqual(abs(voxel.center[axis] - center[axis]), 2) }
        }
        let observed = grid.sampleDebug(around: center, halfExtent: 2, maxCount: 20, includeUnknown: false)
        XCTAssertEqual(observed.filter { $0.state == .free }.count, 3)
        XCTAssertEqual(observed.filter { $0.state == .occupied }.count, 1)
        XCTAssertFalse(observed.contains { $0.state == .unknown })
    }

    func testSampleClipsAtGridEdgesAndRejectsInvalidInputs() {
        let grid = ScanOccupancyGrid(resolution: 0.25, halfExtent: P(1, 1, 1))
        let around = P(1.2, 0, 0)
        let sample = grid.sampleDebug(around: around, halfExtent: 0.4, maxCount: 15)
        XCTAssertFalse(sample.isEmpty)
        for voxel in sample {
            for axis in 0..<3 {
                XCTAssertLessThan(abs(voxel.center[axis]), 1)
                XCTAssertLessThanOrEqual(abs(voxel.center[axis] - around[axis]), 0.4)
            }
        }
        XCTAssertTrue(grid.sampleDebug(around: P(3, 0, 0), halfExtent: 1, maxCount: 12).isEmpty)
        XCTAssertTrue(grid.sampleDebug(around: P(.nan, 0, 0), halfExtent: 1, maxCount: 12).isEmpty)
        XCTAssertTrue(grid.sampleDebug(around: .zero, halfExtent: .infinity, maxCount: 12).isEmpty)
        XCTAssertTrue(grid.sampleDebug(around: .zero, halfExtent: 1, maxCount: 0).isEmpty)
        XCTAssertTrue(grid.sampleDebug(around: .zero, halfExtent: 1, maxCount: 10, includeUnknown: false).isEmpty)
    }

    func testHugeSparseRegionStillReturnsBoundedDeterministicMixedSample() {
        var grid = ScanOccupancyGrid(resolution: 0.01, halfExtent: P(9, 9, 9))
        grid.observe(camera: P(0.005, 0.005, 0.005), surface: P(0.035, 0.005, 0.005))
        let sample = grid.sampleDebug(around: .zero, halfExtent: .greatestFiniteMagnitude, maxCount: Int.max)
        XCTAssertEqual(sample.count, 2_048)
        XCTAssertTrue(sample.contains { $0.state == .free })
        XCTAssertTrue(sample.contains { $0.state == .occupied })
        XCTAssertTrue(sample.contains { $0.state == .unknown })
        XCTAssertEqual(sample, grid.sampleDebug(around: .zero, halfExtent: .greatestFiniteMagnitude, maxCount: Int.max))
    }

    func testClearanceIsLimitedByObservedSpaceAndRealGeometry() {
        var grid = ScanOccupancyGrid(resolution: 0.25, halfExtent: P(2, 2, 2))
        for x in -8..<8 {
            for y in -8..<8 {
                let centerX = (Float(x) + 0.5) * 0.25
                let centerY = (Float(y) + 0.5) * 0.25
                grid.observe(camera: P(centerX, centerY, -2), surface: P(centerX, centerY, 2))
            }
        }
        let point = P(0.125, 0.125, 0.125)
        XCTAssertEqual(ArenaCollision.verifiedClearance(at: point, meshes: [], grid: grid, maxRadius: 0.6), 0.6)
        let obstacle = CollisionMesh.box(center: P(0.75, 0.125, 0.125), size: P(0.1, 2, 2), yaw: 0)
        let meshClearance = ArenaCollision.verifiedClearance(at: point, meshes: [obstacle], grid: grid)
        XCTAssertGreaterThan(meshClearance, 0.57)
        XCTAssertLessThan(meshClearance, 0.575)
        XCTAssertTrue(ArenaCollision.canMove(from: point, to: point, radius: meshClearance, margin: 0,
                                             meshes: [obstacle], grid: grid))
        grid.markOccupied(at: P(0.625, 0.125, 0.125))
        let occupiedClearance = ArenaCollision.verifiedClearance(at: point, meshes: [], grid: grid)
        XCTAssertGreaterThan(occupiedClearance, 0.37)
        XCTAssertLessThan(occupiedClearance, 0.375)
        XCTAssertTrue(ArenaCollision.canMove(from: point, to: point, radius: occupiedClearance, margin: 0,
                                             meshes: [], grid: grid))
        grid.markOccupied(at: point)
        XCTAssertEqual(ArenaCollision.verifiedClearance(at: point, meshes: [], grid: grid), 0)
    }

    func testClearanceRejectsUnknownAndInvalidGeometry() {
        var grid = ScanOccupancyGrid(resolution: 0.25)
        let point = P(0.125, 0.125, 0.125)
        XCTAssertEqual(ArenaCollision.verifiedClearance(at: point, meshes: [], grid: grid), 0)
        grid.observe(camera: point, surface: point + P(1, 0, 0))
        let partial = ArenaCollision.verifiedClearance(at: point, meshes: [], grid: grid)
        XCTAssertGreaterThan(partial, 0.12)
        XCTAssertLessThan(partial, 0.125)
        let invalid = CollisionMesh(triangles: [CollisionTriangle(.zero, point, P(.nan, 0, 0))])
        XCTAssertEqual(ArenaCollision.verifiedClearance(at: point, meshes: [invalid], grid: grid), 0)
        XCTAssertEqual(ArenaCollision.verifiedClearance(at: point, meshes: [], grid: grid, maxRadius: -.infinity), 0)
    }
}
