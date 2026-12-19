import Foundation

public enum WebAppType: String, Codable, Equatable, Sendable {
    case adapted
    case remote
    case local
}

public enum WebAppDataStoreMode: String, Codable, Equatable, Sendable {
    case isolated
    case ephemeral
}

public enum WebAppDisplayMode: String, Codable, Equatable, Sendable {
    case standalone
    case fullscreen
}

public enum ManifestValidationError: Error, Equatable, CustomStringConvertible {
    case unsupportedManifestVersion(Int)
    case incompatibleRuntimeVersion(required: String, current: String)
    case invalidID(String)
    case emptyName
    case invalidStartURL(String)
    case emptyScope

    public var description: String {
        switch self {
        case .unsupportedManifestVersion(let version):
            return "Unsupported manifestVersion: \(version). Expected 1."
        case .incompatibleRuntimeVersion(let required, let current):
            return "Requires runtime version \(required), but current is \(current)."
        case .invalidID(let id):
            return "Invalid app id '\(id)'. Must match ^[a-z0-9-]+$."
        case .emptyName:
            return "App name must not be empty."
        case .invalidStartURL(let url):
            return "Invalid startUrl '\(url)'. Must be a valid http:// or https:// URL."
        case .emptyScope:
            return "Scope must contain at least one host pattern."
        }
    }
}

public struct WebAppManifest: Codable, Equatable, Sendable {
    public static let supportedManifestVersion = 1

    public let manifestVersion: Int
    public let minRuntimeVersion: String
    public let id: String
    public let name: String
    public let type: WebAppType
    public let startUrl: String
    public let scope: [String]
    public let dataStore: WebAppDataStoreMode?
    public let userAgent: String?
    public let displayMode: WebAppDisplayMode?
    public let permissions: [String]?

    public init(
        manifestVersion: Int = 1,
        minRuntimeVersion: String = "1.0.0",
        id: String,
        name: String,
        type: WebAppType = .remote,
        startUrl: String,
        scope: [String],
        dataStore: WebAppDataStoreMode? = .isolated,
        userAgent: String? = "mobile",
        displayMode: WebAppDisplayMode? = .standalone,
        permissions: [String]? = nil
    ) {
        self.manifestVersion = manifestVersion
        self.minRuntimeVersion = minRuntimeVersion
        self.id = id
        self.name = name
        self.type = type
        self.startUrl = startUrl
        self.scope = scope
        self.dataStore = dataStore
        self.userAgent = userAgent
        self.displayMode = displayMode
        self.permissions = permissions
    }

    public func validate(currentRuntimeVersion: String = RuntimeCoreInfo.version) throws {
        guard manifestVersion == Self.supportedManifestVersion else {
            throw ManifestValidationError.unsupportedManifestVersion(manifestVersion)
        }
        guard Self.isVersion(currentRuntimeVersion, atLeast: minRuntimeVersion) else {
            throw ManifestValidationError.incompatibleRuntimeVersion(
                required: minRuntimeVersion,
                current: currentRuntimeVersion
            )
        }
        let idPattern = "^[a-z0-9-]+$"
        guard id.range(of: idPattern, options: .regularExpression) != nil else {
            throw ManifestValidationError.invalidID(id)
        }
        guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw ManifestValidationError.emptyName
        }
        if type == .adapted || type == .remote {
            let lower = startUrl.lowercased()
            guard (lower.hasPrefix("https://") || lower.hasPrefix("http://")),
                  let parsed = URL(string: startUrl),
                  parsed.host != nil else {
                throw ManifestValidationError.invalidStartURL(startUrl)
            }
        }
        guard !scope.isEmpty else {
            throw ManifestValidationError.emptyScope
        }
    }

    public func isInScope(_ url: URL) -> Bool {
        guard let host = url.host?.lowercased(), !host.isEmpty else {
            return false
        }
        var patterns = scope.map { $0.lowercased().trimmingCharacters(in: .whitespacesAndNewlines) }
        if let startHost = URL(string: startUrl)?.host?.lowercased(), !patterns.contains(startHost) {
            patterns.append(startHost)
        }
        for pattern in patterns where !pattern.isEmpty {
            if pattern.hasPrefix("*.") {
                let baseDomain = String(pattern.dropFirst(2))
                if host == baseDomain || host.hasSuffix(".\(baseDomain)") {
                    return true
                }
            } else if host == pattern {
                return true
            }
        }
        return false
    }

    /// Well-known SSO/OAuth hosts that must be allowed to open as popups even when outside app scope.
    public static let knownAuthHosts: [String] = [
        "accounts.google.com",
        "appleid.apple.com",
        "login.microsoftonline.com",
        "login.live.com",
        "www.facebook.com"
    ]

    public static func isKnownAuthHost(_ url: URL) -> Bool {
        guard let host = url.host?.lowercased() else { return false }
        return knownAuthHosts.contains { host == $0 || host.hasSuffix(".\($0)") }
    }

    /// Resolves a deep-link path (which may contain a query/fragment) against `startUrl`.
    public func resolveURL(path: String) -> URL? {
        guard let base = URL(string: startUrl),
              var components = URLComponents(url: base, resolvingAgainstBaseURL: false) else {
            return nil
        }
        let normalized = path.hasPrefix("/") ? path : "/\(path)"
        guard let relative = URLComponents(string: normalized) else { return nil }
        components.percentEncodedPath = relative.percentEncodedPath.isEmpty ? "/" : relative.percentEncodedPath
        components.percentEncodedQuery = relative.percentEncodedQuery
        components.percentEncodedFragment = relative.percentEncodedFragment
        return components.url
    }

    private static func isVersion(_ current: String, atLeast required: String) -> Bool {
        let currentParts = current.split(separator: ".").compactMap { Int($0) }
        let requiredParts = required.split(separator: ".").compactMap { Int($0) }
        let count = max(currentParts.count, requiredParts.count)
        for i in 0..<count {
            let c = i < currentParts.count ? currentParts[i] : 0
            let r = i < requiredParts.count ? requiredParts[i] : 0
            if c != r {
                return c > r
            }
        }
        return true
    }
}
