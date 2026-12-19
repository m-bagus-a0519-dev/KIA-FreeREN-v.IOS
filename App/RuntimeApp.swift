import SwiftUI
import RuntimeCore

@main
struct RuntimeApp: App {
    @StateObject private var registry: RegistryStore
    @StateObject private var pool: WebAppSessionPool
    @State private var activeSession: WebAppSession?
    @State private var showingSwitcher = false
    private let logBuffer: LogBuffer

    init() {
        let buffer = LogBuffer()
        self.logBuffer = buffer
        _registry = StateObject(wrappedValue: RegistryStore(logBuffer: buffer))
        _pool = StateObject(wrappedValue: WebAppSessionPool(capacity: 4, logBuffer: buffer))
    }

    var body: some Scene {
        WindowGroup {
            Group {
                if let session = activeSession {
                    WebAppContainerScreen(
                        session: session,
                        onBackToLauncher: {
                            activeSession = nil
                        },
                        onOpenSwitcher: {
                            showingSwitcher = true
                        }
                    )
                } else {
                    LauncherView(registry: registry) { app in
                        openApp(app)
                    }
                }
            }
            .sheet(isPresented: $showingSwitcher) {
                AppSwitcherView(registry: registry, pool: pool) { app in
                    openApp(app)
                }
            }
            .onOpenURL { url in
                handleDeepLink(url)
            }
        }
    }

    private func openApp(_ app: InstalledWebApp) {
        activeSession = pool.session(for: app) { url in
            registry.updateLastVisitedURL(url, for: app.id)
        }
    }

    private func handleDeepLink(_ url: URL) {
        do {
            let action = try DeepLinkParser.parse(url) { appID, targetURL in
                registry.apps.first(where: { $0.id == appID })?.manifest.isInScope(targetURL) ?? false
            }
            switch action {
            case .launcher:
                activeSession = nil
            case .switcher:
                showingSwitcher = true
            case .openApp(let appID):
                if let app = registry.apps.first(where: { $0.id == appID }) {
                    openApp(app)
                }
            case .openPath(let appID, let path):
                if let app = registry.apps.first(where: { $0.id == appID }) {
                    openApp(app)
                    if let base = URL(string: app.manifest.startUrl),
                       var components = URLComponents(url: base, resolvingAgainstBaseURL: false) {
                        components.path = path
                        if let target = components.url {
                            activeSession?.webView.load(URLRequest(url: target))
                        }
                    }
                }
            case .openURL(let appID, let targetURL):
                if let app = registry.apps.first(where: { $0.id == appID }) {
                    openApp(app)
                    activeSession?.webView.load(URLRequest(url: targetURL))
                }
            }
        } catch {
            logBuffer.append(category: "DEEPLINK", message: "Failed: \(error)")
        }
    }
}
