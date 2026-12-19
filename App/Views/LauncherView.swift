import SwiftUI
import RuntimeCore

struct LauncherView: View {
    @ObservedObject var registry: RegistryStore
    let onOpenApp: (InstalledWebApp) -> Void
    let onOpenSwitcher: () -> Void
    let onOpenDebugConsole: () -> Void
    let onOpenSettings: () -> Void

    @State private var showingAddSheet = false

    private let columns = [
        GridItem(.adaptive(minimum: 100), spacing: 16)
    ]

    var body: some View {
        NavigationStack {
            Group {
                if registry.apps.isEmpty {
                    ContentUnavailableView(
                        "Belum Ada Web App",
                        systemImage: "square.grid.2x2",
                        description: Text("Ketuk tombol + di kanan atas untuk menambahkan web app pertama Anda.")
                    )
                } else {
                    ScrollView {
                        LazyVGrid(columns: columns, spacing: 20) {
                            ForEach(registry.apps) { app in
                                Button {
                                    onOpenApp(app)
                                } label: {
                                    VStack(spacing: 8) {
                                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                                            .fill(Color.accentColor.opacity(0.15))
                                            .frame(width: 68, height: 68)
                                            .overlay {
                                                Text(String(app.manifest.name.prefix(2)).uppercased())
                                                    .font(.title2.bold())
                                                    .foregroundStyle(Color.accentColor)
                                            }
                                        Text(app.manifest.name)
                                            .font(.caption.weight(.medium))
                                            .lineLimit(2)
                                            .multilineTextAlignment(.center)
                                            .foregroundStyle(.primary)
                                    }
                                    .frame(maxWidth: .infinity)
                                }
                                .contextMenu {
                                    Button {
                                        onOpenApp(app)
                                    } label: {
                                        Label("Buka", systemImage: "arrow.up.forward.app")
                                    }

                                    Button {
                                        registry.duplicate(app)
                                    } label: {
                                        Label("Duplikasi Akun Baru", systemImage: "plus.square.on.square")
                                    }

                                    Button {
                                        Task { await registry.clearData(for: app) }
                                    } label: {
                                        Label("Bersihkan Cache & Cookie", systemImage: "trash.slash")
                                    }

                                    Divider()

                                    Button(role: .destructive) {
                                        Task { await registry.remove(app) }
                                    } label: {
                                        Label("Hapus", systemImage: "trash")
                                    }
                                }
                            }
                        }
                        .padding()
                    }
                }
            }
            .navigationTitle("WebRuntime")
            .toolbar {
                ToolbarItemGroup(placement: .topBarLeading) {
                    Button(action: onOpenSwitcher) {
                        Image(systemName: "square.stack")
                    }
                    Button(action: onOpenDebugConsole) {
                        Image(systemName: "terminal")
                    }
                    Button(action: onOpenSettings) {
                        Image(systemName: "gearshape")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showingAddSheet = true
                    } label: {
                        Image(systemName: "plus")
                    }
                }
            }
            .sheet(isPresented: $showingAddSheet) {
                AddWebAppSheet { manifest, profileGroup in
                    registry.add(manifest: manifest, profileGroup: profileGroup)
                }
            }
        }
    }
}
