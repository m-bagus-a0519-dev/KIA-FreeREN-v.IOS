import SwiftUI
import UniformTypeIdentifiers
import RuntimeCore

extension UTType {
    static let wappPackage = UTType(importedAs: "local.personal.webruntime.wapp", conformingTo: .zip)
}

struct LauncherView: View {
    @ObservedObject var registry: RegistryStore
    let onOpenApp: (InstalledWebApp) -> Void
    let onRemoveApp: (InstalledWebApp) -> Void
    let onAppConfigChanged: (InstalledWebApp) -> Void
    let onOpenSwitcher: () -> Void
    let onOpenDebugConsole: () -> Void
    let onOpenSettings: () -> Void

    @State private var showingAddSheet = false
    @State private var showingImporter = false
    @State private var editingApp: InstalledWebApp?
    @State private var pendingDeletion: InstalledWebApp?
    @State private var alertMessage: String?

    private let columns = [GridItem(.adaptive(minimum: 96), spacing: 16)]

    var body: some View {
        NavigationStack {
            Group {
                if registry.apps.isEmpty {
                    ContentUnavailableView {
                        Label("Belum Ada Web App", systemImage: "square.grid.2x2")
                    } description: {
                        Text("Tambahkan web app secara manual atau impor paket .wapp.")
                    } actions: {
                        Button("Tambah Web App") { showingAddSheet = true }
                            .buttonStyle(.borderedProminent)
                        Button("Impor Paket .wapp") { showingImporter = true }
                    }
                } else {
                    ScrollView {
                        LazyVGrid(columns: columns, spacing: 20) {
                            ForEach(registry.apps) { app in
                                appCell(app)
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
                    .accessibilityLabel("App Switcher")
                    Button(action: onOpenDebugConsole) {
                        Image(systemName: "terminal")
                    }
                    .accessibilityLabel("Debug Console")
                    Button(action: onOpenSettings) {
                        Image(systemName: "gearshape")
                    }
                    .accessibilityLabel("Pengaturan")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button {
                            showingAddSheet = true
                        } label: {
                            Label("Tambah Web App Cepat", systemImage: "plus.app")
                        }
                        Button {
                            showingImporter = true
                        } label: {
                            Label("Impor Paket .wapp", systemImage: "square.and.arrow.down")
                        }
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("Tambah")
                }
            }
            .sheet(isPresented: $showingAddSheet) {
                AddWebAppSheet { manifest, profileGroup in
                    registry.add(manifest: manifest, profileGroup: profileGroup)
                }
            }
            .sheet(item: $editingApp) { app in
                AddWebAppSheet(existing: app) { manifest, _ in
                    registry.updateManifest(manifest, for: app.id)
                    if let updated = registry.app(withID: app.id) {
                        onAppConfigChanged(updated)
                    }
                }
            }
            .fileImporter(
                isPresented: $showingImporter,
                allowedContentTypes: [.wappPackage, .zip, .folder],
                allowsMultipleSelection: false
            ) { result in
                handleImport(result)
            }
            .confirmationDialog(
                "Hapus web app ini?",
                isPresented: Binding(
                    get: { pendingDeletion != nil },
                    set: { if !$0 { pendingDeletion = nil } }
                ),
                titleVisibility: .visible,
                presenting: pendingDeletion
            ) { app in
                Button("Hapus \(app.manifest.name)", role: .destructive) {
                    onRemoveApp(app)
                }
            } message: { _ in
                Text("Konfigurasi dan data login (cookie) aplikasi ini akan dihapus.")
            }
            .alert(
                "WebRuntime",
                isPresented: Binding(
                    get: { alertMessage != nil },
                    set: { if !$0 { alertMessage = nil } }
                )
            ) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(alertMessage ?? "")
            }
        }
    }

    @ViewBuilder
    private func appCell(_ app: InstalledWebApp) -> some View {
        Button {
            onOpenApp(app)
        } label: {
            VStack(spacing: 8) {
                AppIconView(app: app, image: registry.icon(for: app))
                Text(app.manifest.name)
                    .font(.caption.weight(.medium))
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.primary)
                if let group = app.profileGroup {
                    Text(group)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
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
                editingApp = app
            } label: {
                Label("Edit Konfigurasi", systemImage: "slider.horizontal.3")
            }
            Button {
                registry.duplicate(app)
            } label: {
                Label("Duplikasi Akun Baru", systemImage: "plus.square.on.square")
            }
            Button {
                Task {
                    await registry.clearData(for: app)
                    onAppConfigChanged(app)
                }
            } label: {
                Label("Bersihkan Cache & Cookie", systemImage: "trash.slash")
            }
            Divider()
            Button(role: .destructive) {
                pendingDeletion = app
            } label: {
                Label("Hapus", systemImage: "trash")
            }
        }
    }

    private func handleImport(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            guard let url = urls.first else { return }
            do {
                let entry = try registry.importPackage(from: url)
                alertMessage = "Berhasil mengimpor \(entry.manifest.name)."
            } catch {
                alertMessage = "Gagal mengimpor paket: \(error.localizedDescription)"
            }
        case .failure(let error):
            alertMessage = "Gagal membuka file: \(error.localizedDescription)"
        }
    }
}

struct AppIconView: View {
    let app: InstalledWebApp
    let image: UIImage?
    var size: CGFloat = 68

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                Color.accentColor.opacity(0.15)
                    .overlay {
                        Text(String(app.manifest.name.prefix(2)).uppercased())
                            .font(.system(size: size * 0.32, weight: .bold))
                            .foregroundStyle(Color.accentColor)
                    }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.23, style: .continuous))
    }
}
