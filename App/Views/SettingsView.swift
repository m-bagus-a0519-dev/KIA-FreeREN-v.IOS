import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var registry: RegistryStore
    @ObservedObject var pool: WebAppSessionPool
    @ObservedObject var signingReminder: SigningReminderService

    @State private var lruCapacity: Int
    @State private var exportFileURL: URL?
    @State private var showingBackupImporter = false
    @State private var alertMessage: String?

    init(
        registry: RegistryStore,
        pool: WebAppSessionPool,
        signingReminder: SigningReminderService
    ) {
        self.registry = registry
        self.pool = pool
        self.signingReminder = signingReminder
        _lruCapacity = State(initialValue: pool.capacity)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Manajemen Memori (LRU Pool)") {
                    Picker("Maksimal WebView Aktif", selection: $lruCapacity) {
                        Text("3 WebView").tag(3)
                        Text("4 WebView (Default)").tag(4)
                        Text("5 WebView").tag(5)
                    }
                    .onChange(of: lruCapacity) { _, newValue in
                        pool.setCapacity(newValue)
                    }
                }

                Section {
                    HStack {
                        Text("Sisa Masa Aktif")
                        Spacer()
                        Text("\(signingReminder.daysRemaining) hari")
                            .foregroundStyle(signingReminder.daysRemaining <= 2 ? .orange : .secondary)
                    }
                    HStack {
                        Text("Perkiraan Kedaluwarsa")
                        Spacer()
                        Text(signingReminder.expiryDate, style: .date)
                            .foregroundStyle(.secondary)
                    }
                    Button("Reset Hitungan 7 Hari") {
                        signingReminder.resetSevenDayTimer()
                    }
                } header: {
                    Text("Pengingat Signing 7 Hari (SideStore)")
                }

                Section {
                    Button {
                        if let url = registry.exportBackup() {
                            exportFileURL = url
                        } else {
                            alertMessage = "Gagal mengekspor cadangan registry.json."
                        }
                    } label: {
                        Label("Ekspor Cadangan registry.json", systemImage: "square.and.arrow.up")
                    }

                    Button {
                        showingBackupImporter = true
                    } label: {
                        Label("Impor Cadangan registry.json", systemImage: "square.and.arrow.down")
                    }
                } header: {
                    Text("Cadangan Konfigurasi")
                } footer: {
                    Text("Cadangan hanya menyimpan daftar konfigurasi web app (tidak termasuk cookie/sesi login).")
                }
            }
            .navigationTitle("Pengaturan")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Selesai") { dismiss() }
                }
            }
            .sheet(isPresented: Binding(
                get: { exportFileURL != nil },
                set: { if !$0 { exportFileURL = nil } }
            )) {
                if let url = exportFileURL {
                    ActivityShareSheet(items: [url])
                }
            }
            .fileImporter(
                isPresented: $showingBackupImporter,
                allowedContentTypes: [.json],
                allowsMultipleSelection: false
            ) { result in
                switch result {
                case .success(let urls):
                    guard let url = urls.first else { return }
                    do {
                        let count = try registry.importBackup(from: url)
                        alertMessage = "Berhasil mengimpor \(count) web app baru dari cadangan."
                    } catch {
                        alertMessage = "Gagal mengimpor cadangan: \(error.localizedDescription)"
                    }
                case .failure(let error):
                    alertMessage = "Gagal membuka file: \(error.localizedDescription)"
                }
            }
            .alert(
                "Pengaturan",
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
}
