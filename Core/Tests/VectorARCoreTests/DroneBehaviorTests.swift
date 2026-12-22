import XCTest
import VectorARCore

final class DroneBehaviorTests: XCTestCase {
    func testSpawnPatrolSearchAndReposition() {
        var drone = DroneBehavior()
        func tick(_ dt: Float = 0.1, spawned: Bool = true, seesPlayer: Bool = false,
                  distance: Float = 2, hasPath: Bool = true) -> DroneDecision {
            drone.update(deltaTime: dt, spawned: spawned, health: 1, lineOfSight: seesPlayer,
                         distanceToPlayer: distance, hasPath: hasPath, wasHit: false, trackingSafe: true)
        }
        XCTAssertEqual(tick(spawned: false).state, .spawn)
        XCTAssertTrue(tick().wantsPath)
        XCTAssertEqual(drone.state, .patrol)
        XCTAssertFalse(tick().wantsPath)
        XCTAssertTrue(tick(hasPath: false).wantsPath)
        XCTAssertEqual(tick(seesPlayer: true, distance: 5).state, .reposition)
        XCTAssertEqual(tick(seesPlayer: true).state, .engage)
        XCTAssertEqual(tick().state, .search)
        XCTAssertEqual(tick(3).state, .patrol)
    }

    func testEngagementCooldownReloadAndTrackingPause() {
        var drone = DroneBehavior()
        func tick(_ dt: Float = 0.1, safe: Bool = true) -> DroneDecision {
            drone.update(deltaTime: dt, spawned: true, health: 1, lineOfSight: true,
                         distanceToPlayer: 2, hasPath: true, wasHit: false, trackingSafe: safe)
        }
        XCTAssertEqual(tick().state, .patrol)
        let engagement = tick()
        XCTAssertTrue(engagement.wantsFire)
        XCTAssertGreaterThan(engagement.speed, 0.65)
        XCTAssertEqual(drone.state, .engage)
        XCTAssertFalse(tick().wantsFire)
        let paused = tick(4, safe: false)
        XCTAssertFalse(paused.wantsFire)
        XCTAssertFalse(paused.wantsPath)
        XCTAssertEqual(paused.speed, 0)
        XCTAssertFalse(tick().wantsFire)
        XCTAssertTrue(tick(0.8).wantsFire)
        XCTAssertTrue(tick(0.8).wantsFire)
        let reload = tick()
        XCTAssertEqual(reload.state, .reload)
        XCTAssertFalse(reload.wantsFire)
        XCTAssertGreaterThan(reload.speed, 0)
        XCTAssertEqual(tick(3, safe: false).state, .reload)
        XCTAssertEqual(tick(0.7).state, .reload)
        XCTAssertEqual(tick(0.6).state, .reposition)
        XCTAssertTrue(tick().wantsFire)
    }

    func testHitEvadeLowHealthAndDestruction() {
        var drone = DroneBehavior()
        func tick(_ dt: Float = 0.1, health: Float = 1, hit: Bool = false,
                  seesPlayer: Bool = false, safe: Bool = true) -> DroneDecision {
            drone.update(deltaTime: dt, spawned: true, health: health, lineOfSight: seesPlayer,
                         distanceToPlayer: 2, hasPath: false, wasHit: hit, trackingSafe: safe)
        }
        XCTAssertEqual(tick().state, .patrol)
        let damaged = tick(health: 0.8, hit: true)
        XCTAssertEqual(damaged.state, .damaged)
        XCTAssertFalse(damaged.wantsFire)
        XCTAssertGreaterThan(damaged.speed, 0)
        let evade = tick(0.3, health: 0.8)
        XCTAssertEqual(evade.state, .evade)
        XCTAssertTrue(evade.wantsPath)
        XCTAssertEqual(tick(1.1, health: 0.8).state, .reposition)
        XCTAssertEqual(tick(health: 0.3, seesPlayer: true).state, .evade)
        let destroyed = tick(health: 0, safe: false)
        XCTAssertEqual(destroyed.state, .destroyed)
        XCTAssertEqual(destroyed.speed, 0)
        XCTAssertFalse(destroyed.wantsPath)
        XCTAssertFalse(destroyed.wantsFire)
        XCTAssertEqual(tick().state, .destroyed)
    }
}
