import Foundation
import UIKit
import WebKit
import RuntimeCore

@MainActor
final class WebAppSessionPool: ObservableObject {
    static let capacityDefaultsKey = "WebAppRuntime.lruCapacity"

    @Published private(set) var activeSessionIDs: Set<String> = []
    @Published private(set) var snapshots: [String: UIImage] = [:]
    @Published var currentAppID: String?

    private var pool: LRUPool<String, WebAppSession>
    private let logBuffer: LogBuffer
    private let snapshotsDir: URL

    init(logBuffer: LogBuffer) {
        let saved = UserDefaults.standard.integer(forKey: Self.capacityDefaultsKey)
        let capacity = (3...5).contains(saved) ? saved : 4
        self.pool = LRUPool<String, WebAppSession>(capacity: capacity)
        self.logBuffer = logBuffer

        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first!
        self.snapshotsDir = caches.appendingPathComponent("Snapshots", isDirectory: true)
        try? FileManager.default.createDirectory(at: snapshotsDir, withIntermediateDirectories: true)

        loadSnapshotsFromDisk()

        NotificationCenter.default.addObserver(
            forName: UIApplication.didReceiveMemoryWarningNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                await self?.handleMemoryWarning()
            }
        }
    }

    var capacity: Int { pool.capacity }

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
        guard let removed = pool.remove(appID) else { return }
        removed.stopAndRelease()
        activeSessionIDs = Set(pool.orderedKeys)
        if currentAppID == appID {
            currentAppID = nil
        }
        logBuffer.append(category: "POOL", message: "Closed session '\(appID)'")
    }

    /// Fully forget an app: close its session and delete its snapshot.
    func removeApp(_ appID: String) {
        closeSession(for: appID)
        snapshots.removeValue(forKey: appID)
        try? FileManager.default.removeItem(at: snapshotURL(for: appID))
    }

    func setCapacity(_ newCapacity: Int) {
        UserDefaults.standard.set(newCapacity, forKey: Self.capacityDefaultsKey)
        let evicted = pool.setCapacity(newCapacity, protectedKey: currentAppID)
        activeSessionIDs = Set(pool.orderedKeys)
        logBuffer.append(category: "POOL", message: "Capacity set to \(newCapacity) (evicted \(evicted.count))")
        for (evictedID, evictedSession) in evicted {
            Task { await hibernate(appID: evictedID, session: evictedSession) }
        }
    }

    /// Captures a snapshot of a visible session (e.g. before opening the switcher).
    func captureSnapshot(of session: WebAppSession) async {
        await storeSnapshot(appID: session.app.id, webView: session.webView)
    }

    private func handleMemoryWarning() async {
        logBuffer.append(category: "MEMORY", message: "Memory warning: evicting inactive sessions")
        let evicted = pool.evictAll(except: currentAppID)
        activeSessionIDs = Set(pool.orderedKeys)
        for (evictedID, evictedSession) in evicted {
            await hibernate(appID: evictedID, session: evictedSession)
        }
    }

    private func hibernate(appID: String, session: WebAppSession) async {
        session.persistCurrentURL()
        await storeSnapshot(appID: appID, webView: session.webView)
        session.stopAndRelease()
        logBuffer.append(category: "POOL", message: "Hibernated session '\(appID)'")
    }

    private func storeSnapshot(appID: String, webView: WKWebView) async {
        let config = WKSnapshotConfiguration()
        let width = webView.bounds.width > 0 ? webView.bounds.width : 390
        config.snapshotWidth = NSNumber(value: Double(width * 0.5))
        guard let image = try? await webView.takeSnapshot(configuration: config),
              let jpeg = image.jpegData(compressionQuality: 0.7) else {
            return
        }
        try? jpeg.write(to: snapshotURL(for: appID), options: [.atomic])
        snapshots[appID] = image
    }

    private func snapshotURL(for appID: String) -> URL {
        snapshotsDir.appendingPathComponent("\(appID).jpg")
    }

    private func loadSnapshotsFromDisk() {
        guard let files = try? FileManager.default.contentsOfDirectory(at: snapshotsDir, includingPropertiesForKeys: nil) else {
            return
        }
        var loaded: [String: UIImage] = [:]
        for file in files where file.pathExtension == "jpg" {
            if let image = UIImage(contentsOfFile: file.path) {
                loaded[file.deletingPathExtension().lastPathComponent] = image
            }
        }
        snapshots = loaded
    }
}
