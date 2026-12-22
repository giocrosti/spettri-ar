import XCTest
import VectorARCore

final class CoverDepthTests: XCTestCase {
    let lens = CoverDepth(size: [100, 80], focal: [50, 50], principal: [50, 40])

    func testNativeImageProjectionAndObliqueRange() throws {
        XCTAssertEqual(lens.pixel([0, 0, -3]), [50, 40])
        XCTAssertEqual(lens.pixel([1, 1, -2]), [75, 15])
        XCTAssertNil(lens.pixel([0, 0, 1]))
        XCTAssertNil(lens.pixel([2, 0, -1]))
        let distance = lens.distance(along: [3, 0, -4]) { _, _ in 2 }
        XCTAssertEqual(try XCTUnwrap(distance), 2.5, accuracy: 0.001)
    }

    func testSparseInvalidAndNoisyDepth() {
        let axis = SIMD3<Float>(0, 0, -1)
        XCTAssertNil(lens.distance(along: axis) { x, _ in x == 50 ? .nan : 1 })
        XCTAssertNil(lens.distance(along: axis) { _, _ in nil })
        XCTAssertEqual(lens.distance(along: axis) { x,y in x == 50 && y == 40 ? 0.3 : 3 }, 3)
    }

    func testCoverWinsUntilBehindTarget() {
        XCTAssertEqual(CoverDepth.nearest(mesh: nil, depth: 1, length: 3), 1)
        XCTAssertEqual(CoverDepth.nearest(mesh: 1, depth: 2, length: 3), 1)
        XCTAssertEqual(CoverDepth.nearest(mesh: 2, depth: nil, length: 3), 2)
        XCTAssertNil(CoverDepth.nearest(mesh: 4, depth: 5, length: 3))
    }
}
