import XCTest
@testable import VectorARCore

final class BalanceTests: XCTestCase {
    func testAllWeaponDronePairsAgainstActualDamage() throws {
        let expected: [WeaponKind: [Int]] = [.p9: [3,6,15,4], .smg9: [5,10,25,7], .ak762: [3,5,14,4]]
        let tuning = GameplayTuning()
        for weapon in WeaponKind.allCases {
            for (index, kind) in DroneKind.allCases.enumerated() {
                let label = "\(weapon.label) / \(kind.label)"
                var rules = MatchRules(configuration: .init(mode: .training, difficulty: .normal, weapon: weapon))
                rules.trainingDrone = kind
                let drone = try XCTUnwrap(rules.spawnDrone())
                XCTAssertEqual(drone.kind, kind)
                XCTAssertEqual(drone.health, kind.configuration.health)
                XCTAssertEqual(drone.shield, kind.configuration.shield)
                while rules.drone(id: drone.id) != nil && rules.stats.shots < 31 {
                    rules.update(deltaTime: 5)
                    if weapon == .lxc {
                        rules.beginCharge()
                        rules.update(deltaTime: rules.spec.chargeDuration)
                    }
                    guard rules.fire() else { return XCTFail(label) }
                    rules.resolveShot(.hit, targetID: drone.id, distance: 3)
                }
                let count = rules.stats.shots
                XCTAssertEqual(rules.stats.kills, 1, label)
                XCTAssertEqual(count, tuning.hitsToKill(kind, with: weapon), label)
                if let row = expected[weapon] { XCTAssertEqual(count, row[index], label) }
                let maximum = switch kind {
                case .scout: 6
                case .sentinel: 11
                case .phantom: 8
                case .titan: weapon == .pdw57 ? 30 : 29
                }
                XCTAssertTrue((1...maximum).contains(count), label)
            }
        }
    }

    func testTableReflectsShieldAndDamageTuning() {
        var tuning = GameplayTuning()
        tuning[.scoutShield] = 60
        XCTAssertEqual(tuning.hitsToKill(.scout, with: .p9), 6)
        tuning.adjust(.shieldMultiplier, value: 2, for: .p9)
        XCTAssertEqual(tuning.hitsToKill(.scout, with: .p9), 5)
    }
}
