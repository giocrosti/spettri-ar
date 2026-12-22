import XCTest
@testable import VectorARCore

final class DamageFeedbackTests: XCTestCase {
    func testSplitShieldHullAndDelayedTrail() throws {
        var match = MatchRules(configuration: MatchConfiguration(mode: .timeAttack))
        _ = match.spawnDrone()
        let before = try XCTUnwrap(match.spawnDrone())
        var after = before
        after.shield = 0
        after.health -= 5
        let hit = DamageFeedback(before: before, after: after, tuning: .init())
        XCTAssertEqual(hit.shieldDamage, Int(before.shield))
        XCTAssertEqual(hit.hullDamage, 5)
        XCTAssertTrue(hit.brokeShield)
        XCTAssertEqual(hit.trail(age: 0.4, delay: 0.4), 1)
        XCTAssertEqual(hit.trail(age: 0.8, delay: 0.4), hit.hull, accuracy: 0.001)
        XCTAssertTrue(DamageFeedback(before: after, after: nil, tuning: .init()).critical)
    }

    func testHitMotionRequiresCommitAndStopsAfterImpulse() throws {
        var drone = DroneSteering(kind: .scout, id: 1, position: .zero)
        drone.queueHit(direction: [0,0,-1], distance: 0.1, duration: 0.3)
        _ = drone.hitStep(deltaTime: 0.1)
        XCTAssertEqual(drone.position, .zero)
        let next = try XCTUnwrap(drone.hitStep(deltaTime: 0.3))
        drone.commit(to: next, deltaTime: 0.3)
        XCTAssertEqual(drone.position.z, -0.06667, accuracy: 0.001)
        XCTAssertNil(drone.hitStep(deltaTime: 0.1))
    }
}
