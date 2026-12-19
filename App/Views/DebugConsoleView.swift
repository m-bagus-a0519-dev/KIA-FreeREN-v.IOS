import SwiftUI
import UIKit
import RuntimeCore

struct DebugConsoleView: View {
    @Environment(\.dismiss) private var dismiss
    let logBuffer: LogBuffer
    @State private var entries: [LogEntry] = []
    @State private var copied = false
    @State private var exportURL: URL?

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
                    Button {
                        exportLogs()
                    } label: {
                        Image(systemName: "square.and.arrow.up")
                    }
                    Button("Bersihkan", role: .destructive) {
                        logBuffer.clear()
                        entries = []
                    }
                }
            }
            .sheet(isPresented: Binding(
                get: { exportURL != nil },
                set: { if !$0 { exportURL = nil } }
            )) {
                if let url = exportURL {
                    ActivityShareSheet(items: [url])
                }
            }
            .onAppear {
                entries = logBuffer.allEntries().reversed()
            }
        }
    }

    private func exportLogs() {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("webruntime-logs-\(formatter.string(from: Date())).txt")
        let text = logBuffer.exportText()
        if (try? text.write(to: url, atomically: true, encoding: .utf8)) != nil {
            exportURL = url
        }
    }
}
