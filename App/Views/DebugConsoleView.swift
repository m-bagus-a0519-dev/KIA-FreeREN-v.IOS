import SwiftUI
import UIKit
import RuntimeCore

struct DebugConsoleView: View {
    @Environment(\.dismiss) private var dismiss
    let logBuffer: LogBuffer
    @State private var entries: [LogEntry] = []
    @State private var copied = false

    var body: some View {
        NavigationStack {
            List {
                if entries.isEmpty {
                    Text("Belum ada log.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(Array(entries.enumerated()), id: \.offset) { _, entry in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text("[\(entry.category)]")
                                    .font(.caption.monospaced().bold())
                                    .foregroundStyle(.blue)
                                Spacer()
                                Text(entry.timestamp, style: .time)
                                    .font(.caption2.monospaced())
                                    .foregroundStyle(.secondary)
                            }
                            Text(entry.message)
                                .font(.caption.monospaced())
                        }
                        .padding(.vertical, 2)
                    }
                }
            }
            .navigationTitle("Debug Console")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Tutup") { dismiss() }
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button(copied ? "Disalin" : "Salin") {
                        UIPasteboard.general.string = logBuffer.exportText()
                        copied = true
                    }
                    Button("Bersihkan", role: .destructive) {
                        logBuffer.clear()
                        entries = []
                    }
                }
            }
            .onAppear {
                entries = logBuffer.allEntries().reversed()
            }
        }
    }
}
