import XCTest
import simd
@testable import VectorARCore

final class GhostTests: XCTestCase {
    private let dt = Float(1.0 / 60)
    private let player = SIMD3<Float>(0, 1.5, 3)

    private func gate(_ kind: GhostGate.Kind = .door) throws -> GhostGate {
        try XCTUnwrap(GhostGate(kind: kind, first: [-0.45, 1.2, 0], second: [0.45, 1.2, 0], viewer: player, floor: 0))
    }

    private func hunting(_ kind: GhostGate.Kind = .door) throws -> Ghost {
        var ghost = Ghost(gate: try gate(kind))
        for _ in 0..<600 where ghost.phase == .emerging { _ = ghost.update(dt, player: player) { _ in false } }
        XCTAssertEqual(ghost.phase, .hunting)
        return ghost
    }

    func testGateFacesTheRoomAndRejectsBadEdges() throws {
        let door = try gate()
        XCTAssertGreaterThan(door.side(of: player), 0)
        XCTAssertEqual(door.width, 0.9, accuracy: 0.001)
        XCTAssertEqual(door.center.y, 0)
        let reversed = GhostGate(kind: .door, first: [0.45, 1.2, 0], second: [-0.45, 1.2, 0], viewer: player, floor: 0)
        XCTAssertEqual(try XCTUnwrap(reversed).normal.z, door.normal.z, accuracy: 0.001)
        XCTAssertNil(GhostGate(kind: .door, first: [0, 1, 0], second: [0.1, 1, 0], viewer: player, floor: 0))
        XCTAssertNil(GhostGate(kind: .door, first: [-0.5, 1, 0], second: [0.5, 1, 0], viewer: [0, 1, 0.2], floor: 0))
        XCTAssertNil(GhostGate(kind: .door, first: [.nan, 1, 0], second: [0.5, 1, 0], viewer: player, floor: 0))
        XCTAssertGreaterThan(try gate(.window).sill, 0)
    }

    func testEmergesFromBehindTheGateThenDescendsFromAWindow() throws {
        var ghost = Ghost(gate: try gate(.window))
        XCTAssertLessThan(ghost.gate.side(of: ghost.pose.position), 0)
        _ = ghost.update(dt, player: player) { _ in false }
        let high = ghost.pose.position.y
        ghost = try hunting(.window)
        XCTAssertGreaterThan(ghost.gate.side(of: ghost.pose.position), 0)
        for _ in 0..<90 { _ = ghost.update(dt, player: player) { _ in false } }
        XCTAssertLessThan(ghost.pose.position.y, high)
        XCTAssertLessThan(ghost.pose.position.y, 0.2)
    }

    func testTwoPistolShotsKillAndNeverOne() throws {
        for head in [false, true] {
            var ghost = try hunting()
            let damage = WeaponKind.p9.configuration.damage
            XCTAssertFalse(ghost.hit(damage: damage, head: head))
            XCTAssertTrue(ghost.alive)
            XCTAssertTrue(ghost.hit(damage: damage, head: head))
            XCTAssertFalse(ghost.alive)
            XCTAssertNil(ghost.intersection(origin: player, direction: [0, 0, -1], range: 10))
        }
    }

    func testReachesThePlayerAndSlaps() throws {
        var ghost = try hunting()
        var events: [GhostEvent] = []
        for _ in 0..<600 where !events.contains(.slap(25)) { events += ghost.update(dt, player: player) { _ in false } }
        XCTAssertEqual(events, [.windup, .slap(25)])
    }

    func testSteppingBackAvoidsTheSlap() throws {
        var ghost = try hunting()
        var events: [GhostEvent] = []
        for _ in 0..<600 where !events.contains(.windup) { events += ghost.update(dt, player: player) { _ in false } }
        for _ in 0..<70 { events += ghost.update(dt, player: player + [0, 0, 1]) { _ in false } }
        XCTAssertTrue(events.contains(.missed))
        XCTAssertFalse(events.contains(.slap(25)))
    }

    func testDyingLeavesRemainsThenDisappears() throws {
        var ghost = try hunting()
        ghost.hit(damage: 100, head: false)
        XCTAssertEqual(ghost.phase, .dying)
        var events: [GhostEvent] = []
        for _ in 0..<240 { events += ghost.update(dt, player: player) { _ in false } }
        XCTAssertEqual(events, [.gone])
        XCTAssertEqual(ghost.opacity, 0)
    }

    func testShotsRecogniseHeadAndBody() throws {
        let ghost = try hunting()
        let eye = SIMD3<Float>(0, 1.5, 3)
        let head = ghost.pose.world(GhostCloth.headCenter)
        let chest = ghost.pose.world([0, 0.8, 0])
        XCTAssertEqual(ghost.intersection(origin: eye, direction: head - eye, range: 10)?.head, true)
        XCTAssertEqual(ghost.intersection(origin: eye, direction: chest - eye, range: 10)?.head, false)
        XCTAssertNil(ghost.intersection(origin: eye, direction: [1, 0, -1], range: 10))
        XCTAssertNil(ghost.intersection(origin: eye, direction: chest - eye, range: 0.5))
    }

    func testPathGoesAroundFurnitureAndStaysOutOfIt() throws {
        let sofa: (SIMD2<Float>) -> Bool = { abs($0.x) < 0.8 && abs($0.y - 1.5) < 0.4 }
        let path = try XCTUnwrap(GhostPath.find(from: [0, 0], to: [0, 3], reach: 0.9, blocked: sofa))
        XCTAssertGreaterThan(path.count, 1)
        XCTAssertFalse(path.contains(where: sofa))
        var ghost = try hunting()
        var slapped = false
        for _ in 0..<1500 where !slapped {
            slapped = ghost.update(dt, player: player, blocked: sofa).contains(.slap(25))
            XCTAssertFalse(sofa([ghost.pose.position.x, ghost.pose.position.z]))
        }
        XCTAssertTrue(slapped)
    }

    func testAClosedRoomDoesNotTrapTheGhostForever() throws {
        let wall: (SIMD2<Float>) -> Bool = { abs($0.y - 1.4) < 0.2 }
        XCTAssertNil(GhostPath.find(from: [0, 0], to: [0, 3], reach: 0.9, blocked: wall))
        var ghost = try hunting()
        var slapped = false
        for _ in 0..<1500 where !slapped { slapped = ghost.update(dt, player: player, blocked: wall).contains(.slap(25)) }
        XCTAssertTrue(slapped)
    }

    func testSidearmAndHealth() {
        var gun = Sidearm()
        XCTAssertEqual(gun.fire(), .fired)
        XCTAssertEqual(gun.fire(), .busy)
        for _ in 0..<16 { gun.update(1); XCTAssertEqual(gun.fire(), .fired) }
        gun.update(1)
        XCTAssertEqual(gun.fire(), .empty)
        XCTAssertTrue(gun.reload())
        XCTAssertFalse(gun.reload())
        XCTAssertEqual(gun.fire(), .busy)
        gun.update(5)
        XCTAssertEqual(gun.ammo, 17)

        var health = SurvivorHealth()
        health.take(25)
        health.update(1)
        XCTAssertEqual(health.value, 75)
        for _ in 0..<600 { health.update(dt) }
        XCTAssertEqual(health.value, 100)
        for _ in 0..<4 { health.take(25) }
        XCTAssertTrue(health.dead)
        health.update(20)
        XCTAssertTrue(health.dead)
    }
}

final class GhostClothTests: XCTestCase {
    private let dt = Float(1.0 / 60)

    func testSheetHangsOverTheBodyWithoutTearing() {
        var pose = GhostPose(position: [0, 0.1, 0])
        var cloth = GhostCloth(pose: pose)
        cloth.settle(pose: pose, floor: 0)
        for frame in 0..<60 {
            pose.position.z += 0.65 * dt
            if frame > 30 { pose.leftHand = [-0.4, 1.74, 0.34]; pose.rightHand = [0.4, 1.71, 0.34] }
            cloth.step(dt, pose: pose, floor: 0)
        }
        XCTAssertTrue(cloth.positions.allSatisfy { $0.x.isFinite && $0.y.isFinite && $0.z.isFinite })
        XCTAssertTrue(cloth.positions.allSatisfy { $0.y >= 0.007 })
        XCTAssertLessThan(cloth.worstStretch, 2)
        let xs = cloth.positions.map(\.x)
        // Un legame sbagliato fra i bordi lo teneva aperto come una vela.
        XCTAssertLessThan((xs.max() ?? 9) - (xs.min() ?? -9), 1.9)
        XCTAssertGreaterThan(cloth.positions.map(\.y).max() ?? 0, 1.6)
        XCTAssertTrue(cloth.normals.allSatisfy { abs(simd_length($0) - 1) < 0.01 })
    }

    func testFaceStaysInFrontOfTheHead() {
        let pose = GhostPose(position: [0, 0.1, 0])
        var cloth = GhostCloth(pose: pose)
        cloth.settle(pose: pose, floor: 0)
        for x in [Float(-0.066), 0.066] {
            let eye = cloth.surface(cloth.anchor(at: [x, 0.215]), offset: 0.006)
            XCTAssertEqual(eye.x, x, accuracy: 0.05)
            XCTAssertGreaterThan(eye.z, 0.12)
            XCTAssertEqual(eye.y, 1.6, accuracy: 0.12)
        }
    }

    func testCollapseReachesTheFloor() {
        let pose = GhostPose(position: [0, 0.1, 0])
        var cloth = GhostCloth(pose: pose)
        cloth.settle(pose: pose, floor: 0, seconds: 1)
        cloth.collapse()
        for _ in 0..<150 { cloth.step(dt, pose: pose, floor: 0) }
        XCTAssertLessThan(cloth.positions.map(\.y).max() ?? 9, 0.75)
        XCTAssertTrue(cloth.positions.allSatisfy { $0.y >= 0.007 })
    }

    func testMeshIndicesAndAnchorsAreValid() {
        let cloth = GhostCloth(side: 25, pose: GhostPose())
        XCTAssertEqual(cloth.triangles.count % 3, 0)
        XCTAssertGreaterThan(cloth.triangles.count, 2000)
        XCTAssertTrue(cloth.triangles.allSatisfy { Int($0) < cloth.positions.count })
        for point in [SIMD2<Float>(0, 0), [1.2, 1.2], [-1.3, 0.4], [5, 5]] {
            let cell = cloth.anchor(at: point).cell
            XCTAssertLessThan(cell + cloth.side + 1, cloth.positions.count)
        }
    }
}
