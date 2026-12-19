import Foundation
import RuntimeCore

public struct InstalledWebApp: Codable, Identifiable, Equatable, Sendable {
    public let id: String
    public var manifest: WebAppManifest
    public let dataStoreUUID: UUID
    public var lastVisitedURL: URL?
    public var snapshotFileName: String?
    public var isPinned: Bool
    public var sortOrder: Int
    public var profileGroup: String?
    public var installedAt: Date
    public var lastOpenedAt: Date?

    public init(
        id: String,
        manifest: WebAppManifest,
        dataStoreUUID: UUID = UUID(),
        lastVisitedURL: URL? = nil,
        snapshotFileName: String? = nil,
        isPinned: Bool = false,
        sortOrder: Int = 0,
        profileGroup: String? = nil,
        installedAt: Date = Date(),
        lastOpenedAt: Date? = nil
    ) {
        self.id = id
        self.manifest = manifest
        self.dataStoreUUID = dataStoreUUID
        self.lastVisitedURL = lastVisitedURL
        self.snapshotFileName = snapshotFileName
        self.isPinned = isPinned
        self.sortOrder = sortOrder
        self.profileGroup = profileGroup
        self.installedAt = installedAt
        self.lastOpenedAt = lastOpenedAt
    }
}
