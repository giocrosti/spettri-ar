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

    private func pack(_ count: Int, _ level: GhostLevel = .normal) throws -> GhostPack {
        GhostPack(gate: try gate(), count: count, level: level)
    }

    func testPackEntersOneAtATimeAndSpreadsOut() throws {
        var group = try pack(4)
        XCTAssertEqual(group.entered, 1)
        XCTAssertTrue(group.entering)
        let far = SIMD3<Float>(0, 1.5, 7)
        for _ in 0..<60 { _ = group.update(dt, player: far) { _ in false } }
        XCTAssertEqual(group.entered, 1)
        for _ in 0..<(60 * 14) { _ = group.update(dt, player: far) { _ in false } }
        XCTAssertEqual(group.entered, 4)
        XCTAssertFalse(group.entering)
        for a in 0..<4 {
            for b in (a + 1)..<4 {
                XCTAssertGreaterThan(simd_distance(group.members[a].pose.position, group.members[b].pose.position), 0.4)
            }
        }
        XCTAssertEqual(try pack(0).members.count, 1)
        XCTAssertEqual(try pack(99).members.count, GhostPack.sizes.upperBound)
    }

    func testPackAttacksInTurnAndEveryoneGetsAChance() throws {
        for level in GhostLevel.allCases {
            var group = try pack(5, level)
            var slappers: Set<Int> = []
            var closest = Float.infinity
            for frame in 0..<(60 * 30) {
                let events = group.update(dt, player: player) { _ in false }
                XCTAssertLessThanOrEqual(group.members.filter(\.attacking).count, level.attackers)
                for (member, event) in events {
                    if case .slap = event { slappers.insert(member) }
                }
                guard frame > 60 * 10 else { continue }
                for a in 0..<4 {
                    for b in (a + 1)..<5 {
                        closest = min(closest, simd_distance(group.members[a].pose.position, group.members[b].pose.position))
                    }
                }
            }
            XCTAssertEqual(slappers.count, 5, level.title)
            XCTAssertGreaterThan(closest, 0.3, level.title)
        }
    }

    /// Fermo e senza sparare si deve perdere, e prima ai livelli piu' alti.
    func testLevelsGetHarder() throws {
        var survived: [Float] = []
        for level in GhostLevel.allCases {
            var group = try pack(5, level)
            var health = SurvivorHealth()
            var time: Float = 0
            while !health.dead && time < 60 {
                time += dt
                health.update(dt)
                for (_, event) in group.update(dt, player: player, blocked: { _ in false }) {
                    if case .slap(let damage) = event { health.take(damage) }
                }
            }
            survived.append(time)
        }
        XCTAssertLessThan(survived[0], 15)
        XCTAssertLessThan(survived[1], survived[0])
        XCTAssertLessThan(survived[2], survived[1])
        XCTAssertEqual(GhostLevel.allCases.map(\.shots), [2, 3, 4])
    }

    func testFloorMemoryAsksTheRoomOnce() {
        var memory = FloorMemory()
        var asked = 0
        let query: (SIMD2<Float>) -> Bool = { point in asked += 1; return point.x > 1 }
        XCTAssertFalse(memory.blocked([0.51, 2], now: 0, query: query))
        XCTAssertFalse(memory.blocked([0.49, 2.02], now: 1, query: query))
        XCTAssertEqual(asked, 1)
        XCTAssertTrue(memory.blocked([1.5, 2], now: 1, query: query))
        XCTAssertFalse(memory.blocked([0.5, 2], now: 4, query: query))
        XCTAssertEqual(asked, 3)
        XCTAssertTrue(memory.blocked([.nan, 0], now: 4, query: query))
        XCTAssertEqual(asked, 3)
    }

    func testPackTakesTwoShotsEachAndEnds() throws {
        var group = try pack(3)
        for _ in 0..<(60 * 9) { _ = group.update(dt, player: [0, 1.5, 9]) { _ in false } }
        var shots = 0
        while group.living > 0 && shots < 20 {
            let target = try XCTUnwrap(group.members.first(where: \.alive))
            let eye = SIMD3<Float>(0, 1.5, 9)
            let aim = simd_normalize(target.pose.world([0, 0.95, 0]) - eye)
            let hit = try XCTUnwrap(group.intersection(origin: eye, direction: aim, range: 30))
            _ = group.hit(hit.member, damage: 22, head: hit.head)
            shots += 1
        }
        XCTAssertEqual(shots, 6)
        XCTAssertFalse(group.finished)
        for _ in 0..<240 { _ = group.update(dt, player: player) { _ in false } }
        XCTAssertTrue(group.finished)
    }

    func testAimingRemovesTheHipCone() {
        var gun = Sidearm()
        var widest: Float = 0
        for _ in 0..<300 {
            XCTAssertEqual(gun.deviation(aiming: true), .zero)
            widest = max(widest, simd_length(gun.deviation(aiming: false)))
        }
        XCTAssertLessThanOrEqual(widest, gun.hipCone)
        XCTAssertGreaterThan(widest, gun.hipCone * 0.8)
    }

    /// Voltarsi a destra deve portare la visuale a destra, comunque si tenga il telefono.
    func testGyroFollowsTheScreenInEveryOrientation() {
        // In orizzontale col lato basso a destra, la X del telefono punta in alto.
        XCTAssertEqual(GyroLook.landscapeRight.turn(rate: [-1, 0]).yaw, -1)
        XCTAssertEqual(GyroLook.landscapeRight.turn(rate: [0, -1]).pitch, 1)
        XCTAssertEqual(GyroLook.landscapeLeft.turn(rate: [1, 0]).yaw, -1)
        XCTAssertEqual(GyroLook.landscapeLeft.turn(rate: [0, 1]).pitch, 1)
        XCTAssertEqual(GyroLook.portrait.turn(rate: [0, -1]).yaw, -1)
        XCTAssertEqual(GyroLook.portrait.turn(rate: [1, 0]).pitch, 1)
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
    private let dt = GhostCloth.tick

    func testSheetHangsOverTheBodyWithoutTearing() {
        var pose = GhostPose(position: [0, 0.1, 0])
        var cloth = GhostCloth(pose: pose)
        cloth.settle(pose: pose, floor: 0)
        for frame in 0..<30 {
            pose.position.z += 0.65 * dt
            if frame > 15 { pose.leftHand = [-0.4, 1.74, 0.34]; pose.rightHand = [0.4, 1.71, 0.34] }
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

    func testSheetIsAFifthNarrowerWhateverWayItFaces() {
        for yaw in [Float(0), 0.9, .pi] {
            let pose = GhostPose(position: [2, 0.1, -3], yaw: yaw)
            var cloth = GhostCloth(pose: pose)
            cloth.settle(pose: pose, floor: 0)
            let axis = SIMD3<Float>(cos(yaw), 0, -sin(yaw))
            let across = cloth.positions.map { simd_dot($0 - pose.position, axis) }
            let width = (across.max() ?? 9) - (across.min() ?? -9)
            // A riposo prima misurava fra 1,1 e 1,2 metri.
            XCTAssertLessThan(width, 1.02)
            XCTAssertGreaterThan(width, 0.7)
        }
    }

    func testSteppingTogetherMatchesSteppingAlone() {
        let pose = GhostPose(position: [0, 0.1, 0])
        var alone = GhostCloth(side: 21, pose: pose)
        var group = [alone, alone, alone]
        for _ in 0..<20 {
            alone.step(dt, pose: pose, floor: 0)
            GhostCloth.stepAll(&group, dt: dt, poses: [pose, pose, pose], floor: 0)
        }
        for cloth in group { XCTAssertEqual(cloth.positions, alone.positions) }
    }

    func testPresentMovesBetweenTheLastTwoSteps() {
        var pose = GhostPose(position: [0, 0.1, 0])
        var cloth = GhostCloth(pose: pose)
        cloth.settle(pose: pose, floor: 0, seconds: 0.5)
        let old = cloth.positions
        pose.position.z += 0.04
        cloth.step(dt, pose: pose, floor: 0)
        let new = cloth.positions
        cloth.present(0)
        XCTAssertEqual(cloth.positions, old)
        cloth.present(0.5)
        XCTAssertEqual(cloth.positions[400].z, (old[400].z + new[400].z) / 2, accuracy: 0.0001)
        cloth.present(1)
        XCTAssertEqual(cloth.positions[400].z, new[400].z, accuracy: 0.0001)
    }

    func testCollapseReachesTheFloor() {
        let pose = GhostPose(position: [0, 0.1, 0])
        var cloth = GhostCloth(pose: pose)
        cloth.settle(pose: pose, floor: 0, seconds: 1)
        cloth.collapse()
        for _ in 0..<75 { cloth.step(dt, pose: pose, floor: 0) }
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
