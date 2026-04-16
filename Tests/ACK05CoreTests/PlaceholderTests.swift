import XCTest
@testable import ACK05Core

final class PlaceholderTests: XCTestCase {
    func test_version_exists() {
        XCTAssertFalse(ACK05CoreVersion.value.isEmpty)
    }
}
