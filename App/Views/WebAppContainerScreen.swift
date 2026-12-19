import SwiftUI
import SafariServices
import WebKit
import RuntimeCore

struct WebAppContainerScreen: View {
    @ObservedObject var session: WebAppSession
    let onBackToLauncher: () -> Void
    let onOpenSwitcher: () -> Void

    @State private var showToolbarInFullscreen = false
    @State private var shareFileURL: URL?

    private var isFullscreen: Bool {
        session.app.manifest.displayMode == .fullscreen
    }

    var body: some View {
        VStack(spacing: 0) {
            if !isFullscreen || showToolbarInFullscreen {
                toolbarView
            }

            if session.isLoading {
                ProgressView(value: session.estimatedProgress)
                    .progressViewStyle(.linear)
            }

            ZStack {
                // .id(session.app.id) forces SwiftUI to swap the WKWebView when switching apps.
                WebViewRepresentable(webView: session.webView)
                    .id(session.app.id)

                if session.didTerminateTooOften {
                    crashRecoveryOverlay
                }

                if isFullscreen && !showToolbarInFullscreen {
                    VStack {
                        Spacer()
                        HStack {
                            Spacer()
                            Button {
                                withAnimation(.easeInOut(duration: 0.2)) {
                                    showToolbarInFullscreen = true
                                }
                            } label: {
                                Image(systemName: "ellipsis.circle.fill")
                                    .font(.title2)
                                    .padding(10)
                                    .background(.ultraThinMaterial, in: Capsule())
                            }
                            .padding(.trailing, 14)
                            .padding(.bottom, 18)
                        }
                    }
                }

                if let downloadedURL = session.downloadedFileURL {
                    VStack {
                        Spacer()
                        downloadBanner(for: downloadedURL)
                            .padding()
                    }
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
        }
        .sheet(item: Binding(
            get: { session.externalSafariURL.map(IdentifiableURL.init) },
            set: { if $0 == nil { session.externalSafariURL = nil } }
        )) { item in
            SafariView(url: item.url)
        }
        .sheet(isPresented: Binding(
            get: { session.popupWebView != nil },
            set: { if !$0 { session.popupWebView = nil } }
        )) {
            if let popup = session.popupWebView {
                NavigationStack {
                    WebViewRepresentable(webView: popup)
                        .navigationTitle(popup.url?.host ?? "Login")
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button("Tutup") { session.popupWebView = nil }
                            }
                        }
                }
            }
        }
        .sheet(item: Binding(
            get: { shareFileURL.map(IdentifiableURL.init) },
            set: { if $0 == nil { shareFileURL = nil } }
        )) { item in
            ActivityShareSheet(items: [item.url])
        }
    }

    private var toolbarView: some View {
        HStack(spacing: 12) {
            Button(action: onBackToLauncher) {
                Image(systemName: "square.grid.2x2")
            }

            Button {
                session.webView.goBack()
            } label: {
                Image(systemName: "chevron.left")
            }
            .disabled(!session.canGoBack)

            Button {
                session.webView.goForward()
            } label: {
                Image(systemName: "chevron.right")
            }
            .disabled(!session.canGoForward)

            Text(session.currentTitle)
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
                .frame(maxWidth: .infinity)

            Button(action: onOpenSwitcher) {
                Image(systemName: "square.stack")
            }

            Button {
                session.reload()
            } label: {
                Image(systemName: "arrow.clockwise")
            }

            Menu {
                if let url = session.currentURL ?? URL(string: session.app.manifest.startUrl) {
                    Button {
                        session.externalSafariURL = url
                    } label: {
                        Label("Buka di Safari", systemImage: "safari")
                    }
                    Button {
                        shareFileURL = url
                    } label: {
                        Label("Bagikan Tautan", systemImage: "square.and.arrow.up")
                    }
                }
                if isFullscreen {
                    Button {
                        withAnimation { showToolbarInFullscreen = false }
                    } label: {
                        Label("Sembunyikan Toolbar", systemImage: "arrow.up.left.and.arrow.down.right")
                    }
                }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.ultraThinMaterial)
    }

    private var crashRecoveryOverlay: some View {
        VStack(spacing: 16) {
            Image(systemName: "exclamationmark.triangle")
                .font(.largeTitle)
                .foregroundStyle(.orange)
            Text("Halaman berhenti merespons")
                .font(.headline)
            HStack(spacing: 12) {
                Button("Muat Ulang") {
                    session.reload()
                }
                .buttonStyle(.borderedProminent)

                Button("Buka dari Awal") {
                    session.loadStartURL()
                }
                .buttonStyle(.bordered)
            }
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.background)
    }

    private func downloadBanner(for url: URL) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "arrow.down.circle.fill")
                .foregroundStyle(.green)
                .font(.title3)
            VStack(alignment: .leading, spacing: 2) {
                Text("Unduhan Selesai")
                    .font(.caption.bold())
                Text(url.lastPathComponent)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            Button("Bagikan") {
                shareFileURL = url
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)

            Button {
                session.downloadedFileURL = nil
            } label: {
                Image(systemName: "xmark")
                    .font(.caption.bold())
                    .foregroundStyle(.secondary)
            }
        }
        .padding(12)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .shadow(radius: 4)
    }
}

private struct IdentifiableURL: Identifiable {
    let url: URL
    var id: String { url.absoluteString }
}

private struct WebViewRepresentable: UIViewRepresentable {
    let webView: WKWebView

    func makeUIView(context: Context) -> WKWebView {
        webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}
}

private struct SafariView: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> SFSafariViewController {
        SFSafariViewController(url: url)
    }

    func updateUIViewController(_ uiViewController: SFSafariViewController, context: Context) {}
}

struct ActivityShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
