import XCTest
import VectorARCore

final class ArenaSafetyTests: XCTestCase {
    func testQuickPlayNeedsLocalDepthButNoRoomSurvey() {
        XCTAssertTrue(ArenaSafety.localSpaceReady(freshGeometry: true, recentDepth: true, freeCells: 1))
        XCTAssertFalse(ArenaSafety.localSpaceReady(freshGeometry: false, recentDepth: true, freeCells: 10))
        XCTAssertFalse(ArenaSafety.localSpaceReady(freshGeometry: true, recentDepth: false, freeCells: 10))
        XCTAssertFalse(ArenaSafety.localSpaceReady(freshGeometry: true, recentDepth: true, freeCells: 0))
    }

    func test07TrackingLossForcesActiveMatchToPause() {
        let safe = ArenaSafety(trackingNormal: true, scanReady: true, nearBoundary: false)
        let lost = ArenaSafety(trackingNormal: false, scanReady: true, nearBoundary: false)
        XCTAssertTrue(safe.allowsPlay)
        XCTAssertFalse(safe.requiresPause(matchActive: true, alreadyPaused: false))
        XCTAssertFalse(lost.allowsPlay)
        XCTAssertTrue(lost.requiresPause(matchActive: true, alreadyPaused: false))
        XCTAssertFalse(lost.requiresPause(matchActive: true, alreadyPaused: true))
    }

    func testIncompleteScanAndArenaBoundaryBlockPlay() {
        let incomplete = ArenaSafety(trackingNormal: true, scanReady: false, nearBoundary: false)
        let boundary = ArenaSafety(trackingNormal: true, scanReady: true, nearBoundary: true)
        XCTAssertFalse(incomplete.allowsPlay)
        XCTAssertFalse(boundary.allowsPlay)
        XCTAssertTrue(boundary.requiresPause(matchActive: true, alreadyPaused: false))
        XCTAssertFalse(boundary.requiresPause(matchActive: false, alreadyPaused: false))
    }
}
