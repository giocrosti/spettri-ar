import XCTest
import VectorARCore

final class DroneEntryTests: XCTestCase {
    let point = SIMD3<Float>(0.05, 0.05, -2.95)

    func testUnknownAndThinObservedRayDoNotCertifySphere() {
        var grid = ScanOccupancyGrid(resolution: 0.1)
        XCTAssertFalse(DroneEntry.observed(camera: .zero, center: point, radius: 0.2, grid: grid))
        grid.observe(camera: .zero, surface: [0.05,0.05,-4])
        XCTAssertEqual(grid.state(at: point), .free)
        XCTAssertFalse(DroneEntry.observed(camera: .zero, center: point, radius: 0.2, grid: grid))
    }

    func testSecondRoomNeedsObservationAndWallStillVetoesFreeDestination() {
        var grid = ScanOccupancyGrid(resolution: 0.1)
        for x in -4...4 {
            for y in -4...4 {
                let column = point + SIMD3(Float(x) * 0.1, Float(y) * 0.1, 0)
                grid.observe(camera: column + [0,0,1], surface: column - [0,0,1])
            }
        }
        XCTAssertTrue(DroneEntry.observed(camera: .zero, center: point, radius: 0.33, grid: grid))
        var occupied = grid
        occupied.markOccupied(at: point + [0.2,0,0])
        XCTAssertFalse(DroneEntry.observed(camera: .zero, center: point, radius: 0.33, grid: occupied))
        grid.markOccupied(at: point * 0.5)
        XCTAssertFalse(DroneEntry.observed(camera: .zero, center: point, radius: 0.33, grid: grid))
        XCTAssertTrue(DroneEntry.observed(camera: point + [0,0,0.8], center: point, radius: 0.33, grid: grid))
    }

    func testFramingAndPartialCover() {
        XCTAssertTrue(DroneEntry.insideFrame([0.5,0.5], inset: 0.1))
        XCTAssertFalse(DroneEntry.insideFrame([0.95,0.5], inset: 0.1))
        XCTAssertFalse(DroneEntry.insideFrame([0.5,-0.1], inset: 0.1))
        XCTAssertFalse(DroneEntry.fits(center: point, radius: 0.3, right: [1,0,0], up: [0,1,0]) {
            $0.x < 0.3 || $0.y < 0.3
        })
        XCTAssertFalse(DroneEntry.depthConfirms(distance: 3, margin: 0, measured: nil))
        XCTAssertFalse(DroneEntry.depthConfirms(distance: 3, margin: 0.2, measured: 3.1))
        XCTAssertTrue(DroneEntry.depthConfirms(distance: 3, margin: 0.2, measured: 3.5))
    }
}
