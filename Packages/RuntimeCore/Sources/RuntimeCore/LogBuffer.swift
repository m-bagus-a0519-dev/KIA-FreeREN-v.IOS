import Foundation

public struct LogEntry: Equatable, Sendable {
    public let timestamp: Date
    public let category: String
    public let message: String

    public init(timestamp: Date = Date(), category: String, message: String) {
        self.timestamp = timestamp
        self.category = category
        self.message = message
    }
}

/// Thread-safe in-memory ring buffer storing the most recent log entries for Debug Console.
public final class LogBuffer: @unchecked Sendable {
    public let maxEntries: Int
    private var entries: [LogEntry] = []
    private let lock = NSLock()

    public init(maxEntries: Int = 500) {
        self.maxEntries = max(1, maxEntries)
    }

    public func append(category: String, message: String, timestamp: Date = Date()) {
        lock.lock()
        defer { lock.unlock() }
        entries.append(LogEntry(timestamp: timestamp, category: category, message: message))
        if entries.count > maxEntries {
            entries.removeFirst(entries.count - maxEntries)
        }
    }

    public func allEntries() -> [LogEntry] {
        lock.lock()
        defer { lock.unlock() }
        return entries
    }

    public func clear() {
        lock.lock()
        defer { lock.unlock() }
        entries.removeAll()
    }

    public func exportText() -> String {
        let formatter = ISO8601DateFormatter()
        return allEntries()
            .map { "[\(formatter.string(from: $0.timestamp))] [\($0.category)] \($0.message)" }
            .joined(separator: "\n")
    }
}
