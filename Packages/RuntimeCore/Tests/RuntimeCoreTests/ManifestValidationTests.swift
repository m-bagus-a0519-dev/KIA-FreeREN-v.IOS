import XCTest
@testable import RuntimeCore

final class ManifestValidationTests: XCTestCase {
    func testRejectsUnsupportedManifestVersion() {
        let manifest = WebAppManifest(
            manifestVersion: 99,
            id: "github",
            name: "GitHub",
            startUrl: "https://github.com",
            scope: ["github.com"]
        )
        XCTAssertThrowsError(try manifest.validate()) { error in
            XCTAssertEqual(error as? ManifestValidationError, .unsupportedManifestVersion(99))
        }
    }

    func testRejectsIDWithSpaces() {
        let manifest = WebAppManifest(
            id: "my app",
            name: "My App",
            startUrl: "https://example.com",
            scope: ["example.com"]
        )
        XCTAssertThrowsError(try manifest.validate()) { error in
            XCTAssertEqual(error as? ManifestValidationError, .invalidID("my app"))
        }
    }

    func testRejectsEmptyStartURL() {
        let manifest = WebAppManifest(
            id: "app",
            name: "App",
            startUrl: "",
            scope: ["example.com"]
        )
        XCTAssertThrowsError(try manifest.validate()) { error in
            XCTAssertEqual(error as? ManifestValidationError, .invalidStartURL(""))
        }
    }

    func testValidJSONDecodesAndValidates() throws {
        let json = """
        {
          "manifestVersion": 1,
          "minRuntimeVersion": "1.0.0",
          "id": "github",
          "name": "GitHub",
          "type": "adapted",
          "startUrl": "https://github.com",
          "scope": ["github.com", "*.github.com"]
        }
        """
        let manifest = try JSONDecoder().decode(WebAppManifest.self, from: Data(json.utf8))
        XCTAssertNoThrow(try manifest.validate(currentRuntimeVersion: "1.0.0"))
    }

    func testLogBufferRingLimit() {
        let buffer = LogBuffer(maxEntries: 3)
        buffer.append(category: "NAV", message: "1")
        buffer.append(category: "NAV", message: "2")
        buffer.append(category: "NAV", message: "3")
        buffer.append(category: "NAV", message: "4")

        XCTAssertEqual(buffer.allEntries().map(\.message), ["2", "3", "4"])
    }
}
