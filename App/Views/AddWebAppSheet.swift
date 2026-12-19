import SwiftUI
import RuntimeCore

/// Form for adding a new web app or editing an existing one's configuration.
struct AddWebAppSheet: View {
    @Environment(\.dismiss) private var dismiss
    let existing: InstalledWebApp?
    let onSave: (WebAppManifest, String?) -> Void

    @State private var name: String
    @State private var urlString: String
    @State private var scopeText: String
    @State private var userAgentMode: String
    @State private var displayMode: WebAppDisplayMode
    @State private var profileGroup: String
    @State private var errorMessage: String?

    init(existing: InstalledWebApp? = nil, onSave: @escaping (WebAppManifest, String?) -> Void) {
        self.existing = existing
        self.onSave = onSave
        let m = existing?.manifest
        _name = State(initialValue: m?.name ?? "")
        _urlString = State(initialValue: m?.startUrl ?? "https://")
        _scopeText = State(initialValue: m?.scope.joined(separator: ", ") ?? "")
        let ua = m?.userAgent?.lowercased() ?? "mobile"
        _userAgentMode = State(initialValue: ua == "desktop" ? "desktop" : "mobile")
        _displayMode = State(initialValue: m?.displayMode ?? .standalone)
        _profileGroup = State(initialValue: existing?.profileGroup ?? "")
    }

    private var isEditing: Bool { existing != nil }

    var body: some View {
        NavigationStack {
            Form {
                Section("Informasi Aplikasi") {
                    TextField("Nama (mis. GitHub)", text: $name)
                    TextField("URL Awal (https://...)", text: $urlString)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }

                Section {
                    TextField("Scope (pisahkan koma, opsional)", text: $scopeText)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Picker("Mode User-Agent", selection: $userAgentMode) {
                        Text("Mobile").tag("mobile")
                        Text("Desktop").tag("desktop")
                    }
                    Picker("Tampilan", selection: $displayMode) {
                        Text("Standalone (toolbar)").tag(WebAppDisplayMode.standalone)
                        Text("Fullscreen").tag(WebAppDisplayMode.fullscreen)
                    }
                } header: {
                    Text("Scope & Tampilan")
                } footer: {
                    Text("Contoh scope: github.com, *.github.com. Tautan di luar scope dibuka di Safari.")
                }

                Section {
                    if isEditing {
                        LabeledContent("Grup Profil", value: existing?.profileGroup ?? "Terisolasi")
                    } else {
                        TextField("Grup Profil (kosong = terisolasi)", text: $profileGroup)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    }
                } header: {
                    Text("Profil Sesi / Login Google")
                } footer: {
                    Text("Web app dengan nama grup yang sama berbagi cookie & login (mis. satu akun Google). Tidak bisa diubah setelah dibuat.")
                }

                if let errorMessage {
                    Section {
                        Text(errorMessage)
                            .foregroundStyle(.red)
                            .font(.caption)
                    }
                }
            }
            .navigationTitle(isEditing ? "Edit Konfigurasi" : "Tambah Web App")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Batal") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Simpan") { save() }
                }
            }
        }
    }

    private func save() {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedURL = urlString.trimmingCharacters(in: .whitespacesAndNewlines)

        let appID: String
        if let existing {
            appID = existing.manifest.id
        } else {
            let slug = trimmedName.lowercased()
                .replacingOccurrences(of: "[^a-z0-9]+", with: "-", options: .regularExpression)
                .trimmingCharacters(in: CharacterSet(charactersIn: "-"))
            appID = slug.isEmpty ? "webapp" : slug
        }

        var scopes = scopeText
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            .filter { !$0.isEmpty }
        if scopes.isEmpty, let host = URL(string: trimmedURL)?.host?.lowercased() {
            scopes = [host]
        }

        let base = existing?.manifest
        let manifest = WebAppManifest(
            manifestVersion: base?.manifestVersion ?? 1,
            minRuntimeVersion: base?.minRuntimeVersion ?? "1.0.0",
            id: appID,
            name: trimmedName,
            type: base?.type ?? .remote,
            startUrl: trimmedURL,
            scope: scopes,
            dataStore: base?.dataStore ?? .isolated,
            userAgent: userAgentMode,
            displayMode: displayMode,
            permissions: base?.permissions
        )

        do {
            try manifest.validate()
            let trimmedGroup = profileGroup.trimmingCharacters(in: .whitespacesAndNewlines)
            onSave(manifest, trimmedGroup.isEmpty ? nil : trimmedGroup)
            dismiss()
        } catch {
            errorMessage = "\(error)"
        }
    }
}
