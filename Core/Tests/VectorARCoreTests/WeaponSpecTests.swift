import Foundation
import XCTest
@testable import VectorARCore

final class WeaponSpecTests: XCTestCase {
    func testMigrationOfPreferencesHistoryAndTuning0123() throws {
        let mapping: [String: WeaponKind] = ["pulse": .lx1, "flux": .smg9, "nova": .lxc, "arc": .ak762]
        var legacy: [String: WeaponTuning] = [:]
        for (index, key) in mapping.keys.sorted().enumerated() {
            legacy[key] = .init(damage: Float(27 + index), shotsPerSecond: 4, magazineCapacity: 16)
        }
        let encoder = JSONEncoder()
        let decoder = JSONDecoder()
        let tuning = try decoder.decode(GameplayTuning.self, from: encoder.encode(legacy)).validated()
        for (name, kind) in mapping {
            XCTAssertEqual(WeaponKind.saved(name), kind)
            XCTAssertEqual(tuning.weapon(kind), legacy[name])
            let result = MatchRules(configuration: .init(weapon: kind)).result
            let history = String(decoding: try encoder.encode([result]), as: UTF8.self)
                .replacingOccurrences(of: "\"\(kind.rawValue)\"", with: "\"\(name)\"")
            XCTAssertEqual(try decoder.decode([MatchResult].self, from: Data(history.utf8)), [result])
        }
        XCTAssertEqual(try decoder.decode(GameplayTuning.self, from: encoder.encode(tuning)), tuning)
        XCTAssertEqual(tuning.spec(.p9), WeaponKind.p9.configuration)
    }

    func testChamberAndManualEmptyReload() {
        var match = MatchRules(configuration: .init(weapon: .p9))
        match.automaticReload = false
        XCTAssertTrue(match.fire())
        match.resolveShot(.miss)
        match.reload()
        XCTAssertEqual(match.reloadRemaining, 1.4)
        match.update(deltaTime: 1.4)
        XCTAssertEqual(match.ammoRemaining, 18)
        for _ in 0..<18 {
            XCTAssertTrue(match.fire())
            match.resolveShot(.miss)
            match.update(deltaTime: 0.21)
        }
        XCTAssertFalse(match.fire())
        XCTAssertEqual(match.reloadRemaining, 0)
        match.reload()
        XCTAssertEqual(match.reloadRemaining, 1.9)
        match.update(deltaTime: 1.9)
        XCTAssertEqual(match.ammoRemaining, 17)
    }

    func testBurstAndSpareKeepIndependentMagazines() {
        var match = MatchRules(configuration: .init(weapon: .ar556))
        match.equipSpare(.m45)
        match.toggleBurst()
        for remaining in [2, 1, 0] {
            XCTAssertTrue(match.fire())
            match.resolveShot(.miss)
            XCTAssertEqual(match.burstRemaining, remaining)
            match.update(deltaTime: 0.1)
        }
        match.switchWeapon()
        XCTAssertFalse(match.canFire)
        match.update(deltaTime: 0.6)
        XCTAssertEqual(match.configuration.weapon, .m45)
        XCTAssertEqual(match.ammoRemaining, 8)
        match.switchWeapon()
        match.update(deltaTime: 0.6)
        XCTAssertEqual(match.ammoRemaining, 27)
    }
}
