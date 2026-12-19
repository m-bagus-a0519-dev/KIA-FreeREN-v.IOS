import SwiftUI
import RuntimeCore

@main
struct RuntimeApp: App {
    @StateObject private var registry: RegistryStore
    @State private var activeSession: WebAppSession?
    private let logBuffer: LogBuffer

    init() {
        let buffer = LogBuffer()
        self.logBuffer = buffer
        _registry = StateObject(wrappedValue: RegistryStore(logBuffer: buffer))
    }

    var body: some Scene {
        WindowGroup {
            if let session = activeSession {
                WebAppContainerScreen(session: session) {
                    activeSession = nil
                }
            } else {
                LauncherView(registry: registry) { app in
                    activeSession = WebAppSession(app: app, logBuffer: logBuffer) { url in
                        registry.updateLastVisitedURL(url, for: app.id)
                    }
                }
            }
        }
    }
}
