import XCTest
import VectorARCore

final class ArenaNavigationTests: XCTestCase {
    private typealias P = SIMD3<Float>

    /// Valid synthetic scan rays fill the bounded arena, with no surface inside it.
    private func room() -> ScanOccupancyGrid {
        var grid = ScanOccupancyGrid(resolution: 0.25, halfExtent: P(2, 1, 2))
        for x in -8..<8 {
            for y in -4..<4 {
                let centerX = (Float(x) + 0.5) * 0.25
                let centerY = (Float(y) + 0.5) * 0.25
                grid.observe(camera: P(centerX, centerY, -2), surface: P(centerX, centerY, 2))
            }
        }
        return grid
    }

    private func assertSafe(_ path: [P], from: P, to: P, radius: Float, margin: Float,
                            meshes: [CollisionMesh], grid: ScanOccupancyGrid,
                            file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(path.last, to, file: file, line: line)
        var start = from
        for next in path {
            XCTAssertNotEqual(start, next, file: file, line: line)
            XCTAssertTrue(ArenaCollision.canMove(from: start, to: next, radius: radius, margin: margin,
                                                  meshes: meshes, grid: grid), file: file, line: line)
            start = next
        }
    }

    func testRouteAroundWallCertifiesEverySmoothedSegment() throws {
        let grid = room()
        let from = P(-1.125, 0.125, -1.125)
        let to = P(-1.125, 0.125, 1.125)
        let wall = CollisionMesh.box(center: P(-0.75, 0, 0), size: P(2.5, 3, 0.1), yaw: 0)
        XCTAssertFalse(ArenaCollision.canMove(from: from, to: to, radius: 0.1, margin: 0.03,
                                              meshes: [wall], grid: grid))
        let path = try XCTUnwrap(ArenaNavigation.path(from: from, to: to, radius: 0.1, margin: 0.03,
                                                      meshes: [wall], grid: grid))
        XCTAssertGreaterThan(path.count, 1)
        XCTAssertTrue(path.contains { $0.x > 0.5 })
        assertSafe(path, from: from, to: to, radius: 0.1, margin: 0.03, meshes: [wall], grid: grid)
        XCTAssertNil(ArenaNavigation.path(from: from, to: to, radius: 0.1, margin: 0.03,
                                           meshes: [wall], grid: grid, maxExpandedNodes: 1))
    }

    func testDoorwayCanBeReachedButRejectsLargerSphere() throws {
        let grid = room()
        let from = P(-1.125, 0.125, -1.125)
        let to = P(-1.125, 0.125, 1.125)
        let walls = [-1.1875, 1.1875].map { x in
            CollisionMesh.box(center: P(Float(x), 0, 0), size: P(1.625, 3, 0.1), yaw: 0)
        }
        let path = try XCTUnwrap(ArenaNavigation.path(from: from, to: to, radius: 0.16, margin: 0.04,
                                                      meshes: walls, grid: grid))
        XCTAssertGreaterThan(path.count, 1)
        assertSafe(path, from: from, to: to, radius: 0.16, margin: 0.04, meshes: walls, grid: grid)
        XCTAssertNil(ArenaNavigation.path(from: from, to: to, radius: 0.32, margin: 0.07,
                                           meshes: walls, grid: grid))
    }

    func testUnknownCellsAndDiagonalCornerPermitTravel() {
        var grid = ScanOccupancyGrid(resolution: 1, halfExtent: P(3, 3, 3))
        let from = P(0.5, 0.5, 0.5)
        let to = P(1.5, 0.5, 1.5)
        XCTAssertEqual(ArenaNavigation.path(from: from, to: to, radius: 0.1, margin: 0,
                                             meshes: [], grid: grid), [to])
        grid.observe(camera: from, surface: P(0.5, 3, 0.5))
        grid.observe(camera: to, surface: P(1.5, 3, 1.5))
        XCTAssertEqual(grid.state(at: from), .free)
        XCTAssertEqual(grid.state(at: to), .free)
        XCTAssertEqual(grid.state(at: P(0.5, 0.5, 1.5)), .unknown)
        XCTAssertEqual(ArenaNavigation.path(from: from, to: to, radius: 0.1, margin: 0,
                                             meshes: [], grid: grid), [to])
    }

    func testOccupiedVoxelDoesNotInvalidateDirectRoute() {
        var grid = room()
        let from = P(0.125, 0.125, -1.125)
        let to = P(0.125, 0.125, 1.125)
        XCTAssertEqual(ArenaNavigation.path(from: from, to: to, radius: 0.1, margin: 0.02,
                                             meshes: [], grid: grid), [to])
        grid.markOccupied(at: P(0.125, 0.125, 0.125))
        XCTAssertEqual(ArenaNavigation.path(from: from, to: to, radius: 0.1, margin: 0.02,
                                             meshes: [], grid: grid), [to])
        grid.markOccupied(at: to)
        XCTAssertEqual(ArenaNavigation.path(from: from, to: to, radius: 0.1, margin: 0.02,
                                             meshes: [], grid: grid), [to])
    }

    func testDetourThroughUnknownSpaceUsesMeshClearance() throws {
        let grid = ScanOccupancyGrid(resolution: 0.25, halfExtent: P(2, 1, 2))
        let from = P(-1.125, 0.125, -1.125)
        let to = P(-1.125, 0.125, 1.125)
        let wall = CollisionMesh.box(center: P(-0.75, 0, 0), size: P(2.5, 3, 0.1), yaw: 0)
        let path = try XCTUnwrap(ArenaNavigation.path(from: from, to: to, radius: 0.1, margin: 0.03,
                                                      meshes: [wall], grid: grid))
        XCTAssertGreaterThan(path.count, 1)
        assertSafe(path, from: from, to: to, radius: 0.1, margin: 0.03, meshes: [wall], grid: grid)
    }

    func testInvalidEndpointsMarginsGeometryAndBudgetFailClosed() {
        let grid = room()
        let from = P(0.125, 0.125, -1.125)
        let to = P(0.125, 0.125, 1.125)
        let invalid = CollisionMesh(triangles: [CollisionTriangle(from, to, P(.nan, 0, 0))])
        XCTAssertNil(ArenaNavigation.path(from: from, to: P(3, 0, 0), radius: 0.1, margin: 0,
                                           meshes: [], grid: grid))
        XCTAssertNil(ArenaNavigation.path(from: from, to: to, radius: 0, margin: 0,
                                           meshes: [], grid: grid))
        XCTAssertNil(ArenaNavigation.path(from: from, to: to, radius: 0.1, margin: -.infinity,
                                           meshes: [], grid: grid))
        XCTAssertNil(ArenaNavigation.path(from: from, to: to, radius: 0.1, margin: 0,
                                           meshes: [invalid], grid: grid))
        XCTAssertNil(ArenaNavigation.path(from: from, to: to, radius: 0.1, margin: 0,
                                           meshes: [], grid: grid, maxExpandedNodes: 0))
    }
}
