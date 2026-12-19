import Foundation
import UIKit
import WebKit
import RuntimeCore

enum RegistryImportError: Error, LocalizedError {
    case noManifestFound
    case invalidBackup

    var errorDescription: String? {
        switch self {
        case .noManifestFound: return "manifest.json tidak ditemukan di dalam paket."
        case .invalidBackup: return "File cadangan registry tidak valid."
        }
    }
}

@MainActor
final class RegistryStore: ObservableObject {
    @Published private(set) var apps: [InstalledWebApp] = []

    private let fileURL: URL
    private let packagesDir: URL
    private let logBuffer: LogBuffer

    init(logBuffer: LogBuffer) {
        self.logBuffer = logBuffer
        let fm = FileManager.default
        let appSupport = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        try? fm.createDirectory(at: appSupport, withIntermediateDirectories: true)
        self.fileURL = appSupport.appendingPathComponent("registry.json")

        let docs = fm.urls(for: .documentDirectory, in: .userDomainMask).first!
        self.packagesDir = docs.appendingPathComponent("Packages", isDirectory: true)
        try? fm.createDirectory(at: packagesDir, withIntermediateDirectories: true)

        load()
    }

    // MARK: - Persistence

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
            try encoder.encode(apps).write(to: fileURL, options: [.atomic])
        } catch {
            logBuffer.append(category: "REGISTRY", message: "Failed to save registry.json: \(error.localizedDescription)")
        }
    }

    func app(withID id: String) -> InstalledWebApp? {
        apps.first { $0.id == id }
    }

    // MARK: - Add / Edit / Duplicate / Remove

    @discardableResult
    func add(manifest: WebAppManifest, profileGroup: String? = nil) -> InstalledWebApp {
        let uniqueID = makeUniqueID(base: manifest.id)
        let group = profileGroup?.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedGroup = (group?.isEmpty == false) ? group : nil
        let sharedUUID = normalizedGroup.flatMap { g in
            apps.first(where: { $0.profileGroup?.lowercased() == g.lowercased() })?.dataStoreUUID
        }
        let entry = InstalledWebApp(
            id: uniqueID,
            manifest: manifest,
            dataStoreUUID: sharedUUID ?? UUID(),
            sortOrder: nextSortOrder(),
            profileGroup: normalizedGroup
        )
        apps.append(entry)
        save()
        logBuffer.append(category: "REGISTRY", message: "Added '\(uniqueID)' (profile: \(normalizedGroup ?? "isolated"))")
        return entry
    }

    func updateManifest(_ manifest: WebAppManifest, for appID: String) {
        guard let idx = apps.firstIndex(where: { $0.id == appID }) else { return }
        apps[idx].manifest = manifest
        if let last = apps[idx].lastVisitedURL, !manifest.isInScope(last) {
            apps[idx].lastVisitedURL = nil
        }
        save()
        logBuffer.append(category: "REGISTRY", message: "Updated config for '\(appID)'")
    }

    func duplicate(_ app: InstalledWebApp) {
        let uniqueID = makeUniqueID(base: app.manifest.id)
        let copy = InstalledWebApp(
            id: uniqueID,
            manifest: app.manifest,
            dataStoreUUID: UUID(),
            sortOrder: nextSortOrder()
        )
        apps.append(copy)
        save()
        logBuffer.append(category: "REGISTRY", message: "Duplicated '\(app.id)' -> '\(uniqueID)' (new isolated session)")
    }

    func remove(_ app: InstalledWebApp) async {
        apps.removeAll { $0.id == app.id }
        save()
        try? FileManager.default.removeItem(at: packagesDir.appendingPathComponent(app.id, isDirectory: true))
        let stillInUse = apps.contains { $0.dataStoreUUID == app.dataStoreUUID }
        if !stillInUse {
            try? await WKWebsiteDataStore.remove(forIdentifier: app.dataStoreUUID)
        }
        logBuffer.append(category: "REGISTRY", message: "Removed '\(app.id)' (dataStore cleaned: \(!stillInUse))")
    }

    func clearData(for app: InstalledWebApp) async {
        let store = WKWebsiteDataStore(forIdentifier: app.dataStoreUUID)
        await store.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast)
        logBuffer.append(category: "REGISTRY", message: "Cleared cache & cookies for '\(app.id)'")
    }

    func updateLastVisitedURL(_ url: URL, for appID: String) {
        guard let idx = apps.firstIndex(where: { $0.id == appID }),
              apps[idx].lastVisitedURL != url else { return }
        apps[idx].lastVisitedURL = url
        save()
    }

    func markOpened(_ appID: String) {
        guard let idx = apps.firstIndex(where: { $0.id == appID }) else { return }
        apps[idx].lastOpenedAt = Date()
        save()
    }

    // MARK: - Icons

    func icon(for app: InstalledWebApp) -> UIImage? {
        for folder in [app.id, app.manifest.id] {
            let path = packagesDir.appendingPathComponent(folder).appendingPathComponent("icon.png").path
            if let image = UIImage(contentsOfFile: path) {
                return image
            }
        }
        return nil
    }

    // MARK: - .wapp Import

    @discardableResult
    func importPackage(from sourceURL: URL) throws -> InstalledWebApp {
        let fm = FileManager.default
        let accessing = sourceURL.startAccessingSecurityScopedResource()
        defer { if accessing { sourceURL.stopAccessingSecurityScopedResource() } }

        let workDir = fm.temporaryDirectory.appendingPathComponent("wapp-import-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: workDir) }

        var isDir: ObjCBool = false
        _ = fm.fileExists(atPath: sourceURL.path, isDirectory: &isDir)
        if isDir.boolValue {
            try fm.createDirectory(at: workDir.deletingLastPathComponent(), withIntermediateDirectories: true)
            try fm.copyItem(at: sourceURL, to: workDir)
        } else {
            try ZipExtractor.extract(zipAt: sourceURL, to: workDir)
        }

        guard let packageRoot = locatePackageRoot(in: workDir) else {
            throw RegistryImportError.noManifestFound
        }

        let parsed = try WappPackageParser.parseDirectory(at: packageRoot)
        let entry = add(manifest: parsed.manifest)

        let destination = packagesDir.appendingPathComponent(entry.id, isDirectory: true)
        try? fm.removeItem(at: destination)
        try fm.copyItem(at: packageRoot, to: destination)
        logBuffer.append(category: "REGISTRY", message: "Imported package '\(entry.id)' from \(sourceURL.lastPathComponent)")
        objectWillChange.send()
        return entry
    }

    private func locatePackageRoot(in dir: URL) -> URL? {
        let fm = FileManager.default
        if fm.fileExists(atPath: dir.appendingPathComponent("manifest.json").path) {
            return dir
        }
        let children = (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.isDirectoryKey])) ?? []
        for child in children where child.hasDirectoryPath {
            if fm.fileExists(atPath: child.appendingPathComponent("manifest.json").path) {
                return child
            }
        }
        return nil
    }

    // MARK: - Backup (registry.json, no cookies)

    func exportBackup() -> URL? {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmm"
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("webruntime-registry-\(formatter.string(from: Date())).json")
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(apps).write(to: url, options: [.atomic])
            return url
        } catch {
            logBuffer.append(category: "REGISTRY", message: "Export failed: \(error.localizedDescription)")
            return nil
        }
    }

    /// Merges a backup: apps whose id already exists are skipped. Returns the number of imported apps.
    @discardableResult
    func importBackup(from sourceURL: URL) throws -> Int {
        let accessing = sourceURL.startAccessingSecurityScopedResource()
        defer { if accessing { sourceURL.stopAccessingSecurityScopedResource() } }

        guard let data = try? Data(contentsOf: sourceURL),
              let incoming = try? JSONDecoder().decode([InstalledWebApp].self, from: data) else {
            throw RegistryImportError.invalidBackup
        }
        var imported = 0
        for var app in incoming where !apps.contains(where: { $0.id == app.id }) {
            app.snapshotFileName = nil
            app.sortOrder = nextSortOrder()
            apps.append(app)
            imported += 1
        }
        save()
        logBuffer.append(category: "REGISTRY", message: "Imported \(imported) app(s) from backup")
        return imported
    }

    // MARK: - Helpers

    private func nextSortOrder() -> Int {
        (apps.map(\.sortOrder).max() ?? -1) + 1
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
