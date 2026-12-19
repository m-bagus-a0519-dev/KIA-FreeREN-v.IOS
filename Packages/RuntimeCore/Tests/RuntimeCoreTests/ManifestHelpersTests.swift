import XCTest
@testable import RuntimeCore

final class ManifestHelpersTests: XCTestCase {
    private let manifest = WebAppManifest(
        id: "github",
        name: "GitHub",
        startUrl: "https://github.com",
        scope: ["github.com"]
    )

    func testResolvePathWithQuery() {
        XCTAssertEqual(
            manifest.resolveURL(path: "/search?q=swift&type=code")?.absoluteString,
            "https://github.com/search?q=swift&type=code"
        )
    }

    func testResolvePathWithoutLeadingSlash() {
        XCTAssertEqual(manifest.resolveURL(path: "notifications")?.absoluteString, "https://github.com/notifications")
    }

    func testKnownAuthHosts() {
        XCTAssertTrue(WebAppManifest.isKnownAuthHost(URL(string: "https://accounts.google.com/o/oauth2")!))
        XCTAssertFalse(WebAppManifest.isKnownAuthHost(URL(string: "https://evil-accounts.google.com.attacker.io")!))
    }
}
