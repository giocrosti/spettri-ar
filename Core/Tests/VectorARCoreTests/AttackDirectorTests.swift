import XCTest
import VectorARCore

final class AttackDirectorTests: XCTestCase {
    private typealias P = SIMD3<Float>
    private let dt: Float = 1 / 60

    private func drone(_ kind: DroneKind, id: Int = 1, position: P = P(0, 0, 4),
                       lineOfSight: Bool = true, visible: Bool = true, blinked: Bool = false) -> EnemyAttackInput {
        EnemyAttackInput(id: id, kind: kind, position: position, radius: kind.configuration.radius,
                         damage: kind.configuration.attackDamage, lineOfSight: lineOfSight,
                         visible: visible, blinked: blinked)
    }

    func testCoverInterruptsChargingAndBursts() {
        for kind in DroneKind.allCases {
            for duringBurst in [false, true] {
                var director = AttackDirector()
                var interrupted = false
                var recharged = false
                var resumed = false
                for tick in 0..<600 {
                    let covered = interrupted && tick < 300
                    let events = director.update(deltaTime: dt, playerPosition: .zero, playerVelocity: .zero,
                        drones: [drone(kind, lineOfSight: !covered)], difficulty: .normal, tuning: GameplayTuning())
                    for event in events {
                        switch event {
                        case .chargeStarted:
                            XCTAssertFalse(covered)
                            if tick >= 300 { recharged = true }
                            if !duringBurst { interrupted = true }
                        case .projectile:
                            XCTAssertFalse(covered)
                            if tick >= 300 { XCTAssertTrue(recharged); resumed = true }
                            interrupted = true
                        case .chargeEnded: break
                        }
                    }
                    if covered { XCTAssertFalse(director.isAttacking(1)) }
                }
                XCTAssertTrue(interrupted && resumed)
            }
        }
    }

    func testAttackBudgetAndDifficulty() {
        let tuning = GameplayTuning()
        XCTAssertEqual(AttackDirector.maximumAttackers(difficulty: .normal, tuning: tuning), 2)
        XCTAssertEqual(AttackDirector.maximumAttackers(difficulty: .hard, tuning: tuning), 3)
        XCTAssertEqual(AttackDirector.maximumAttackers(difficulty: .easy, tuning: tuning), 1)

        var director = AttackDirector()
        let drones = (1...4).map { drone(.scout, id: $0) }
        var maximum = 0
        for _ in 0..<600 {
            _ = director.update(deltaTime: dt, playerPosition: .zero, playerVelocity: .zero,
                                drones: drones, difficulty: .normal, tuning: tuning)
            let attackers = drones.filter { director.isAttacking($0.id) }.count
            XCTAssertLessThanOrEqual(attackers, 2)
            maximum = max(maximum, attackers)
        }
        XCTAssertEqual(maximum, 2)
    }

    func testScoutTelegraphPrecedesThreeShots() throws {
        var director = AttackDirector()
        let tuning = GameplayTuning()
        var charge: Float?
        var launches: [(Float, EnemyProjectileIntent)] = []
        for tick in 0..<210 {
            let events = director.update(deltaTime: dt, playerPosition: .zero, playerVelocity: .zero,
                                         drones: [drone(.scout)], difficulty: .normal, tuning: tuning)
            for event in events {
                switch event {
                case .chargeStarted(let id, let duration):
                    XCTAssertEqual(id, 1)
                    XCTAssertEqual(duration, 0.6, accuracy: 0.0001)
                    charge = Float(tick) * dt
                case .projectile(let projectile):
                    launches.append((Float(tick) * dt, projectile))
                case .chargeEnded:
                    break
                }
            }
        }
        XCTAssertEqual(launches.count, 3)
        let first = try XCTUnwrap(launches.first)
        XCTAssertEqual(first.0 - (try XCTUnwrap(charge)), 0.6, accuracy: dt)
        XCTAssertEqual(first.1.speed, 7)
        XCTAssertEqual(first.1.radius, 0.035, accuracy: 0.0001)
        let last = try XCTUnwrap(launches.last)
        XCTAssertEqual(last.0 - first.0, 0.32, accuracy: dt)
    }

    func testTitanFanAndSecondChargedShot() throws {
        var director = AttackDirector()
        var tuning = GameplayTuning()
        tuning.enemyAimErrorDegrees = 0
        var charges = 0
        var shots: [EnemyProjectileIntent] = []
        for _ in 0..<240 {
            let events = director.update(deltaTime: dt, playerPosition: .zero, playerVelocity: .zero,
                                         drones: [drone(.titan)], difficulty: .normal, tuning: tuning)
            for event in events {
                switch event {
                case .chargeStarted: charges += 1
                case .projectile(let shot): shots.append(shot)
                case .chargeEnded: break
                }
            }
        }
        XCTAssertEqual(charges, 2)
        XCTAssertEqual(shots.count, 6)
        XCTAssertTrue(shots.allSatisfy { $0.speed == 4 })
        let fan = Array(shots.prefix(5))
        guard fan.count == 5 else { return }
        XCTAssertLessThan(fan[0].direction.x, fan[4].direction.x)
        XCTAssertEqual(fan[2].direction.x, 0, accuracy: 0.0001)
        let charged = try XCTUnwrap(shots.last)
        XCTAssertGreaterThan(charged.radius, fan[2].radius)
        XCTAssertGreaterThan(charged.damage, fan[2].damage)
    }

    func testPhantomBlinkRequestsImmediateTelegraphAndLeadsMovingPlayer() throws {
        var director = AttackDirector()
        var tuning = GameplayTuning()
        tuning.enemyAimErrorDegrees = 0
        let first = director.update(deltaTime: dt, playerPosition: .zero, playerVelocity: P(2, 0, 0),
                                    drones: [drone(.phantom, blinked: true)], difficulty: .normal, tuning: tuning)
        XCTAssertEqual(first, [.chargeStarted(id: 1, duration: 0.6)])
        XCTAssertTrue(director.isCharging(1))
        var projectile: EnemyProjectileIntent?
        for _ in 0..<40 {
            let events = director.update(deltaTime: dt, playerPosition: .zero, playerVelocity: P(2, 0, 0),
                drones: [drone(.phantom)], difficulty: .normal, tuning: tuning)
            for case .projectile(let shot) in events { projectile = shot }
        }
        let shot = try XCTUnwrap(projectile)
        XCTAssertEqual(shot.speed, 8)
        XCTAssertGreaterThan(shot.direction.x, 0.10)
        XCTAssertLessThan(shot.direction.z, -0.9)
        XCTAssertFalse(director.isCharging(1))
    }

    func testLineOfSightStartsAttackAndDisappearingDroneReleasesSlot() {
        var director = AttackDirector()
        let tuning = GameplayTuning()
        for _ in 0..<180 {
            let events = director.update(deltaTime: dt, playerPosition: .zero, playerVelocity: .zero,
                drones: [drone(.sentinel, lineOfSight: false)], difficulty: .normal, tuning: tuning)
            XCTAssertTrue(events.isEmpty)
        }
        XCTAssertEqual(director.update(deltaTime: dt, playerPosition: .zero, playerVelocity: .zero,
            drones: [drone(.sentinel)], difficulty: .normal, tuning: tuning), [.chargeStarted(id: 1, duration: 0.6)])
        XCTAssertEqual(director.update(deltaTime: dt, playerPosition: .zero, playerVelocity: .zero,
            drones: [], difficulty: .normal, tuning: tuning), [.chargeEnded(id: 1)])
        XCTAssertFalse(director.isAttacking(1))
    }

    func testStationaryPlayerDamageBudgetForThreeNormalDrones() {
        var director = AttackDirector()
        let tuning = GameplayTuning()
        let drones = [drone(.scout, position: P(0, 0, 4)),
                      drone(.sentinel, id: 2, position: P(-4, 0, 0)),
                      drone(.phantom, id: 3, position: P(3, 0, -3))]
        var damage: Float = 0
        for _ in 0..<1800 {
            let events = director.update(deltaTime: dt, playerPosition: .zero, playerVelocity: .zero,
                                         drones: drones, difficulty: .normal, tuning: tuning)
            for case .projectile(let shot) in events {
                let end = shot.origin + shot.direction * shot.maxDistance
                if ProjectileCollision.intersectsPlayer(from: shot.origin, to: end, projectileRadius: shot.radius,
                    playerFrom: .zero, playerTo: .zero, playerRadius: 0.22) {
                    damage += shot.damage
                }
            }
        }
        XCTAssertGreaterThanOrEqual(damage, 40)
        XCTAssertLessThanOrEqual(damage, 60)
    }
}
