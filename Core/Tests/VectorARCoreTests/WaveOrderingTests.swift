import XCTest
@testable import VectorARCore

final class WaveOrderingTests: XCTestCase {
    func testSurvivalDefersLargerDroneAndPreservesOrderAndQuota() throws {
        var match = MatchRules(configuration: MatchConfiguration(mode: .survival))
        try advance(to: 2, match: &match)
        XCTAssertEqual(match.entryKinds, [.scout])
        XCTAssertNil(match.spawnDrone(preferred: .sentinel))
        try eliminate(XCTUnwrap(match.spawnDrone()), in: &match)

        XCTAssertEqual(match.nextDroneKind, .sentinel)
        XCTAssertEqual(match.entryKinds, [.sentinel, .scout])
        XCTAssertNil(match.spawnDrone(preferred: .titan))
        let scout = try XCTUnwrap(match.spawnDrone(preferred: .scout))
        XCTAssertEqual(scout.kind, .scout)
        try eliminate(scout, in: &match)
        XCTAssertEqual(match.entryKinds, [.sentinel])

        for _ in 0..<2 {
            let sentinel = try XCTUnwrap(match.spawnDrone())
            XCTAssertEqual(sentinel.kind, .sentinel)
            try eliminate(sentinel, in: &match)
        }
        XCTAssertEqual(match.wave, 3)
        XCTAssertEqual(match.stats.kills, 7)
        XCTAssertEqual(match.entryKinds, [])
        XCTAssertNil(match.spawnDrone(preferred: .scout))
    }

    func testReorderedReplacementsKeepTheirIdentityAndVitals() throws {
        var match = MatchRules(configuration: MatchConfiguration(mode: .survival))
        try advance(to: 4, match: &match)
        try eliminate(XCTUnwrap(match.spawnDrone()), in: &match)
        try eliminate(XCTUnwrap(match.spawnDrone()), in: &match)
        let titan = try XCTUnwrap(match.spawnDrone())
        let phantom = try XCTUnwrap(match.spawnDrone())
        XCTAssertEqual(titan.kind, .titan)
        XCTAssertEqual(phantom.kind, .phantom)
        match.update(deltaTime: 5)
        XCTAssertTrue(match.fire())
        XCTAssertEqual(match.resolveShot(.hit, impacts: [
            ShotImpact(targetID: titan.id, damage: titan.shield / match.spec.shieldMultiplier + 2, distance: 1),
            ShotImpact(targetID: phantom.id, damage: 1, distance: 1)
        ]), .hit)
        let damagedTitan = try XCTUnwrap(match.drone(id: titan.id))
        let damagedPhantom = try XCTUnwrap(match.drone(id: phantom.id))
        XCTAssertLessThan(damagedTitan.health, titan.health)
        XCTAssertLessThan(damagedPhantom.shield, phantom.shield)
        match.discardDrone(id: phantom.id)
        match.discardDrone(id: titan.id)

        XCTAssertEqual(match.entryKinds, [.titan, .phantom, .scout, .sentinel])
        XCTAssertEqual(match.spawnDrone(preferred: .phantom), damagedPhantom)
        XCTAssertEqual(match.entryKinds, [.titan, .scout, .sentinel])
        let scout = try XCTUnwrap(match.spawnDrone(preferred: .scout))
        XCTAssertEqual(scout.kind, .scout)
        XCTAssertGreaterThan(scout.id, phantom.id)
        XCTAssertEqual(match.spawnDrone(), damagedTitan)
        try eliminate(damagedTitan, in: &match)
        try eliminate(damagedPhantom, in: &match)
        try eliminate(scout, in: &match)
        let sentinel = try XCTUnwrap(match.spawnDrone())
        XCTAssertEqual(sentinel.kind, .sentinel)
        try eliminate(sentinel, in: &match)
        XCTAssertEqual(match.wave, 5)
        XCTAssertEqual(match.stats.kills, 18)
    }

    func testBossRemainsFinalNewDroneAfterReordering() throws {
        var match = MatchRules(configuration: MatchConfiguration(mode: .survival))
        try advance(to: 5, match: &match)
        var order: [DroneKind] = []
        for _ in 0..<6 {
            let preferred = try XCTUnwrap(match.entryKinds.last)
            let drone = try XCTUnwrap(match.spawnDrone(preferred: preferred))
            XCTAssertFalse(drone.isBoss)
            order.append(drone.kind)
            try eliminate(drone, in: &match)
        }
        XCTAssertEqual(order, [.scout, .scout, .phantom, .sentinel, .sentinel, .titan])
        XCTAssertEqual(match.entryKinds, [.titan])
        XCTAssertNil(match.spawnDrone(preferred: .scout))
        let boss = try XCTUnwrap(match.spawnDrone())
        XCTAssertTrue(boss.isBoss)
        match.discardDrone(id: boss.id)
        XCTAssertEqual(match.spawnDrone(preferred: .titan), boss)
        try eliminate(boss, in: &match)
        XCTAssertEqual(match.wave, 6)
        XCTAssertEqual(match.stats.kills, 25)
    }

    func testCapacityAndOtherModesExposeOnlyUsualNextKind() throws {
        var survival = MatchRules(configuration: MatchConfiguration(mode: .survival))
        XCTAssertNotNil(survival.spawnDrone())
        XCTAssertNotNil(survival.spawnDrone())
        XCTAssertEqual(survival.entryKinds, [])
        XCTAssertNil(survival.spawnDrone(preferred: .scout))

        var training = MatchRules()
        training.trainingDrone = .titan
        XCTAssertEqual(training.entryKinds, [.titan])
        XCTAssertNil(training.spawnDrone(preferred: .scout))
        XCTAssertEqual(training.spawnDrone()?.kind, .titan)
        training.finish()
        XCTAssertEqual(training.entryKinds, [])

        var timeAttack = MatchRules(configuration: MatchConfiguration(mode: .timeAttack))
        XCTAssertEqual(timeAttack.spawnDrone()?.kind, .scout)
        XCTAssertEqual(timeAttack.entryKinds, [.sentinel])
        XCTAssertNil(timeAttack.spawnDrone(preferred: .scout))
        XCTAssertEqual(timeAttack.spawnDrone(preferred: .sentinel)?.kind, .sentinel)
    }

    private func advance(to wave: Int, match: inout MatchRules) throws {
        while match.wave < wave {
            let count = min(24, match.wave + 2)
            for _ in 0..<count {
                try eliminate(XCTUnwrap(match.spawnDrone()), in: &match)
            }
            match.update(deltaTime: 4.5)
        }
        match.update(deltaTime: 5)
    }

    private func eliminate(_ drone: MatchDrone, in match: inout MatchRules) throws {
        match.update(deltaTime: 5)
        XCTAssertTrue(match.fire())
        XCTAssertEqual(match.resolveShot(.hit, impacts: [
            ShotImpact(targetID: drone.id, damage: 10_000, distance: 1)
        ]), .destroyed)
    }
}
