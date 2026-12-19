import Foundation
import WebKit
import SwiftUI
import RuntimeCore

@MainActor
final class WebAppSession: NSObject, ObservableObject {
    let app: InstalledWebApp
    let webView: WKWebView

    @Published var currentTitle: String
    @Published var currentURL: URL?
    @Published var isLoading = false
    @Published var estimatedProgress: Double = 0
    @Published var canGoBack = false
    @Published var canGoForward = false
    @Published var externalSafariURL: URL?
    @Published var popupWebView: WKWebView?
    @Published var downloadedFileURL: URL?
    @Published var didTerminateTooOften = false

    private let logBuffer: LogBuffer
    private let onURLChange: (URL) -> Void
    private var observations: [NSKeyValueObservation] = []
    private var recentCrashTimestamps: [Date] = []
    private var lastSavedURLAt: Date = .distantPast

    init(
        app: InstalledWebApp,
        logBuffer: LogBuffer,
        onURLChange: @escaping (URL) -> Void
    ) {
        self.app = app
        self.logBuffer = logBuffer
        self.onURLChange = onURLChange
        self.currentTitle = app.manifest.name

        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = [.all]

        if app.manifest.dataStore == .ephemeral {
            config.websiteDataStore = .nonPersistent()
        } else {
            config.websiteDataStore = WKWebsiteDataStore(forIdentifier: app.dataStoreUUID)
        }

        let prefs = WKWebpagePreferences()
        if app.manifest.userAgent?.lowercased() == "desktop" {
            prefs.preferredContentMode = .desktop
        } else {
            prefs.preferredContentMode = .mobile
        }
        config.defaultWebpagePreferences = prefs

        let wv = WKWebView(frame: .zero, configuration: config)
        wv.allowsBackForwardNavigationGestures = true
        if let customUA = app.manifest.userAgent,
           customUA.lowercased() != "mobile",
           customUA.lowercased() != "desktop" {
            wv.customUserAgent = customUA
        }
        self.webView = wv

        super.init()

        wv.navigationDelegate = self
        wv.uiDelegate = self
        setupObservers()

        if let initialURL = app.lastVisitedURL ?? URL(string: app.manifest.startUrl) {
            wv.load(URLRequest(url: initialURL))
        }
    }

    func reload() {
        didTerminateTooOften = false
        webView.reload()
    }

    func loadStartURL() {
        didTerminateTooOften = false
        if let url = URL(string: app.manifest.startUrl) {
            webView.load(URLRequest(url: url))
        }
    }

    func stopAndRelease() {
        observations.forEach { $0.invalidate() }
        observations.removeAll()
        webView.stopLoading()
        webView.navigationDelegate = nil
        webView.uiDelegate = nil
    }

    private func setupObservers() {
        observations = [
            webView.observe(\.title, options: [.new]) { [weak self] wv, _ in
                Task { @MainActor [weak self] in
                    if let title = wv.title, !title.isEmpty {
                        self?.currentTitle = title
                    }
                }
            },
            webView.observe(\.url, options: [.new]) { [weak self] wv, _ in
                Task { @MainActor [weak self] in
                    self?.currentURL = wv.url
                }
            },
            webView.observe(\.isLoading, options: [.new]) { [weak self] wv, _ in
                Task { @MainActor [weak self] in
                    self?.isLoading = wv.isLoading
                }
            },
            webView.observe(\.estimatedProgress, options: [.new]) { [weak self] wv, _ in
                Task { @MainActor [weak self] in
                    self?.estimatedProgress = wv.estimatedProgress
                }
            },
            webView.observe(\.canGoBack, options: [.new]) { [weak self] wv, _ in
                Task { @MainActor [weak self] in
                    self?.canGoBack = wv.canGoBack
                }
            },
            webView.observe(\.canGoForward, options: [.new]) { [weak self] wv, _ in
                Task { @MainActor [weak self] in
                    self?.canGoForward = wv.canGoForward
                }
            }
        ]
    }
}

extension WebAppSession: WKNavigationDelegate {
    nonisolated func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
    ) {
        guard let url = navigationAction.request.url else {
            decisionHandler(.allow)
            return
        }

        let scheme = url.scheme?.lowercased() ?? ""
        if scheme != "http" && scheme != "https" {
            Task { @MainActor in
                UIApplication.shared.open(url)
            }
            decisionHandler(.cancel)
            return
        }

        if navigationAction.shouldPerformDownload {
            decisionHandler(.download)
            return
        }

        if navigationAction.navigationType == .linkActivated {
            if app.manifest.isInScope(url) {
                decisionHandler(.allow)
            } else {
                Task { @MainActor in
                    logBuffer.append(category: "SCOPE", message: "[\(app.id)] Out-of-scope -> Safari: \(url.absoluteString)")
                    externalSafariURL = url
                }
                decisionHandler(.cancel)
            }
            return
        }

        decisionHandler(.allow)
    }

    nonisolated func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationResponse: WKNavigationResponse,
        decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void
    ) {
        if !navigationResponse.canShowMIMEType {
            decisionHandler(.download)
        } else {
            decisionHandler(.allow)
        }
    }

    nonisolated func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
        download.delegate = self
    }

    nonisolated func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
        download.delegate = self
    }

    nonisolated func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        Task { @MainActor in
            guard let url = webView.url else { return }
            let now = Date()
            if now.timeIntervalSince(lastSavedURLAt) >= 1.5 {
                lastSavedURLAt = now
                onURLChange(url)
            }
        }
    }

    nonisolated func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        Task { @MainActor in
            let now = Date()
            recentCrashTimestamps = recentCrashTimestamps.filter { now.timeIntervalSince($0) < 30 }
            recentCrashTimestamps.append(now)
            logBuffer.append(category: "CRASH", message: "[\(app.id)] WebContentProcessDidTerminate (count=\(recentCrashTimestamps.count))")

            if recentCrashTimestamps.count <= 2 {
                webView.reload()
            } else {
                didTerminateTooOften = true
            }
        }
    }
}

extension WebAppSession: WKUIDelegate {
    nonisolated func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        let popup = WKWebView(frame: .zero, configuration: configuration)
        popup.uiDelegate = self
        Task { @MainActor in
            logBuffer.append(category: "POPUP", message: "[\(app.id)] Opened OAuth/target=_blank popup")
            self.popupWebView = popup
        }
        return popup
    }

    nonisolated func webViewDidClose(_ webView: WKWebView) {
        Task { @MainActor in
            if webView == self.popupWebView {
                self.popupWebView = nil
            }
        }
    }
}

extension WebAppSession: WKDownloadDelegate {
    nonisolated func download(
        _ download: WKDownload,
        decideDestinationUsing response: URLResponse,
        suggestedFilename: String,
        completionHandler: @escaping (URL?) -> Void
    ) {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        let appDownloads = docs.appendingPathComponent("Downloads/\(app.id)", isDirectory: true)
        try? FileManager.default.createDirectory(at: appDownloads, withIntermediateDirectories: true)

        var destination = appDownloads.appendingPathComponent(suggestedFilename)
        var counter = 1
        let baseName = destination.deletingPathExtension().lastPathComponent
        let ext = destination.pathExtension
        while FileManager.default.fileExists(atPath: destination.path) {
            let numbered = ext.isEmpty ? "\(baseName)-\(counter)" : "\(baseName)-\(counter).\(ext)"
            destination = appDownloads.appendingPathComponent(numbered)
            counter += 1
        }
        completionHandler(destination)
    }

    nonisolated func downloadDidFinish(_ download: WKDownload) {
        Task { @MainActor in
            if let url = download.progress.fileURL {
                logBuffer.append(category: "DOWNLOAD", message: "[\(app.id)] Finished: \(url.lastPathComponent)")
                downloadedFileURL = url
            }
        }
    }
}
