import Foundation
import WebKit
import RuntimeCore

@MainActor
final class RegistryStore: ObservableObject {
    @Published private(set) var apps: [InstalledWebApp] = []

    private let fileURL: URL
    private let logBuffer: LogBuffer

    init(logBuffer: LogBuffer = LogBuffer()) {
        self.logBuffer = logBuffer
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        try? FileManager.default.createDirectory(at: appSupport, withIntermediateDirectories: true)
        self.fileURL = appSupport.appendingPathComponent("registry.json")
        load()
    }

    func load() {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            apps = []
            return
        }
        do {
            let data = try Data(contentsOf: fileURL)
            apps = try JSONDecoder().decode([InstalledWebApp].self, from: data)
                .sorted { $0.sortOrder < $1.sortOrder }
        } catch {
            logBuffer.append(category: "REGISTRY", message: "Failed to load registry.json: \(error.localizedDescription)")
            apps = []
        }
    }

    func save() {
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(apps)
            try data.write(to: fileURL, options: [.atomic])
        } catch {
            logBuffer.append(category: "REGISTRY", message: "Failed to save registry.json: \(error.localizedDescription)")
        }
    }

    func add(manifest: WebAppManifest, profileGroup: String? = nil) {
        let uniqueID = makeUniqueID(base: manifest.id)
        let normalizedGroup = profileGroup?.trimmingCharacters(in: .whitespacesAndNewlines)
        let group = (normalizedGroup?.isEmpty == false) ? normalizedGroup : nil
        let sharedUUID = group.flatMap { g in
            apps.first(where: { $0.profileGroup?.lowercased() == g.lowercased() })?.dataStoreUUID
        }
        let entry = InstalledWebApp(
            id: uniqueID,
            manifest: manifest,
            dataStoreUUID: sharedUUID ?? UUID(),
            sortOrder: (apps.map(\.sortOrder).max() ?? -1) + 1,
            profileGroup: group
        )
        apps.append(entry)
        save()
        logBuffer.append(category: "REGISTRY", message: "Added app '\(uniqueID)' (group: \(group ?? "isolated"))")
    }

    func duplicate(_ app: InstalledWebApp) {
        let uniqueID = makeUniqueID(base: app.manifest.id)
        let copy = InstalledWebApp(
            id: uniqueID,
            manifest: app.manifest,
            dataStoreUUID: UUID(),
            sortOrder: (apps.map(\.sortOrder).max() ?? -1) + 1
        )
        apps.append(copy)
        save()
        logBuffer.append(category: "REGISTRY", message: "Duplicated '\(app.id)' -> '\(uniqueID)' (new dataStoreUUID)")
    }

    func remove(_ app: InstalledWebApp) async {
        apps.removeAll { $0.id == app.id }
        save()
        let stillInUse = apps.contains { $0.dataStoreUUID == app.dataStoreUUID }
        if !stillInUse {
            try? await WKWebsiteDataStore.remove(forIdentifier: app.dataStoreUUID)
        }
        logBuffer.append(category: "REGISTRY", message: "Removed app '\(app.id)' (dataStore cleaned: \(!stillInUse))")
    }

    func clearData(for app: InstalledWebApp) async {
        let store = WKWebsiteDataStore(forIdentifier: app.dataStoreUUID)
        await store.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast)
        logBuffer.append(category: "REGISTRY", message: "Cleared cache & cookies for '\(app.id)'")
    }

    func updateLastVisitedURL(_ url: URL, for appID: String) {
        guard let idx = apps.firstIndex(where: { $0.id == appID }) else { return }
        apps[idx].lastVisitedURL = url
        apps[idx].lastOpenedAt = Date()
        save()
    }

    private func makeUniqueID(base: String) -> String {
        if !apps.contains(where: { $0.id == base }) {
            return base
        }
        var suffix = 2
        while apps.contains(where: { $0.id == "\(base)-\(suffix)" }) {
            suffix += 1
        }
        return "\(base)-\(suffix)"
    }
}
