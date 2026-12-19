import Foundation
import UIKit
import WebKit
import RuntimeCore

@MainActor
final class WebAppSessionPool: ObservableObject {
    @Published private(set) var activeSessionIDs: Set<String> = []
    @Published var currentAppID: String?

    private var pool: LRUPool<String, WebAppSession>
    private let logBuffer: LogBuffer
    private let snapshotsDir: URL
    private var memoryWarningObserver: NSObjectProtocol?

    init(capacity: Int = 4, logBuffer: LogBuffer) {
        self.pool = LRUPool<String, WebAppSession>(capacity: capacity)
        self.logBuffer = logBuffer

        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first!
        self.snapshotsDir = caches.appendingPathComponent("Snapshots", isDirectory: true)
        try? FileManager.default.createDirectory(at: snapshotsDir, withIntermediateDirectories: true)

        memoryWarningObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.didReceiveMemoryWarningNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                await self?.handleMemoryWarning()
            }
        }
    }

    deinit {
        if let observer = memoryWarningObserver {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    func session(
        for app: InstalledWebApp,
        onURLChange: @escaping (URL) -> Void
    ) -> WebAppSession {
        currentAppID = app.id
        if let existing = pool.get(app.id) {
            logBuffer.append(category: "POOL", message: "Resumed active session '\(app.id)'")
            return existing
        }

        let session = WebAppSession(app: app, logBuffer: logBuffer, onURLChange: onURLChange)
        let evicted = pool.set(app.id, value: session, protectedKey: app.id)
        activeSessionIDs = Set(pool.orderedKeys)
        logBuffer.append(category: "POOL", message: "Created session '\(app.id)' (active: \(pool.count)/\(pool.capacity))")

        for (evictedID, evictedSession) in evicted {
            Task { await hibernate(appID: evictedID, session: evictedSession) }
        }
        return session
    }

    func closeSession(for appID: String) {
        if let removed = pool.remove(appID) {
            removed.stopAndRelease()
            activeSessionIDs = Set(pool.orderedKeys)
            if currentAppID == appID {
                currentAppID = nil
            }
            logBuffer.append(category: "POOL", message: "Closed session '\(appID)'")
        }
    }

    func setCapacity(_ newCapacity: Int) {
        let evicted = pool.setCapacity(newCapacity, protectedKey: currentAppID)
        activeSessionIDs = Set(pool.orderedKeys)
        for (evictedID, evictedSession) in evicted {
            Task { await hibernate(appID: evictedID, session: evictedSession) }
        }
    }

    func snapshotImage(for appID: String) -> UIImage? {
        let url = snapshotsDir.appendingPathComponent("\(appID).jpg")
        guard let data = try? Data(contentsOf: url) else { return nil }
        return UIImage(data: data)
    }

    private func handleMemoryWarning() async {
        logBuffer.append(category: "MEMORY", message: "Received didReceiveMemoryWarningNotification; evicting inactive sessions")
        let evicted = pool.evictAll(except: currentAppID)
        activeSessionIDs = Set(pool.orderedKeys)
        for (evictedID, evictedSession) in evicted {
            await hibernate(appID: evictedID, session: evictedSession)
        }
    }

    private func hibernate(appID: String, session: WebAppSession) async {
        let config = WKSnapshotConfiguration()
        config.snapshotWidth = NSNumber(value: Double(UIScreen.main.bounds.width * 0.5))
        if let image = try? await session.webView.takeSnapshot(configuration: config),
           let jpeg = image.jpegData(compressionQuality: 0.7) {
            let fileURL = snapshotsDir.appendingPathComponent("\(appID).jpg")
            try? jpeg.write(to: fileURL, options: [.atomic])
        }
        session.stopAndRelease()
        logBuffer.append(category: "POOL", message: "Hibernated session '\(appID)'")
    }
}
