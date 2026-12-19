import Foundation

/// Least-Recently-Used (LRU) pool for managing active WebView sessions in RAM.
public final class LRUPool<Key: Hashable, Value> {
    public private(set) var capacity: Int
    private var entries: [Key: Value] = [:]
    /// Ordered from Most Recently Used (index 0) to Least Recently Used (last).
    public private(set) var orderedKeys: [Key] = []

    public init(capacity: Int = 4) {
        self.capacity = max(1, capacity)
    }

    public var count: Int {
        entries.count
    }

    public func contains(_ key: Key) -> Bool {
        entries[key] != nil
    }

    public func get(_ key: Key) -> Value? {
        guard let value = entries[key] else { return nil }
        touch(key)
        return value
    }

    public func touch(_ key: Key) {
        guard entries[key] != nil else { return }
        orderedKeys.removeAll { $0 == key }
        orderedKeys.insert(key, at: 0)
    }

    @discardableResult
    public func set(_ key: Key, value: Value, protectedKey: Key? = nil) -> [(Key, Value)] {
        entries[key] = value
        orderedKeys.removeAll { $0 == key }
        orderedKeys.insert(key, at: 0)
        return evictIfNeeded(protectedKey: protectedKey)
    }

    @discardableResult
    public func remove(_ key: Key) -> Value? {
        orderedKeys.removeAll { $0 == key }
        return entries.removeValue(forKey: key)
    }

    @discardableResult
    public func setCapacity(_ newCapacity: Int, protectedKey: Key? = nil) -> [(Key, Value)] {
        capacity = max(1, newCapacity)
        return evictIfNeeded(protectedKey: protectedKey)
    }

    @discardableResult
    public func evictAll(except protectedKey: Key? = nil) -> [(Key, Value)] {
        var evicted: [(Key, Value)] = []
        let keysToEvict = orderedKeys.reversed().filter { $0 != protectedKey }
        for key in keysToEvict {
            if let value = entries.removeValue(forKey: key) {
                orderedKeys.removeAll { $0 == key }
                evicted.append((key, value))
            }
        }
        return evicted
    }

    private func evictIfNeeded(protectedKey: Key?) -> [(Key, Value)] {
        var evicted: [(Key, Value)] = []
        while entries.count > capacity {
            guard let victimKey = orderedKeys.reversed().first(where: { $0 != protectedKey }) else {
                break
            }
            if let value = entries.removeValue(forKey: victimKey) {
                orderedKeys.removeAll { $0 == victimKey }
                evicted.append((victimKey, value))
            }
        }
        return evicted
    }
}
