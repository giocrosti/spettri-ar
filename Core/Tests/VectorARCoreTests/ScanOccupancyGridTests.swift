import XCTest
import VectorARCore

final class ScanOccupancyGridTests: XCTestCase {
    func testResizePreservesWorldEvidenceAndLeavesNewSpaceUnknown() {
        var grid = ScanOccupancyGrid(resolution: 0.5, halfExtent: SIMD3(2, 2, 2))
        grid.observe(camera: SIMD3(-1.9, 0, 0), surface: SIMD3(1.6, 0, 0))
        grid.markOccupied(at: SIMD3(-1, 0, 0))
        let expanded = grid.resized(halfExtent: SIMD3(10, 2, 10))
        XCTAssertEqual(expanded.resolution, 0.5)
        XCTAssertEqual(expanded.summary.freeCells, grid.summary.freeCells)
        XCTAssertEqual(expanded.summary.occupiedCells, grid.summary.occupiedCells)
        XCTAssertEqual(expanded.summary.totalCells, 40 * 8 * 40)
        XCTAssertEqual(expanded.state(at: SIMD3(1.6, 0, 0)), .occupied)
        XCTAssertEqual(expanded.state(at: SIMD3(0.1, 0, 0)), .free)
        XCTAssertEqual(expanded.state(at: SIMD3(3, 0, 0)), .unknown)
        XCTAssertFalse(expanded.isFreeSweep(from: .zero, to: SIMD3(0, 0, 3), radius: 0))

        let cropped = expanded.resized(halfExtent: SIMD3(1, 2, 1))
        XCTAssertEqual(cropped.summary.totalCells, 4 * 8 * 4)
        XCTAssertEqual(cropped.summary.freeCells, 3)
        XCTAssertEqual(cropped.summary.occupiedCells, 1)
        XCTAssertEqual(cropped.state(at: SIMD3(-1, 0, 0)), .occupied)
        let restored = cropped.resized(halfExtent: SIMD3(2, 2, 2))
        XCTAssertEqual(restored.state(at: SIMD3(1.6, 0, 0)), .unknown)
        XCTAssertEqual(restored.state(at: SIMD3(-1.1, 0, 0)), .unknown)
        XCTAssertEqual(grid.state(at: SIMD3(-1.1, 0, 0)), .free)
    }

    func testUnobservedSpaceIsUnknown() {
        let grid = ScanOccupancyGrid(resolution: 0.5, halfExtent: SIMD3(2, 2, 2))
        XCTAssertEqual(grid.state(at: SIMD3(1, 0, 0)), .unknown)
        XCTAssertEqual(grid.summary.observedFraction, 0)
        XCTAssertEqual(grid.summary.freeVolumeCubicMeters, 0)
    }

    func testDepthRayMarksFreeSpaceAndSurfaceButNotSpaceBehind() {
        var grid = ScanOccupancyGrid(resolution: 0.5, halfExtent: SIMD3(3, 3, 3))
        grid.observe(camera: SIMD3(0.1, 0.1, 0.1), surface: SIMD3(1.6, 0.1, 0.1))
        XCTAssertEqual(grid.state(at: SIMD3(0.1, 0.1, 0.1)), .free)
        XCTAssertEqual(grid.state(at: SIMD3(1.1, 0.1, 0.1)), .free)
        XCTAssertEqual(grid.state(at: SIMD3(1.6, 0.1, 0.1)), .occupied)
        XCTAssertEqual(grid.state(at: SIMD3(2.1, 0.1, 0.1)), .unknown)
        XCTAssertEqual(grid.state(at: SIMD3(1.1, 0.6, 0.1)), .unknown)
        XCTAssertEqual(grid.summary.freeCells, 3)
        XCTAssertEqual(grid.summary.occupiedCells, 1)
        XCTAssertEqual(grid.summary.freeVolumeCubicMeters, 0.375, accuracy: 0.00001)
        XCTAssertEqual(grid.summary.observedFraction, 4 / Double(12 * 12 * 12), accuracy: 0.00001)
    }

    func testDistinctDepthFramesClearOnlyStaleUnmeshedCells() {
        let cell = SIMD3<Float>(0.6, 0.1, 0.1)
        let camera = SIMD3<Float>(0.1, 0.1, 0.1)
        let wall = CollisionMesh.box(center: cell, size: [0.1,1,1], yaw: 0)
        var grid = ScanOccupancyGrid(resolution: 0.5)
        grid.markOccupied(at: cell)
        for t in [0.0, 0.1, 0.2, 0.2] { grid.observe(camera: camera, surface: [2,0.1,0.1], timestamp: t) }
        XCTAssertEqual(grid.state(at: cell), .occupied)
        grid.markOccupied(at: cell)
        for t in [1.0, 1.0, 1.6] { grid.observe(camera: camera, surface: [2,0.1,0.1], timestamp: t) }
        XCTAssertEqual(grid.state(at: cell), .occupied)
        grid.observe(camera: camera, surface: [2,0.1,0.1], timestamp: 2, meshes: [wall])
        XCTAssertEqual(grid.state(at: cell), .occupied)
        for t in [3.0,3.2,3.6] { grid.observe(camera: camera, surface: [1.1,0.1,0.1], timestamp: t) }
        XCTAssertEqual(grid.state(at: cell), .occupied)
        for t in [4.0,4.2,4.5] { grid.observe(camera: camera, surface: [2,0.1,0.1], timestamp: t) }
        XCTAssertEqual(grid.state(at: cell), .free)
        XCTAssertTrue(grid.hasNoKnownBarrier(from: camera, to: [0.8,0.1,0.1]))
    }

    func testSingleObservationStopsAtOccupiedCell() {
        var grid = ScanOccupancyGrid(resolution: 0.5, halfExtent: SIMD3(3, 3, 3))
        grid.markOccupied(at: SIMD3(0.6, 0.1, 0.1))
        grid.observe(camera: SIMD3(0.1, 0.1, 0.1), surface: SIMD3(2.1, 0.1, 0.1))
        XCTAssertEqual(grid.state(at: SIMD3(0.6, 0.1, 0.1)), .occupied)
        XCTAssertEqual(grid.state(at: SIMD3(1.1, 0.1, 0.1)), .unknown)
        XCTAssertEqual(grid.state(at: SIMD3(2.1, 0.1, 0.1)), .occupied)
        XCTAssertEqual(grid.summary.occupiedCells, 2)
    }

    func testRepeatedObservationIsIdempotentAndResetClearsEvidence() {
        var grid = ScanOccupancyGrid(resolution: 0.5, halfExtent: SIMD3(2, 2, 2))
        let start = SIMD3<Float>(0.1, 0.1, 0.1)
        let end = SIMD3<Float>(1.1, 0.1, 0.1)
        grid.observe(camera: start, surface: end)
        let first = grid.summary
        grid.observe(camera: start, surface: end)
        XCTAssertEqual(grid.summary, first)
        grid.markOccupied(at: SIMD3(0.6, 0.1, 0.1))
        XCTAssertEqual(grid.summary.freeCells, first.freeCells - 1)
        XCTAssertEqual(grid.summary.occupiedCells, first.occupiedCells + 1)
        grid.reset()
        XCTAssertEqual(grid.summary.observedFraction, 0)
        XCTAssertEqual(grid.state(at: end), .unknown)
    }

    func testRayClipsToBoundsWithoutCountingOutsideCells() {
        var grid = ScanOccupancyGrid(resolution: 0.5, halfExtent: SIMD3(1, 1, 1))
        grid.observe(camera: SIMD3(-2, 0.1, 0.1), surface: SIMD3(2, 0.1, 0.1))
        XCTAssertEqual(grid.summary.freeCells, 4)
        XCTAssertEqual(grid.summary.occupiedCells, 0)
        XCTAssertEqual(grid.state(at: SIMD3(-1.1, 0.1, 0.1)), .unknown)
        XCTAssertEqual(grid.state(at: SIMD3(1.1, 0.1, 0.1)), .unknown)
    }

    func testDiagonalTraversesOnlyIntersectedCells() {
        var grid = ScanOccupancyGrid(resolution: 0.5, halfExtent: SIMD3(2, 2, 2))
        grid.observe(camera: SIMD3(0.1, 0.1, 0.1), surface: SIMD3(1.1, 1.1, 1.1))
        XCTAssertEqual(grid.state(at: SIMD3(0.6, 0.6, 0.6)), .free)
        XCTAssertEqual(grid.state(at: SIMD3(0.6, 0.1, 0.1)), .unknown)
        XCTAssertEqual(grid.state(at: SIMD3(1.1, 1.1, 1.1)), .occupied)
    }

    func testRayInNegativeDirectionAcrossWorldOrigin() {
        var grid = ScanOccupancyGrid(resolution: 0.5, halfExtent: SIMD3(2, 2, 2))
        grid.observe(camera: SIMD3(0.6, 0.1, 0.1), surface: SIMD3(-0.6, 0.1, 0.1))
        XCTAssertEqual(grid.state(at: SIMD3(0.1, 0.1, 0.1)), .free)
        XCTAssertEqual(grid.state(at: SIMD3(-0.1, 0.1, 0.1)), .free)
        XCTAssertEqual(grid.state(at: SIMD3(-0.6, 0.1, 0.1)), .occupied)
        XCTAssertEqual(grid.state(at: SIMD3(-1.1, 0.1, 0.1)), .unknown)
    }

    func testInvalidMeasurementsNeverMarkCells() {
        var grid = ScanOccupancyGrid()
        grid.observe(camera: .zero, surface: SIMD3(.nan, 1, 1))
        grid.observe(camera: .zero, surface: SIMD3(.infinity, 1, 1))
        grid.observe(camera: .zero, surface: .zero)
        XCTAssertEqual(grid.summary.observedFraction, 0)
    }
}
