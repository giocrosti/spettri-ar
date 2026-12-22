import XCTest
import VectorARCore

final class ArenaCollisionTests: XCTestCase {
    private typealias P = SIMD3<Float>
    private let forward = P(0, 0, 1)

    /// Synthetic depth scans of a corridor. No occupied cells inside, so a
    /// passing wall test must actually exercise the triangle intersection.
    private func corridor() -> ScanOccupancyGrid {
        var grid = ScanOccupancyGrid(resolution: 0.25, halfExtent: P(2, 2, 5))
        for i in -8..<8 {
            for j in -8..<8 {
                let x = (Float(i) + 0.5) * 0.25
                let y = (Float(j) + 0.5) * 0.25
                grid.observe(camera: P(x, y, -1), surface: P(x, y, 5))
            }
        }
        return grid
    }

    private func wall(_ z: Float) -> CollisionMesh {
        let a = P(-1.5, -1.5, z)
        let b = P(1.5, -1.5, z)
        let c = P(1.5, 1.5, z)
        let d = P(-1.5, 1.5, z)
        return CollisionMesh(triangles: [CollisionTriangle(a, b, c), CollisionTriangle(a, c, d)])
    }

    private func shoot(_ z: Float, _ obstacles: [CollisionMesh], in grid: ScanOccupancyGrid) -> ShotResult {
        ArenaCollision.shot(origin: .zero, direction: forward, targetCenter: P(0, 0, z), targetRadius: 0.2,
                            meshes: obstacles, grid: grid, maxDistance: 4)
    }

    func testProjectileStopsBeforeWallButTraversesUnknownSpace() {
        let grid = corridor()
        let end = P(0, 0, 4)
        XCTAssertEqual(ArenaCollision.projectileTravelDistance(from: .zero, to: end, radius: 0.035,
            meshes: [], grid: grid), 4, accuracy: 0.001)
        let allowed = ArenaCollision.projectileTravelDistance(from: .zero, to: end, radius: 0.035,
            meshes: [wall(2)], grid: grid)
        XCTAssertGreaterThan(allowed, 1.8)
        XCTAssertLessThan(allowed, 1.965)
        let unknown = ScanOccupancyGrid(resolution: 0.25, halfExtent: P(2, 2, 5))
        XCTAssertEqual(ArenaCollision.projectileTravelDistance(from: .zero, to: end, radius: 0.035,
            meshes: [], grid: unknown), 4, accuracy: 0.001)
        XCTAssertEqual(ArenaCollision.projectileTravelDistance(from: .zero, to: end, radius: 0.035,
            meshes: [wall(2)], grid: unknown), allowed, accuracy: 0.001)
    }

    func testProjectileCrossingAndDodgeUseSynchronizedTime() {
        let start = P(0, 0, 0)
        let end = P(0, 0, 2)
        func hits(_ playerStart: P, _ playerEnd: P) -> Bool {
            ProjectileCollision.intersectsPlayer(from: start, to: end, projectileRadius: 0.035,
                playerFrom: playerStart, playerTo: playerEnd, playerRadius: 0.18)
        }
        XCTAssertTrue(hits(P(0, 0, 1), P(0, 0, 1)))
        XCTAssertTrue(hits(P(-1, 0, 1), P(1, 0, 1)))
        XCTAssertFalse(hits(P(0, 0, 1), P(1, 0, 1)))
        XCTAssertFalse(hits(P(1, 0, 1), P(1, 0, 1)))
    }

    func testProjectileFlightKeepsLaunchDirectionAndRange() throws {
        var flight = try XCTUnwrap(ProjectileFlight(origin: .zero, direction: P(0, 0, 2),
            speed: 2, maxDistance: 1, radius: 0.035))
        let first = try XCTUnwrap(flight.nextPosition(deltaTime: 0.2))
        XCTAssertEqual(first.z, 0.4, accuracy: 0.0001)
        XCTAssertFalse(flight.advance(to: P(0.5, 0, 0.4)))
        XCTAssertTrue(flight.advance(to: first))
        XCTAssertEqual(flight.remainingDistance, 0.6, accuracy: 0.0001)
        let last = try XCTUnwrap(flight.nextPosition(deltaTime: 1))
        XCTAssertEqual(last.z, 1, accuracy: 0.0001)
        XCTAssertTrue(flight.advance(to: last))
        XCTAssertTrue(flight.isFinished)
    }

    func testRaySphereNormalizesDirectionAndClipsRange() throws {
        let center = P(0, 0, 2)
        func distance(_ origin: P, _ direction: P, _ limit: Float = 5) -> Float? {
            ArenaCollision.raySphere(origin: origin, direction: direction, center: center,
                                     radius: 0.5, maxDistance: limit)
        }
        XCTAssertEqual(try XCTUnwrap(distance(.zero, forward * 3)), 1.5, accuracy: 1e-6)
        XCTAssertEqual(try XCTUnwrap(distance(P(0.5, 0, 0), forward)), 2, accuracy: 1e-6)
        XCTAssertEqual(distance(center, forward), 0)
        XCTAssertNil(distance(.zero, -forward))
        XCTAssertNil(distance(.zero, forward, 1.49))
        XCTAssertNil(distance(P(0.501, 0, 0), forward))
        XCTAssertNil(distance(.zero, .zero))
        XCTAssertNil(distance(.zero, P(.nan, 0, 0)))
    }

    func testRayTriangleBothSidesEdgesAndDegeneracy() throws {
        let face = CollisionTriangle(P(0, -1, 2), P(1, 0, 2), P(0, 1, 2))
        func distance(_ origin: P, _ direction: P, _ limit: Float = 4) -> Float? {
            ArenaCollision.rayTriangle(origin: origin, direction: direction, triangle: face, maxDistance: limit)
        }
        XCTAssertEqual(try XCTUnwrap(distance(.zero, forward)), 2, accuracy: 1e-6)
        XCTAssertEqual(try XCTUnwrap(distance(P(0.5, 0, 3), -forward * 2)), 1, accuracy: 1e-6)
        XCTAssertEqual(try XCTUnwrap(distance(P(-1, 0, 2), P(1, 0, 0))), 1, accuracy: 1e-6)
        XCTAssertNil(distance(P(-0.001, 0, 0), forward))
        XCTAssertNil(distance(.zero, P(1, 0, 0)))
        XCTAssertNil(distance(.zero, forward, 1.99))
        XCTAssertNil(ArenaCollision.rayTriangle(origin: .zero, direction: forward,
                                               triangle: CollisionTriangle(.zero, forward, forward * 2), maxDistance: 4))
    }

    func test01WallAtTwoMetersBlocksDroneAtThreeRegardlessOfOrder() {
        let grid = corridor()
        XCTAssertEqual(shoot(3, [], in: grid), .hit)
        XCTAssertEqual(shoot(3, [wall(2), wall(3.5)], in: grid), .blocked)
        XCTAssertEqual(shoot(3, [wall(3.5), wall(2)], in: grid), .blocked)
    }

    func test02DroneAtOneAndAHalfMetersCanBeHitBeforeWallAtTwo() {
        let grid = corridor()
        XCTAssertEqual(shoot(1.5, [wall(2)], in: grid), .hit)
        XCTAssertEqual(shoot(1.5, [wall(1.31)], in: grid), .blocked)
        XCTAssertEqual(ArenaCollision.shot(origin: .zero, direction: P(1, 0, 1), targetCenter: forward * 1.5,
                                           targetRadius: 0.2, meshes: [], grid: grid, maxDistance: 4), .miss)
    }

    func test03HighSpeedSweepCannotTunnelThroughThinWall() {
        let grid = corridor()
        let end = P(0.25, 0, 4)
        XCTAssertTrue(ArenaCollision.canMove(from: .zero, to: end, radius: 0.14, margin: 0.04, meshes: [], grid: grid))
        XCTAssertFalse(ArenaCollision.canMove(from: .zero, to: end, radius: 0.14, margin: 0.04,
                                              meshes: [wall(1.73)], grid: grid))
    }

    func test04SofaBlocksLowerRayButLeavesUpperPartExposed() {
        let grid = corridor()
        let sofa = CollisionMesh.box(center: P(0, -0.5, 2), size: P(2, 1, 0.6), yaw: 0)
        func shot(_ height: Float) -> ShotResult {
            ArenaCollision.shot(origin: .zero, direction: P(0, height, 3), targetCenter: forward * 3,
                                targetRadius: 0.3, meshes: [sofa], grid: grid, maxDistance: 4)
        }
        XCTAssertEqual(shot(-0.2), .blocked)
        XCTAssertEqual(shot(0.2), .hit)
    }

    func test05DoorwayRequiresGeometricClearanceOnBothSides() {
        let grid = corridor()
        let sides = [-1.1, 1.1].map { x in
            CollisionMesh.box(center: P(Float(x), 0, 2), size: P(1.5, 2, 0.1), yaw: 0)
        }
        func allowed(_ margin: Float, _ grid: ScanOccupancyGrid) -> Bool {
            ArenaCollision.canMove(from: forward, to: forward * 3, radius: 0.25,
                                   margin: margin, meshes: sides, grid: grid)
        }
        XCTAssertTrue(allowed(0.05, grid))
        XCTAssertFalse(allowed(0.11, grid))
        XCTAssertTrue(allowed(0.05, ScanOccupancyGrid()))
    }

    func test06UnknownSpawnAndIntermediateCellsPermitMovement() {
        var grid = ScanOccupancyGrid(resolution: 0.25)
        let p = P(0.125, 0.125, 0.125)
        let q = p + forward * 3
        XCTAssertTrue(ArenaCollision.canMove(from: p, to: p, radius: 0.1, margin: 0, meshes: [], grid: grid))
        // Observe the two endpoints from the side, without an occupied voxel
        // anywhere on the segment between them. The unknown gap stays traversable.
        grid.observe(camera: p, surface: p + P(1, 0, 0))
        grid.observe(camera: q, surface: q + P(1, 0, 0))
        XCTAssertTrue(ArenaCollision.canMove(from: p, to: p, radius: 0.1, margin: 0, meshes: [], grid: grid))
        XCTAssertTrue(grid.isFreeSweep(from: q, to: q, radius: 0.1))
        XCTAssertEqual(grid.state(at: (p + q) * 0.5), .unknown)
        XCTAssertFalse(grid.isFreeSweep(from: p, to: p, radius: 0.13))
        XCTAssertFalse(grid.isFreeSweep(from: p, to: q, radius: 0.1))
        XCTAssertTrue(ArenaCollision.canMove(from: p, to: q, radius: 0.1, margin: 0, meshes: [], grid: grid))
        XCTAssertEqual(shoot(3, [], in: ScanOccupancyGrid()), .hit)
    }

    func testOccupiedVoxelDoesNotBlockFlightOrShotWithoutAnyTriangle() {
        var grid = corridor()
        grid.markOccupied(at: P(0.1, 0.1, 2.1))
        XCTAssertTrue(ArenaCollision.canMove(from: forward, to: forward * 3, radius: 0.1,
                                              margin: 0, meshes: [], grid: grid))
        XCTAssertEqual(shoot(3, [], in: grid), .hit)
    }

    func testRotatedBarrierBlocksBothDirectionsAndInteriorSpawn() {
        let grid = corridor()
        let center = forward * 2
        let barrier = CollisionMesh.box(center: center, size: P(1.2, 2, 0.08), yaw: .pi / 4)
        XCTAssertEqual(shoot(3, [barrier], in: grid), .blocked)
        XCTAssertFalse(ArenaCollision.canMove(from: forward * 3, to: forward, radius: 0.12,
                                              margin: 0, meshes: [barrier], grid: grid))
        XCTAssertFalse(ArenaCollision.canMove(from: center, to: center, radius: 0.01,
                                              margin: 0, meshes: [barrier], grid: grid))
    }

    func testSweepNearEdgeVertexAndStationaryFace() {
        let grid = corridor()
        let triangle = CollisionTriangle(P(0, -1, 2), P(1, 0, 2), P(0, 1, 2))
        let mesh = CollisionMesh(triangles: [triangle])
        func allowed(_ from: P, _ to: P) -> Bool {
            ArenaCollision.canMove(from: from, to: to, radius: 0.1, margin: 0.02, meshes: [mesh], grid: grid)
        }
        XCTAssertFalse(allowed(P(-0.119, 0, 1), P(-0.119, 0, 3)))
        XCTAssertTrue(allowed(P(-0.121, 0, 1), P(-0.121, 0, 3)))
        XCTAssertFalse(allowed(P(1.11, 0, 1), P(1.11, 0, 3)))
        XCTAssertTrue(allowed(P(1.13, 0, 1), P(1.13, 0, 3)))
        let spawn = P(0.4, 0, 1.9)
        XCTAssertFalse(allowed(spawn, spawn))
    }

    func testInvalidMeasurementsAndGeometryFailClosed() {
        let grid = corridor()
        let invalid = P(.infinity, 0, 0)
        let mesh = CollisionMesh(triangles: [CollisionTriangle(.zero, forward, invalid)])
        XCTAssertEqual(shoot(3, [mesh], in: grid), .blocked)
        XCTAssertFalse(grid.isFreeSweep(from: .zero, to: invalid, radius: 0))
        XCTAssertFalse(grid.isFreeSweep(from: .zero, to: forward, radius: .nan))
        XCTAssertFalse(ArenaCollision.canMove(from: .zero, to: forward, radius: 0.1, margin: -1, meshes: [], grid: grid))
        XCTAssertFalse(ArenaCollision.canMove(from: .zero, to: invalid, radius: 0.1, margin: 0, meshes: [], grid: grid))
        XCTAssertFalse(ArenaCollision.canMove(from: .zero, to: forward, radius: 0.1, margin: 0, meshes: [mesh], grid: grid))
    }

    func testVisualBeamStopsAtWallAndTraversesUnobservedSpace() {
        let grid = corridor()
        XCTAssertEqual(ArenaCollision.visibleRayLength(origin: .zero, direction: forward, maxDistance: 4, meshes: [wall(2)], grid: grid), 2, accuracy: 0.001)
        XCTAssertEqual(ArenaCollision.visibleRayLength(origin: .zero, direction: forward, maxDistance: 4, meshes: [], grid: ScanOccupancyGrid()), 4)
        XCTAssertEqual(ArenaCollision.visibleRayLength(origin: .zero, direction: forward, maxDistance: 4, meshes: [], grid: grid), 4, accuracy: 0.001)
    }

    func testMeshHierarchyFindsNearestFaceAndSweptEdgeAcrossBranches() {
        let grid = ScanOccupancyGrid()
        var faces = (1...24).map { index in
            let x = Float(index) + 2
            return CollisionTriangle(P(x, -1, 2), P(x + 1, 0, 2), P(x, 1, 2))
        }
        faces.append(CollisionTriangle(P(0, -1, 3), P(1, 0, 3), P(0, 1, 3)))
        faces.append(CollisionTriangle(P(0, -1, 1), P(1, 0, 1), P(0, 1, 1)))
        let meshes = [CollisionMesh(triangles: faces)]
        XCTAssertEqual(ArenaCollision.visibleRayLength(origin: .zero, direction: forward,
            maxDistance: 4, meshes: meshes, grid: grid), 1, accuracy: 0.001)
        XCTAssertFalse(ArenaCollision.canMove(from: P(-0.09, 0, 0), to: P(-0.09, 0, 4),
            radius: 0.1, margin: 0, meshes: meshes, grid: grid))
        XCTAssertTrue(ArenaCollision.canMove(from: P(-0.11, 0, 0), to: P(-0.11, 0, 4),
            radius: 0.1, margin: 0, meshes: meshes, grid: grid))
    }
}
