import SwiftUI

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var pool: WebAppSessionPool
    @ObservedObject var signingReminder: SigningReminderService
    @State private var lruCapacity: Int = 4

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

                Section("Pengingat Signing 7 Hari (SideStore)") {
                    HStack {
                        Text("Sisa Masa Aktif")
                        Spacer()
                        Text("\(signingReminder.daysRemaining) hari")
                            .foregroundStyle(signingReminder.daysRemaining <= 2 ? .orange : .secondary)
                    }

                    Button("Reset Hitungan 7 Hari") {
                        signingReminder.resetSevenDayTimer()
                    }
                }
            }
            .navigationTitle("Pengaturan")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Selesai") { dismiss() }
                }
            }
        }
    }
}
