import XCTest
@testable import VectorARCore

final class PlayerCapsuleTests: XCTestCase {
    func testFastProjectileHitsCylinderAtFirstContact() throws {
        let fraction = try XCTUnwrap(PlayerCapsule.contactFraction(from: [-2, 0, 0], to: [2, 0, 0],
            projectileRadius: 0.03, playerFrom: .zero, playerTo: .zero))
        XCTAssertEqual(fraction, 0.4375, accuracy: 0.000001)
    }

    func testMovingPlayerIntersectsAtSharedTime() throws {
        let fraction = try XCTUnwrap(PlayerCapsule.contactFraction(from: [0, 0, -1], to: [0, 0, 1],
            projectileRadius: 0.03, playerFrom: [-1, 0, 0], playerTo: [1, 0, 0]))
        XCTAssertEqual(fraction, (1 - 0.25 / Float(2).squareRoot()) / 2, accuracy: 0.000001)
    }

    func testSphericalCapsAndImmediateContact() throws {
        let fraction = try XCTUnwrap(PlayerCapsule.contactFraction(from: [0, 1, 0], to: [0, 0, 0],
            projectileRadius: 0.03, playerFrom: .zero, playerTo: .zero))
        XCTAssertEqual(fraction, 0.57, accuracy: 0.000001)
        XCTAssertEqual(PlayerCapsule.contactFraction(from: [0, 0.30, 0], to: [1, 1, 1],
            projectileRadius: 0.03, playerFrom: .zero, playerTo: .zero), 0)
        XCTAssertNil(PlayerCapsule.contactFraction(from: [-1, 0.44, 0], to: [1, 0.44, 0],
            projectileRadius: 0.03, playerFrom: .zero, playerTo: .zero))
    }

    func testNearMissReportsTimeAndSurfaceDistance() throws {
        let approach = try XCTUnwrap(PlayerCapsule.closestApproach(from: [-1, 0, 0.5], to: [1, 0, 0.5],
            projectileRadius: 0.03, playerFrom: .zero, playerTo: .zero))
        XCTAssertEqual(approach.fraction, 0.5, accuracy: 0.000001)
        XCTAssertEqual(approach.clearance, 0.25, accuracy: 0.000001)
        XCTAssertNil(PlayerCapsule.contactFraction(from: [-1, 0, 0.5], to: [1, 0, 0.5],
            projectileRadius: 0.03, playerFrom: .zero, playerTo: .zero))
    }

    func testWallClippedSegmentCannotHitBeyondWall() {
        XCTAssertNil(PlayerCapsule.contactFraction(from: [-1, 0, 0], to: [-0.5, 0, 0],
            projectileRadius: 0.03, playerFrom: .zero, playerTo: .zero))
        XCTAssertNil(PlayerCapsule.contactFraction(from: [.nan, 0, 0], to: .zero,
            projectileRadius: 0.03, playerFrom: .zero, playerTo: .zero))
    }
}
