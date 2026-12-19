import Foundation

public struct ParsedWappPackage: Equatable, Sendable {
    public let manifest: WebAppManifest
    public let packageDirectory: URL
    public let iconURL: URL?

    public init(manifest: WebAppManifest, packageDirectory: URL, iconURL: URL?) {
        self.manifest = manifest
        self.packageDirectory = packageDirectory
        self.iconURL = iconURL
    }
}

public enum WappPackageError: Error, Equatable, CustomStringConvertible {
    case directoryNotFound(String)
    case missingManifest
    case invalidManifestJSON(String)
    case validationFailed(ManifestValidationError)

    public var description: String {
        switch self {
        case .directoryNotFound(let path):
            return "Package directory not found: \(path)"
        case .missingManifest:
            return "Missing manifest.json in .wapp package."
        case .invalidManifestJSON(let detail):
            return "Invalid manifest.json format: \(detail)"
        case .validationFailed(let err):
            return "Manifest validation failed: \(err.description)"
        }
    }
}

public enum WappPackageParser {
    public static func parseDirectory(
        at directoryURL: URL,
        currentRuntimeVersion: String = RuntimeCoreInfo.version,
        fileManager: FileManager = .default
    ) throws -> ParsedWappPackage {
        var isDir: ObjCBool = false
        guard fileManager.fileExists(atPath: directoryURL.path, isDirectory: &isDir), isDir.boolValue else {
            throw WappPackageError.directoryNotFound(directoryURL.path)
        }

        let manifestURL = directoryURL.appendingPathComponent("manifest.json")
        guard fileManager.fileExists(atPath: manifestURL.path) else {
            throw WappPackageError.missingManifest
        }

        let data = try Data(contentsOf: manifestURL)
        let manifest: WebAppManifest
        do {
            manifest = try JSONDecoder().decode(WebAppManifest.self, from: data)
        } catch {
            throw WappPackageError.invalidManifestJSON(error.localizedDescription)
        }

        do {
            try manifest.validate(currentRuntimeVersion: currentRuntimeVersion)
        } catch let error as ManifestValidationError {
            throw WappPackageError.validationFailed(error)
        }

        let iconCandidate = directoryURL.appendingPathComponent("icon.png")
        let iconURL = fileManager.fileExists(atPath: iconCandidate.path) ? iconCandidate : nil

        return ParsedWappPackage(
            manifest: manifest,
            packageDirectory: directoryURL,
            iconURL: iconURL
        )
    }
}
