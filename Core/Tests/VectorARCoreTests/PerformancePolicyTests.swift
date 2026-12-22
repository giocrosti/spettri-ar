import Foundation
import XCTest
import VectorARCore

final class PerformancePolicyTests: XCTestCase {
    func testGraphicsProfilesPreservePreferencesAndExposeBudgets() throws {
        XCTAssertEqual(GraphicsProfile.allCases, [.batterySaver, .balanced, .high])
        XCTAssertEqual(GraphicsProfile.batterySaver.id, "batterySaver")
        let encoded = try JSONEncoder().encode(GraphicsProfile.high)
        XCTAssertEqual(try JSONDecoder().decode(GraphicsProfile.self, from: encoded), .high)

        let high = PerformanceTuning.effective(profile: .high, thermal: .nominal, lowPower: false)
        let balanced = PerformanceTuning.effective(profile: .balanced, thermal: .nominal, lowPower: false)
        let saver = PerformanceTuning.effective(profile: .batterySaver, thermal: .nominal, lowPower: false)
        assertReduced(balanced, comparedTo: high)
        assertReduced(saver, comparedTo: balanced)
        XCTAssertEqual(high.preferredFPS, 60)
        XCTAssertEqual(balanced.preferredFPS, 60)
        XCTAssertEqual(saver.preferredFPS, 30)
        XCTAssertEqual(balanced.maxActiveDrones, 4)
        XCTAssertLessThan(saver.maxActiveDrones, balanced.maxActiveDrones)
    }

    func testThermalAndLowPowerClampsNeverIncreaseWork() {
        let nominal = PerformanceTuning.effective(profile: .high, thermal: .nominal, lowPower: false)
        let fair = PerformanceTuning.effective(profile: .high, thermal: .fair, lowPower: false)
        let lowPower = PerformanceTuning.effective(profile: .high, thermal: .fair, lowPower: true)
        let serious = PerformanceTuning.effective(profile: .high, thermal: .serious, lowPower: false)
        let critical = PerformanceTuning.effective(profile: .high, thermal: .critical, lowPower: false)
        assertReduced(fair, comparedTo: nominal)
        assertReduced(lowPower, comparedTo: fair)
        assertReduced(serious, comparedTo: lowPower)
        assertReduced(critical, comparedTo: serious)
        XCTAssertEqual(critical.preferredFPS, 30)
        XCTAssertEqual(critical.particleLimit, 0)
        for profile in GraphicsProfile.allCases {
            XCTAssertEqual(PerformanceTuning.effective(profile: profile, thermal: .serious, lowPower: true), serious)
            XCTAssertEqual(PerformanceTuning.effective(profile: profile, thermal: .critical, lowPower: true), critical)
        }
        XCTAssertEqual(PerformanceTuning.effective(profile: .high, thermal: .nominal, lowPower: false), nominal)
    }

    private func assertReduced(_ reduced: PerformanceTuning, comparedTo previous: PerformanceTuning,
                               file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertGreaterThanOrEqual(reduced.scanInterval, previous.scanInterval, file: file, line: line)
        XCTAssertGreaterThanOrEqual(reduced.depthStep, previous.depthStep, file: file, line: line)
        XCTAssertGreaterThanOrEqual(reduced.meshInterval, previous.meshInterval, file: file, line: line)
        XCTAssertGreaterThanOrEqual(reduced.gameInterval, previous.gameInterval, file: file, line: line)
        XCTAssertGreaterThanOrEqual(reduced.debugInterval, previous.debugInterval, file: file, line: line)
        XCTAssertLessThanOrEqual(reduced.pathBudget, previous.pathBudget, file: file, line: line)
        XCTAssertLessThanOrEqual(reduced.maxActiveDrones, previous.maxActiveDrones, file: file, line: line)
        XCTAssertLessThanOrEqual(reduced.preferredFPS, previous.preferredFPS, file: file, line: line)
        XCTAssertLessThanOrEqual(reduced.particleLimit, previous.particleLimit, file: file, line: line)
    }
}
