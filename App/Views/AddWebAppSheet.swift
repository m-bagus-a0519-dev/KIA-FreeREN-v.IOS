import SwiftUI
import RuntimeCore

struct AddWebAppSheet: View {
    @Environment(\.dismiss) private var dismiss
    let onAdd: (WebAppManifest, String?) -> Void

    @State private var name = ""
    @State private var urlString = "https://"
    @State private var scopeText = ""
    @State private var userAgentMode = "mobile"
    @State private var profileGroup = ""
    @State private var errorMessage: String?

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

                Section("Scope & Tampilan") {
                    TextField("Scope (pisahkan koma, opsional)", text: $scopeText)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Picker("Mode User-Agent", selection: $userAgentMode) {
                        Text("Mobile").tag("mobile")
                        Text("Desktop").tag("desktop")
                    }
                }

                Section("Profil Sesi / Login Google (Opsional)") {
                    TextField("Grup Profil (kosong = terisolasi penuh)", text: $profileGroup)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }

                if let errorMessage {
                    Section {
                        Text(errorMessage)
                            .foregroundStyle(.red)
                            .font(.caption)
                    }
                }
            }
            .navigationTitle("Tambah Web App")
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
        let slug = trimmedName.lowercased()
            .replacingOccurrences(of: "[^a-z0-9]+", with: "-", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        let appID = slug.isEmpty ? "webapp" : slug

        var scopes = scopeText
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        if scopes.isEmpty, let host = URL(string: trimmedURL)?.host {
            scopes = [host]
        }

        let manifest = WebAppManifest(
            id: appID,
            name: trimmedName,
            type: .remote,
            startUrl: trimmedURL,
            scope: scopes,
            userAgent: userAgentMode
        )

        do {
            try manifest.validate()
            let trimmedGroup = profileGroup.trimmingCharacters(in: .whitespacesAndNewlines)
            onAdd(manifest, trimmedGroup.isEmpty ? nil : trimmedGroup)
            dismiss()
        } catch {
            errorMessage = "\(error)"
        }
    }
}
