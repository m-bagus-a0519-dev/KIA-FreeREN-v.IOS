import SwiftUI

struct AppSwitcherView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var registry: RegistryStore
    @ObservedObject var pool: WebAppSessionPool
    let onSelectApp: (InstalledWebApp) -> Void

    private let columns = [
        GridItem(.flexible(), spacing: 16),
        GridItem(.flexible(), spacing: 16)
    ]

    var body: some View {
        NavigationStack {
            Group {
                if registry.apps.isEmpty {
                    ContentUnavailableView(
                        "Belum Ada Web App",
                        systemImage: "square.stack",
                        description: Text("Tambahkan web app di Launcher untuk mulai menggunakan Switcher.")
                    )
                } else {
                    ScrollView {
                        LazyVGrid(columns: columns, spacing: 16) {
                            ForEach(registry.apps) { app in
                                let isActive = pool.activeSessionIDs.contains(app.id)
                                VStack(alignment: .leading, spacing: 8) {
                                    HStack(spacing: 6) {
                                        Circle()
                                            .fill(isActive ? Color.green : Color.gray)
                                            .frame(width: 8, height: 8)
                                        Text(app.manifest.name)
                                            .font(.caption.weight(.semibold))
                                            .lineLimit(1)
                                        Spacer()
                                        if isActive {
                                            Button {
                                                pool.closeSession(for: app.id)
                                            } label: {
                                                Image(systemName: "xmark.circle.fill")
                                                    .foregroundStyle(.secondary)
                                            }
                                        }
                                    }

                                    Button {
                                        dismiss()
                                        onSelectApp(app)
                                    } label: {
                                        Group {
                                            if let snapshot = pool.snapshots[app.id] {
                                                Image(uiImage: snapshot)
                                                    .resizable()
                                                    .scaledToFill()
                                            } else {
                                                Rectangle()
                                                    .fill(Color.secondary.opacity(0.12))
                                                    .overlay {
                                                        VStack(spacing: 6) {
                                                            AppIconView(app: app, image: registry.icon(for: app), size: 40)
                                                            Text(isActive ? "Aktif di RAM" : "Tidur")
                                                                .font(.caption2)
                                                                .foregroundStyle(.secondary)
                                                        }
                                                    }
                                            }
                                        }
                                        .frame(height: 160)
                                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                    }
                                }
                                .padding(10)
                                .background(Color(.secondarySystemBackground))
                                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            }
                        }
                        .padding()
                    }
                }
            }
            .navigationTitle("App Switcher")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Tutup") { dismiss() }
                }
            }
        }
    }
}
