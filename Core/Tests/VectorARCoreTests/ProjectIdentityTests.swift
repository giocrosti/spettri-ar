import XCTest
import VectorARCore

final class ProjectIdentityTests: XCTestCase {
    func testDisplayName() {
        XCTAssertEqual(ProjectIdentity.displayName, "VECTOR AR")
    }

    func testBonjourServiceType() {
        let service = ProjectIdentity.bonjourServiceType
        XCTAssertTrue((1...15).contains(service.utf8.count))
        XCTAssertEqual(service, "vector-ar")
        XCTAssertTrue(service.utf8.allSatisfy {
            (97...122).contains($0) || (48...57).contains($0) || $0 == 45
        })
        XCTAssertFalse(service.hasPrefix("-") || service.hasSuffix("-"))
        XCTAssertFalse(service.contains("--"))
    }
}
