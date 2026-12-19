import SwiftUI
import RuntimeCore

@main
struct RuntimeApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var registry: RegistryStore
    @StateObject private var pool: WebAppSessionPool
    @StateObject private var signingReminder = SigningReminderService()
    @State private var activeSession: WebAppSession?
    @State private var showingSwitcher = false
    @State private var showingDebugConsole = false
    @State private var showingSettings = false
    private let logBuffer: LogBuffer

    init() {
        let buffer = LogBuffer()
        self.logBuffer = buffer
        _registry = StateObject(wrappedValue: RegistryStore(logBuffer: buffer))
        _pool = StateObject(wrappedValue: WebAppSessionPool(logBuffer: buffer))
    }

    var body: some Scene {
        WindowGroup {
            Group {
                if let session = activeSession {
                    WebAppContainerScreen(
                        session: session,
                        onBackToLauncher: {
                            Task {
                                session.persistCurrentURL()
                                await pool.captureSnapshot(of: session)
                                activeSession = nil
                            }
                        },
                        onOpenSwitcher: {
                            Task {
                                session.persistCurrentURL()
                                await pool.captureSnapshot(of: session)
                                showingSwitcher = true
                            }
                        }
                    )
                } else {
                    LauncherView(
                        registry: registry,
                        onOpenApp: { app in openApp(app) },
                        onRemoveApp: { app in removeApp(app) },
                        onAppConfigChanged: { app in resetSessionIfLoaded(app) },
                        onOpenSwitcher: { showingSwitcher = true },
                        onOpenDebugConsole: { showingDebugConsole = true },
                        onOpenSettings: { showingSettings = true }
                    )
                }
            }
            .sheet(isPresented: $showingSwitcher) {
                AppSwitcherView(registry: registry, pool: pool) { app in
                    openApp(app)
                }
            }
            .sheet(isPresented: $showingDebugConsole) {
                DebugConsoleView(logBuffer: logBuffer)
            }
            .sheet(isPresented: $showingSettings) {
                SettingsView(
                    registry: registry,
                    pool: pool,
                    signingReminder: signingReminder
                )
            }
            .onOpenURL { url in
                handleDeepLink(url)
            }
            .onChange(of: scenePhase) { _, newPhase in
                switch newPhase {
                case .active:
                    signingReminder.rescheduleReminders()
                case .background:
                    activeSession?.persistCurrentURL()
                default:
                    break
                }
            }
        }
    }

    private func openApp(_ app: InstalledWebApp) {
        if let current = activeSession, current.app.id != app.id {
            current.persistCurrentURL()
        }
        registry.markOpened(app.id)
        let latest = registry.app(withID: app.id) ?? app
        activeSession = pool.session(for: latest) { url in
            registry.updateLastVisitedURL(url, for: app.id)
        }
    }

    private func removeApp(_ app: InstalledWebApp) {
        if activeSession?.app.id == app.id {
            activeSession = nil
        }
        pool.removeApp(app.id)
        Task {
            await registry.remove(app)
        }
    }

    private func resetSessionIfLoaded(_ app: InstalledWebApp) {
        let wasActive = activeSession?.app.id == app.id
        pool.closeSession(for: app.id)
        if wasActive {
            activeSession = nil
        }
    }

    private func handleDeepLink(_ url: URL) {
        do {
            let action = try DeepLinkParser.parse(url) { appID, targetURL in
                registry.app(withID: appID)?.manifest.isInScope(targetURL) ?? false
            }
            switch action {
            case .launcher:
                activeSession?.persistCurrentURL()
                activeSession = nil
            case .switcher:
                showingSwitcher = true
            case .openApp(let appID):
                if let app = registry.app(withID: appID) {
                    openApp(app)
                }
            case .openPath(let appID, let path):
                if let app = registry.app(withID: appID) {
                    openApp(app)
                    if let target = app.manifest.resolveURL(path: path) {
                        activeSession?.load(target)
                    }
                }
            case .openURL(let appID, let targetURL):
                if let app = registry.app(withID: appID) {
                    openApp(app)
                    activeSession?.load(targetURL)
                }
            }
        } catch {
            logBuffer.append(category: "DEEPLINK", message: "Failed: \(error)")
        }
    }
}
