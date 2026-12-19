import XCTest
@testable import RuntimeCore

final class ScopeMatcherTests: XCTestCase {
    private let githubManifest = WebAppManifest(
        id: "github",
        name: "GitHub",
        type: .adapted,
        startUrl: "https://github.com",
        scope: ["github.com", "*.github.com", "github.githubassets.com"]
    )

    func testExactHostMatches() {
        XCTAssertTrue(githubManifest.isInScope(URL(string: "https://github.com/trending")!))
        XCTAssertTrue(githubManifest.isInScope(URL(string: "https://github.githubassets.com/assets/app.js")!))
    }

    func testWildcardSubdomainMatches() {
        XCTAssertTrue(githubManifest.isInScope(URL(string: "https://gist.github.com/")!))
        XCTAssertTrue(githubManifest.isInScope(URL(string: "https://raw.githubusercontent.com/")!) == false)
    }

    func testSpoofedDomainIsRejected() {
        XCTAssertFalse(githubManifest.isInScope(URL(string: "https://evilgithub.com/login")!))
        XCTAssertFalse(githubManifest.isInScope(URL(string: "https://mygithub.com/")!))
    }

    func testCaseInsensitiveMatching() {
        XCTAssertTrue(githubManifest.isInScope(URL(string: "HTTPS://GiThUb.CoM/issues")!))
        XCTAssertTrue(githubManifest.isInScope(URL(string: "https://GIST.GITHUB.COM/user")!))
    }
}
