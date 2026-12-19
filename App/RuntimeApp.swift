import SwiftUI
import RuntimeCore

@main
struct RuntimeApp: App {
    var body: some Scene {
        WindowGroup {
            VStack(spacing: 12) {
                Image(systemName: "globe")
                    .font(.largeTitle)
                Text("WebAppRuntime")
                    .font(.title2.bold())
                Text("RuntimeCore v\(RuntimeCoreInfo.version)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding()
        }
    }
}
