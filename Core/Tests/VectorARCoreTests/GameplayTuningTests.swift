import Foundation
import XCTest
@testable import VectorARCore

final class GameplayTuningTests: XCTestCase {
    func testDefaultsAndWeaponSpecificSettings() {
        var tuning = GameplayTuning()
        XCTAssertEqual(tuning.validated(), tuning)
        XCTAssertEqual(tuning.weapon(.lx1), WeaponTuning(damage: 24, shotsPerSecond: 4, magazineCapacity: 20))
        XCTAssertEqual(tuning.weapon(.smg9).magazineCapacity, 30)
        XCTAssertEqual(tuning.weapon(.lxc).damage, 90)
        XCTAssertEqual(tuning.weapon(.ak762).damage, 24)
        tuning.setWeapon(WeaponTuning(damage: 30, shotsPerSecond: 8, magazineCapacity: 12), for: .lx1)
        XCTAssertEqual(tuning.weapon(.lx1).damage, 30)
        XCTAssertEqual(tuning.weapon(.smg9), GameplayTuning().weapon(.smg9))
    }

    func testLegacyControlsAndHitboxLimits() throws {
        var settings = GameplayTuning()
        settings.hitboxScale = 9
        XCTAssertEqual(settings.hitboxScale, 1.8)
        settings.meshTolerance = -1
        XCTAssertEqual(settings.meshTolerance, 0)
        let encoded = try JSONEncoder().encode(GameplayTuning())
        let old = try JSONDecoder().decode(GameplayTuning.self, from: encoded)
        XCTAssertEqual(old.hitboxScale, 1.35)
        XCTAssertEqual(old.meshTolerance, 0.20)
        XCTAssertEqual(old.aimAssistDegrees, 6)
        for key in TuningControl.allCases {
            XCTAssertTrue(key.spec.range.contains(key.spec.initial))
        }
    }

    func testFlightSpeedProgressionAndCap() {
        let tuning = GameplayTuning()
        XCTAssertEqual(tuning.flightMultiplier(difficulty: .easy, wave: 1), 0.8)
        XCTAssertEqual(tuning.flightMultiplier(difficulty: .normal, wave: 2), 1.03, accuracy: 0.001)
        XCTAssertEqual(tuning.flightMultiplier(difficulty: .hard, wave: 1), 1.1)
        XCTAssertEqual(tuning.flightMultiplier(difficulty: .expert, wave: 100), 1.74, accuracy: 0.001)
    }

    func testJSONRoundTrip() throws {
        var tuning = GameplayTuning()
        tuning.droneSpeedMultiplier = 1.5
        tuning.aimAssistDegrees = 0
        tuning.setWeapon(WeaponTuning(damage: 13, shotsPerSecond: 13, magazineCapacity: 55), for: .smg9)
        let decoded = try JSONDecoder().decode(GameplayTuning.self, from: JSONEncoder().encode(tuning))
        XCTAssertEqual(decoded.validated(), tuning)
    }

    func testValidationClampsAndRestoresNonFiniteFields() {
        var tuning = GameplayTuning()
        tuning.droneSpeedMultiplier = -.infinity
        tuning.droneAccelerationMultiplier = -2
        tuning.enemyFireRateMultiplier = 20
        tuning.enemyProjectileSpeedMultiplier = .nan
        tuning.enemyAimErrorDegrees = -3
        tuning.aimAssistDegrees = 30
        tuning.maxActiveDrones = 2
        tuning.maxSimultaneousAttackers = 8
        tuning.setWeapon(WeaponTuning(damage: .nan, shotsPerSecond: 0, magazineCapacity: 0), for: .lx1)
        let result = tuning.validated()
        XCTAssertEqual(result.droneSpeedMultiplier, 1)
        XCTAssertEqual(result.droneAccelerationMultiplier, GameplayTuning.movementMultiplierRange.lowerBound)
        XCTAssertEqual(result.enemyFireRateMultiplier, GameplayTuning.enemyFireRateRange.upperBound)
        XCTAssertEqual(result.enemyProjectileSpeedMultiplier, 1)
        XCTAssertEqual(result.enemyAimErrorDegrees, 0)
        XCTAssertEqual(result.aimAssistDegrees, GameplayTuning.aimAssistRange.upperBound)
        XCTAssertEqual(result.maxSimultaneousAttackers, 2)
        XCTAssertEqual(result.weapon(.lx1).damage, 24)
        XCTAssertEqual(result.weapon(.lx1).shotsPerSecond, WeaponTuning.fireRateRange.lowerBound)
        XCTAssertEqual(result.weapon(.lx1).magazineCapacity, 1)
        XCTAssertEqual(result.validated(), result)
        tuning.maxActiveDrones = 99
        XCTAssertEqual(tuning.validated().maxActiveDrones, GameplayTuning.activeDronesRange.upperBound)
    }
}
