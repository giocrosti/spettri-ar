import XCTest
import VectorARCore

final class SimulationClockTests: XCTestCase {
    func testFrameRateAndRecovery() {
        var clock = SimulationClock()
        XCTAssertEqual(clock.advance(seconds: 1.0 / 120, tracking: true), 0)
        XCTAssertEqual(clock.advance(seconds: 1.0 / 120, tracking: true), 1)
        XCTAssertEqual(clock.advance(seconds: 1, tracking: true), 2)
        XCTAssertEqual(clock.advance(seconds: 2.1, tracking: false), 0)
        XCTAssertGreaterThan(clock.lostTime, 2)
        XCTAssertEqual(clock.advance(seconds: 1.0 / 30, tracking: true), 2)
        XCTAssertEqual(clock.lostTime, 0)
    }
}
