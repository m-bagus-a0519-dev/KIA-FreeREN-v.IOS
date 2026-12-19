import XCTest
@testable import RuntimeCore

final class RuntimeCoreTests: XCTestCase {
    func testVersionIsSet() {
        XCTAssertEqual(RuntimeCoreInfo.version, "1.0.0")
    }
}
