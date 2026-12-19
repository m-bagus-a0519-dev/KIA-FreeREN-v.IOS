import Foundation

public enum DeepLinkAction: Equatable, Sendable {
    case launcher
    case switcher
    case openApp(appId: String)
    case openPath(appId: String, path: String)
    case openURL(appId: String, url: URL)
}

public enum DeepLinkError: Error, Equatable, CustomStringConvertible {
    case unsupportedScheme(String?)
    case unknownRoute(String)
    case missingAppId
    case invalidTargetURL(String)
    case urlOutOfScope(URL)

    public var description: String {
        switch self {
        case .unsupportedScheme(let scheme):
            return "Unsupported URL scheme: \(scheme ?? "nil"). Expected 'myruntime'."
        case .unknownRoute(let host):
            return "Unknown deep link route: '\(host)'."
        case .missingAppId:
            return "Missing appId in deep link."
        case .invalidTargetURL(let raw):
            return "Invalid target URL: '\(raw)'."
        case .urlOutOfScope(let url):
            return "Target URL '\(url.absoluteString)' is outside app scope."
        }
    }
}

public enum DeepLinkParser {
    public static let scheme = "myruntime"

    public static func parse(_ url: URL, scopeValidator: ((String, URL) -> Bool)? = nil) throws -> DeepLinkAction {
        guard url.scheme?.lowercased() == scheme else {
            throw DeepLinkError.unsupportedScheme(url.scheme)
        }

        let host = (url.host ?? "").lowercased()
        switch host {
        case "launcher":
            return .launcher
        case "switcher":
            return .switcher
        case "open":
            let pathComponents = url.pathComponents.filter { $0 != "/" }
            guard let appId = pathComponents.first, !appId.isEmpty else {
                throw DeepLinkError.missingAppId
            }

            if let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
               let queryItems = components.queryItems {
                if let rawURL = queryItems.first(where: { $0.name == "url" })?.value {
                    guard let targetURL = URL(string: rawURL),
                          let targetScheme = targetURL.scheme?.lowercased(),
                          (targetScheme == "https" || targetScheme == "http"),
                          targetURL.host != nil else {
                        throw DeepLinkError.invalidTargetURL(rawURL)
                    }
                    if let validator = scopeValidator, !validator(appId, targetURL) {
                        throw DeepLinkError.urlOutOfScope(targetURL)
                    }
                    return .openURL(appId: appId, url: targetURL)
                }

                if let path = queryItems.first(where: { $0.name == "path" })?.value, !path.isEmpty {
                    let normalized = path.hasPrefix("/") ? path : "/\(path)"
                    return .openPath(appId: appId, path: normalized)
                }
            }

            return .openApp(appId: appId)
        default:
            throw DeepLinkError.unknownRoute(host)
        }
    }
}
