import XCTest
@testable import RuntimeCore

final class LRUPoolTests: XCTestCase {
    func testEvictsOldestWhenExceedingCapacity() {
        let pool = LRUPool<String, Int>(capacity: 4)
        pool.set("app1", value: 1)
        pool.set("app2", value: 2)
        pool.set("app3", value: 3)
        pool.set("app4", value: 4)

        let evicted = pool.set("app5", value: 5)
        XCTAssertEqual(evicted.map(\.0), ["app1"])
        XCTAssertFalse(pool.contains("app1"))
        XCTAssertEqual(pool.count, 4)
    }

    func testTouchMovesItemToMostRecentlyUsed() {
        let pool = LRUPool<String, Int>(capacity: 4)
        pool.set("app1", value: 1)
        pool.set("app2", value: 2)
        pool.set("app3", value: 3)
        pool.set("app4", value: 4)

        // Access app1 so app2 becomes the least recently used
        _ = pool.get("app1")
        let evicted = pool.set("app5", value: 5)

        XCTAssertEqual(evicted.map(\.0), ["app2"])
        XCTAssertTrue(pool.contains("app1"))
        XCTAssertFalse(pool.contains("app2"))
    }

    func testEvictAllPreservesProtectedKey() {
        let pool = LRUPool<String, Int>(capacity: 4)
        pool.set("app1", value: 1)
        pool.set("app2", value: 2)
        pool.set("app3", value: 3)

        let evicted = pool.evictAll(except: "app2")
        XCTAssertEqual(Set(evicted.map(\.0)), ["app1", "app3"])
        XCTAssertTrue(pool.contains("app2"))
        XCTAssertEqual(pool.count, 1)
    }
}
