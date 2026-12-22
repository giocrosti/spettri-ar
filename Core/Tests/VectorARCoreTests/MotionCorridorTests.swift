import XCTest
import VectorARCore

final class MotionCorridorTests: XCTestCase {
    func testSweepLifetimeTurnAndMeshChange() {
        var corridor = MotionCorridor()
        var queries = 0
        func check(_ step: Int, _ point: SIMD3<Float>, _ revision: UInt64 = 0) {
            let blocked = corridor.blocked(from: .zero, to: point, radius: 0.2, step: step, geometry: revision) { _, _, _ in
                queries += 1
                return false
            }
            XCTAssertFalse(blocked)
        }
        for i in 0..<6 { check(i, [0.02,0,0]) }
        XCTAssertEqual(queries, 1)
        check(6, [0.02,0,0])
        check(7, [0,0.06,0])
        check(8, [0,0.06,0], 1)
        XCTAssertEqual(queries, 4)
    }

    func testNearWallChecksEveryStep() {
        var corridor = MotionCorridor()
        var queries = 0
        for i in 0..<6 {
            XCTAssertTrue(corridor.blocked(from: .zero, to: [0,0,0.01], radius: 0.2, step: i, geometry: 0) { _, _, _ in
                queries += 1
                return true
            })
        }
        XCTAssertEqual(queries, 7)
    }
}
