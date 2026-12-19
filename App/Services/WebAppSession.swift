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
    private var pendingURLSave: Task<Void, Never>?
    private var downloadDestinations: [ObjectIdentifier: URL] = [:]

    /// Schemes that must stay inside the WebView (never handed to UIApplication.open).
    private static let internalSchemes: Set<String> = ["http", "https", "about", "blob", "data", "javascript"]

    init(
        app: InstalledWebApp,
        logBuffer: LogBuffer,
        onURLChange: @escaping (URL) -> Void
    ) {
        self.app = app
        self.logBuffer = logBuffer
        self.onURLChange = onURLChange
        self.currentTitle = app.manifest.name

        let isDesktop = app.manifest.userAgent?.lowercased() == "desktop"

        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = [.all]
        // Append a Safari token so Google/SSO providers don't reject the embedded WebView (disallowed_useragent).
        config.applicationNameForUserAgent = isDesktop
            ? "Version/17.0 Safari/605.1.15"
            : "Version/17.0 Mobile/15E148 Safari/604.1"

        if app.manifest.dataStore == .ephemeral {
            config.websiteDataStore = .nonPersistent()
        } else {
            config.websiteDataStore = WKWebsiteDataStore(forIdentifier: app.dataStoreUUID)
        }

        let prefs = WKWebpagePreferences()
        prefs.preferredContentMode = isDesktop ? .desktop : .mobile
        config.defaultWebpagePreferences = prefs

        let wv = WKWebView(frame: .zero, configuration: config)
        wv.allowsBackForwardNavigationGestures = true
        if let customUA = app.manifest.userAgent,
           !["mobile", "desktop"].contains(customUA.lowercased()) {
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
        recentCrashTimestamps.removeAll()
        webView.reload()
    }

    func loadStartURL() {
        didTerminateTooOften = false
        recentCrashTimestamps.removeAll()
        if let url = URL(string: app.manifest.startUrl) {
            webView.load(URLRequest(url: url))
        }
    }

    func load(_ url: URL) {
        webView.load(URLRequest(url: url))
    }

    /// Immediately persists the current URL (used before hibernation / app backgrounding).
    func persistCurrentURL() {
        pendingURLSave?.cancel()
        pendingURLSave = nil
        if let url = webView.url, Self.isPersistable(url) {
            onURLChange(url)
        }
    }

    func stopAndRelease() {
        persistCurrentURL()
        observations.forEach { $0.invalidate() }
        observations.removeAll()
        webView.stopLoading()
        webView.navigationDelegate = nil
        webView.uiDelegate = nil
        popupWebView = nil
    }

    private static func isPersistable(_ url: URL) -> Bool {
        let scheme = url.scheme?.lowercased()
        return scheme == "http" || scheme == "https"
    }

    /// Trailing debounce: the LAST url within the window is always saved (covers SPA pushState navigation).
    private func scheduleURLSave(_ url: URL) {
        guard Self.isPersistable(url) else { return }
        pendingURLSave?.cancel()
        pendingURLSave = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            guard !Task.isCancelled, let self else { return }
            self.onURLChange(url)
            self.pendingURLSave = nil
        }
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
                    guard let self else { return }
                    self.currentURL = wv.url
                    if let url = wv.url {
                        self.scheduleURLSave(url)
                    }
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

// MARK: - Navigation

extension WebAppSession: WKNavigationDelegate {
    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
    ) {
        guard let url = navigationAction.request.url else {
            decisionHandler(.allow)
            return
        }

        let scheme = url.scheme?.lowercased() ?? ""
        if !Self.internalSchemes.contains(scheme) {
            // myruntime://, mailto:, tel:, sms:, other app schemes
            logBuffer.append(category: "NAV", message: "[\(app.id)] External scheme: \(scheme)")
            UIApplication.shared.open(url)
            decisionHandler(.cancel)
            return
        }

        if navigationAction.shouldPerformDownload {
            decisionHandler(.download)
            return
        }

        if (scheme == "http" || scheme == "https"),
           navigationAction.navigationType == .linkActivated,
           navigationAction.targetFrame?.isMainFrame ?? true,
           !app.manifest.isInScope(url) {
            logBuffer.append(category: "SCOPE", message: "[\(app.id)] Out-of-scope -> Safari: \(url.absoluteString)")
            externalSafariURL = url
            decisionHandler(.cancel)
            return
        }

        decisionHandler(.allow)
    }

    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationResponse: WKNavigationResponse,
        decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void
    ) {
        decisionHandler(navigationResponse.canShowMIMEType ? .allow : .download)
    }

    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
        download.delegate = self
    }

    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
        download.delegate = self
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        logBuffer.append(category: "NAV", message: "[\(app.id)] didFail: \(error.localizedDescription)")
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        logBuffer.append(category: "NAV", message: "[\(app.id)] didFailProvisional: \(error.localizedDescription)")
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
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

// MARK: - Popups (OAuth / target=_blank)

extension WebAppSession: WKUIDelegate {
    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        if let url = navigationAction.request.url,
           let scheme = url.scheme?.lowercased(),
           scheme == "http" || scheme == "https" {
            let inScope = app.manifest.isInScope(url)
            if !inScope && !WebAppManifest.isKnownAuthHost(url) {
                // Ordinary target=_blank link to an external site.
                logBuffer.append(category: "SCOPE", message: "[\(app.id)] _blank out-of-scope -> Safari: \(url.absoluteString)")
                externalSafariURL = url
                return nil
            }
            if inScope && navigationAction.navigationType == .linkActivated {
                // In-scope target=_blank link: keep it in the same container.
                webView.load(navigationAction.request)
                return nil
            }
        }

        // OAuth / window.open popup: MUST reuse WebKit's configuration to keep cookies & window.opener.
        let popup = WKWebView(frame: .zero, configuration: configuration)
        popup.uiDelegate = self
        logBuffer.append(category: "POPUP", message: "[\(app.id)] Opened popup: \(navigationAction.request.url?.absoluteString ?? "about:blank")")
        popupWebView = popup
        return popup
    }

    func webViewDidClose(_ webView: WKWebView) {
        if webView == popupWebView {
            logBuffer.append(category: "POPUP", message: "[\(app.id)] Popup closed by window.close()")
            popupWebView = nil
        }
    }
}

// MARK: - Downloads

extension WebAppSession: WKDownloadDelegate {
    func download(
        _ download: WKDownload,
        decideDestinationUsing response: URLResponse,
        suggestedFilename: String,
        completionHandler: @escaping (URL?) -> Void
    ) {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        let appDownloads = docs.appendingPathComponent("Downloads/\(app.id)", isDirectory: true)
        try? FileManager.default.createDirectory(at: appDownloads, withIntermediateDirectories: true)

        let safeName = suggestedFilename.isEmpty ? "download" : suggestedFilename
        var destination = appDownloads.appendingPathComponent(safeName)
        let baseName = destination.deletingPathExtension().lastPathComponent
        let ext = destination.pathExtension
        var counter = 1
        while FileManager.default.fileExists(atPath: destination.path) {
            let numbered = ext.isEmpty ? "\(baseName)-\(counter)" : "\(baseName)-\(counter).\(ext)"
            destination = appDownloads.appendingPathComponent(numbered)
            counter += 1
        }
        downloadDestinations[ObjectIdentifier(download)] = destination
        logBuffer.append(category: "DOWNLOAD", message: "[\(app.id)] Started: \(destination.lastPathComponent)")
        completionHandler(destination)
    }

    func downloadDidFinish(_ download: WKDownload) {
        guard let url = downloadDestinations.removeValue(forKey: ObjectIdentifier(download)) else { return }
        logBuffer.append(category: "DOWNLOAD", message: "[\(app.id)] Finished: \(url.lastPathComponent)")
        downloadedFileURL = url
    }

    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        downloadDestinations.removeValue(forKey: ObjectIdentifier(download))
        logBuffer.append(category: "DOWNLOAD", message: "[\(app.id)] Failed: \(error.localizedDescription)")
    }
}
