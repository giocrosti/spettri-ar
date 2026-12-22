import XCTest
import simd
import VectorARCore

final class DroneSteeringTests: XCTestCase {
    func testLosingSightRequestsOneFlankWithoutTeleporting() {
        var drone = DroneSteering(kind: .scout, id: 2, position: [0, 0, -3])
        _ = step(&drone, move: false)
        let previous = drone.slot
        for tick in 0..<10 {
            let plan = drone.plan(deltaTime: 0.05, player: .zero, floorHeight: -1, occupiedSlots: [],
                                  aimedAt: false, wasHit: false, difficulty: .normal, lineOfSight: false)
            XCTAssertEqual(plan.slotChanged, tick == 0)
            XCTAssertNotEqual(drone.slot, previous)
            XCTAssertEqual(drone.position, [0, 0, -3])
        }
    }

    func testMinimumPlayerDistanceAndRetreat() throws {
        for kind in DroneKind.allCases {
            var drone = DroneSteering(kind: kind, id: 0, position: [1,0,0])
            XCTAssertFalse(drone.keepsDistance(to: [-2,0,0], player: .zero))
            XCTAssertTrue(drone.keepsDistance(to: [1,0,1], player: .zero))
            let retreat = try XCTUnwrap(drone.retreat(from: [0.2,0,0], dt: 1.0 / 60))
            XCTAssertGreaterThan(retreat.x, 1)
            drone.orbitLimit = 0.7
            let goal = step(&drone, move: false).goal
            XCTAssertEqual(simd_length(SIMD2(goal.x,goal.z)), 1, accuracy: 0.001)
        }
        XCTAssertEqual(DroneSteering.attackDelay(at: 1.99), 1.5)
        XCTAssertEqual(DroneSteering.attackDelay(at: 2), 0)
    }

    func testForwardSpawnAndSlots() {
        var tuning = GameplayTuning()
        tuning.spawnMinimum = 2
        tuning.spawnMaximum = 5 // previously saved maximum is clamped to four metres
        let points = DroneSteering.spawnCandidates(player: .zero, forward: [0,0,-1], floorHeight: -1, seed: 1, tuning: tuning)
        XCTAssertFalse(points.isEmpty)
        XCTAssertTrue(points.allSatisfy { (1.999...4.001).contains(simd_length($0)) })
        let first = simd_normalize(points[0])
        XCTAssertGreaterThan(simd_dot(first, SIMD3<Float>(0, 0, -1)), 0.95)
        XCTAssertTrue(points.allSatisfy { $0.z < 0 })
        XCTAssertTrue(points.contains { $0.x > 0 } && points.contains { $0.x < 0 })
        XCTAssertTrue(points.contains { simd_length($0) == 2 })
        XCTAssertTrue(points.contains { simd_length($0) == 4 })
        var used = Set<Int>()
        for (id, kind) in DroneKind.allCases.enumerated() {
            var drone = DroneSteering(kind: kind, id: id, position: [0,0,-4])
            let intent = drone.plan(deltaTime: 1 / 60, player: .zero, floorHeight: -1,
                                    occupiedSlots: used, aimedAt: false, wasHit: false, difficulty: .normal)
            XCTAssertTrue(used.insert(drone.slot ?? -1).inserted)
            XCTAssertTrue((-0.7...0.5).contains(intent.goal.y))
        }
    }

    func testSteeringLimitsAndRecovery() {
        var drone = DroneSteering(kind: .scout, id: 1, position: [0,0,-6])
        let first = drone.proposedPosition(towards: [3,0,-6], deltaTime: 1 / 60)
        XCTAssertLessThanOrEqual(simd_length(first - drone.position), 3.01 / 3600)
        var recovery = false
        for _ in 0..<110 {
            let plan = drone.plan(deltaTime: 1 / 60, player: .zero, floorHeight: nil,
                                  occupiedSlots: [], aimedAt: false, wasHit: false, difficulty: .normal)
            if plan.recovering { recovery = true }
        }
        XCTAssertTrue(recovery)
        drone.teleport(to: .zero)
        XCTAssertEqual(drone.position, [0,0,-6])
    }

    func testConfiguredMotionLimits() {
        var tuning = GameplayTuning()
        tuning.scoutSpeed = 1.4
        tuning.scoutAcceleration = 2.4
        tuning.scoutOrbit = 3.2
        let drone = DroneSteering(kind: .scout, id: 1, position: [0, 0, -6], tuning: tuning)
        XCTAssertEqual(drone.maximumSpeed, 1.4)
        XCTAssertEqual(drone.maximumAcceleration, 2.4)
        for kind in DroneKind.allCases {
            let drone = DroneSteering(kind: kind, id: 1, position: .zero)
            switch kind {
            case .scout: XCTAssertEqual(drone.maximumSpeed, 1.2)
            case .sentinel: XCTAssertEqual(drone.maximumSpeed, 0.8)
            case .titan: XCTAssertEqual(drone.maximumSpeed, 0.5)
            case .phantom: XCTAssertEqual(drone.maximumSpeed, 1)
            }
        }
    }

    func testDodgeRequiresTwoHitsAndWaitsForConfiguredDelay() {
        var tuning = GameplayTuning()
        tuning.scoutDodge = 1
        tuning.doubleHitWindow = 1.5
        tuning.dodgeDelay = 0.2
        tuning.dodgeMinimum = 0.4
        tuning.dodgeMaximum = 0.4
        var drone = DroneSteering(kind: .scout, id: 2, position: [0, 0, -8], tuning: tuning)
        for _ in 0..<18 {
            _ = step(&drone, aimedAt: true)
            XCTAssertFalse(drone.isDodging)
        }
        _ = step(&drone, wasHit: true)
        XCTAssertFalse(drone.isHolding)
        XCTAssertFalse(drone.isDodging)
        _ = step(&drone, wasHit: true)
        XCTAssertTrue(drone.isHolding)
        XCTAssertFalse(drone.isDodging)
        let start = drone.position
        for _ in 0..<3 {
            _ = step(&drone)
            XCTAssertEqual(drone.position, start)
            XCTAssertFalse(drone.isDodging)
        }
        var dodge: DroneTacticalIntent?
        for _ in 0..<3 {
            let intent = step(&drone, move: false)
            if drone.isDodging { dodge = intent; break }
        }
        XCTAssertNotNil(dodge)
        if let dodge { XCTAssertEqual(simd_distance(start, dodge.goal), 0.4, accuracy: 0.001) }
    }

    func testExpiredHitPairAndZeroProbabilityNeverDodge() {
        var tuning = GameplayTuning()
        tuning.scoutDodge = 1
        tuning.doubleHitWindow = 0.5
        var drone = DroneSteering(kind: .scout, id: 5, position: [0, 0, -8], tuning: tuning)
        _ = step(&drone, wasHit: true)
        for _ in 0..<12 { _ = step(&drone) }
        _ = step(&drone, wasHit: true)
        for _ in 0..<10 {
            _ = step(&drone)
            XCTAssertFalse(drone.isDodging)
        }
        var titan = DroneSteering(kind: .titan, id: 3, position: [0, 0, -6])
        for _ in 0..<20 {
            _ = step(&titan, wasHit: true)
            XCTAssertFalse(titan.isDodging)
        }
    }

    func testDodgeCooldownDoesNotQueueAdditionalHits() {
        var tuning = GameplayTuning()
        tuning.scoutDodge = 1
        tuning.dodgeCooldown = 4
        var drone = DroneSteering(kind: .scout, id: 8, position: [0, 0, -8], tuning: tuning)
        _ = step(&drone, wasHit: true)
        _ = step(&drone, wasHit: true)
        for _ in 0..<8 { _ = step(&drone) }
        XCTAssertTrue(drone.isDodging)
        // Continue reporting hits during the cooldown. The dodge that is already
        // active must finish, and these hits must not schedule another one.
        for _ in 0..<35 { _ = step(&drone, wasHit: true) }
        XCTAssertFalse(drone.isDodging)
        for _ in 0..<20 {
            _ = step(&drone, wasHit: true)
            XCTAssertFalse(drone.isDodging)
        }
    }

    func testChargingAndPostAttackRestHoldPositionForAllKinds() {
        for kind in DroneKind.allCases {
            var tuning = GameplayTuning()
            tuning.attackRest = 0.4
            var drone = DroneSteering(kind: kind, id: 1, position: [0, 0, -8], tuning: tuning)
            _ = step(&drone)
            let start = drone.position
            for _ in 0..<40 {
                let intent = step(&drone, attacking: true)
                XCTAssertTrue(drone.isHolding)
                XCTAssertEqual(intent.goal, start)
                XCTAssertEqual(drone.position, start)
                XCTAssertFalse(intent.recovering)
            }
            for _ in 0..<7 {
                _ = step(&drone)
                XCTAssertTrue(drone.isHolding)
                XCTAssertEqual(drone.position, start)
            }
            for _ in 0..<4 { _ = step(&drone) }
            XCTAssertFalse(drone.isHolding)
            XCTAssertNotEqual(drone.position, start)
        }
    }

    func testArrivalHoversForSelectedDuration() {
        var tuning = GameplayTuning()
        tuning.hoverMinimum = 1.5
        tuning.hoverMaximum = 1.5
        var drone = DroneSteering(kind: .scout, id: 0, position: [3, 0.14, 0], tuning: tuning)
        let start = drone.position
        for _ in 0..<28 {
            let intent = step(&drone)
            XCTAssertTrue(drone.isHolding)
            XCTAssertEqual(drone.position, start)
            XCTAssertFalse(intent.recovering)
        }
        for _ in 0..<5 { _ = step(&drone) }
        XCTAssertFalse(drone.isHolding)
    }

    @discardableResult
    private func step(_ drone: inout DroneSteering, aimedAt: Bool = false, wasHit: Bool = false,
                      attacking: Bool = false, move: Bool = true) -> DroneTacticalIntent {
        let intent = drone.plan(deltaTime: 0.05, player: .zero, floorHeight: -1,
            occupiedSlots: [], aimedAt: aimedAt, wasHit: wasHit, difficulty: .normal, attacking: attacking)
        if move {
            let proposed = drone.proposedPosition(towards: intent.goal, deltaTime: 0.05)
            drone.commit(to: proposed, deltaTime: 0.05)
        }
        return intent
    }
}
