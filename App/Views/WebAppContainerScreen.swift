import SwiftUI
import SafariServices
import WebKit

struct WebAppContainerScreen: View {
    @ObservedObject var session: WebAppSession
    let onBackToLauncher: () -> Void
    let onOpenSwitcher: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            // Thin top toolbar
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
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(.ultraThinMaterial)

            if session.isLoading {
                ProgressView(value: session.estimatedProgress)
                    .progressViewStyle(.linear)
            }

            ZStack {
                WebViewRepresentable(webView: session.webView)

                if session.didTerminateTooOften {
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
