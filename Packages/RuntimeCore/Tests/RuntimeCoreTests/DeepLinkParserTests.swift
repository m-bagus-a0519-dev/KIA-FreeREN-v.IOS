import XCTest
@testable import RuntimeCore

final class DeepLinkParserTests: XCTestCase {
    func testOpenApp() throws {
        let action = try DeepLinkParser.parse(URL(string: "myruntime://open/github")!)
        XCTAssertEqual(action, .openApp(appId: "github"))
    }

    func testOpenPath() throws {
        let action = try DeepLinkParser.parse(URL(string: "myruntime://open/github?path=%2Fissues")!)
        XCTAssertEqual(action, .openPath(appId: "github", path: "/issues"))
    }

    func testLauncherAndSwitcher() throws {
        XCTAssertEqual(try DeepLinkParser.parse(URL(string: "myruntime://launcher")!), .launcher)
        XCTAssertEqual(try DeepLinkParser.parse(URL(string: "myruntime://switcher")!), .switcher)
    }

    func testRejectsUnsupportedScheme() {
        XCTAssertThrowsError(try DeepLinkParser.parse(URL(string: "https://github.com")!)) { error in
            XCTAssertEqual(error as? DeepLinkError, .unsupportedScheme("https"))
        }
    }

    func testRejectsOutOfScopeURL() {
        let url = URL(string: "myruntime://open/github?url=https%3A%2F%2Fevil.com%2Fphish")!
        XCTAssertThrowsError(try DeepLinkParser.parse(url) { _, target in
            target.host == "github.com"
        }) { error in
            XCTAssertEqual(error as? DeepLinkError, .urlOutOfScope(URL(string: "https://evil.com/phish")!))
        }
    }
}
