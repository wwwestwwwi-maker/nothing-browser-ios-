import Combine
import Foundation
import UIKit
import WebKit

/// One browser tab: owns a WKWebView and mirrors its state for SwiftUI.
/// On iOS every browser runs on WebKit — there is no Chromium engine
/// available to apps, so "based on Google" means Google search/home
/// on top of the system web engine, same as Chrome for iOS.
final class BrowserTab: NSObject, ObservableObject, Identifiable {
    let id = UUID()
    let isPrivate: Bool
    let webView: WKWebView

    @Published var title: String = ""
    @Published var url: URL?
    @Published var isLoading: Bool = false
    @Published var progress: Double = 0
    @Published var canGoBack: Bool = false
    @Published var canGoForward: Bool = false
    @Published var showingHome: Bool = true
    @Published var errorMessage: String?
    @Published var snapshot: UIImage?

    var onNewTab: ((URL) -> Void)?
    var onPageFinished: ((BrowserTab) -> Void)?
    var onDownload: ((URL) -> Void)?

    /// True after the user explicitly went home, so a page that finishes
    /// loading in the background does not yank them off the start page.
    private var homeLocked = true
    private var cancellables: Set<AnyCancellable> = []

    init(isPrivate: Bool) {
        self.isPrivate = isPrivate

        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.defaultWebpagePreferences.allowsContentJavaScript = true
        if isPrivate {
            config.websiteDataStore = .nonPersistent()
        }
        webView = WKWebView(frame: .zero, configuration: config)
        super.init()

        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        webView.scrollView.keyboardDismissMode = .onDrag

        webView.publisher(for: \.title)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.title = $0 ?? "" }
            .store(in: &cancellables)
        webView.publisher(for: \.url)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.url = $0 }
            .store(in: &cancellables)
        webView.publisher(for: \.isLoading)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.isLoading = $0 }
            .store(in: &cancellables)
        webView.publisher(for: \.estimatedProgress)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.progress = $0 }
            .store(in: &cancellables)
        webView.publisher(for: \.canGoBack)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.canGoBack = $0 }
            .store(in: &cancellables)
        webView.publisher(for: \.canGoForward)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.canGoForward = $0 }
            .store(in: &cancellables)
    }

    var displayTitle: String {
        if showingHome { return isPrivate ? "Приватная вкладка" : "Новая вкладка" }
        if !title.isEmpty { return title }
        return url?.host ?? "Вкладка"
    }

    var host: String {
        url?.host ?? ""
    }

    var isSecure: Bool {
        url?.scheme == "https"
    }

    func load(_ url: URL) {
        homeLocked = false
        showingHome = false
        errorMessage = nil
        webView.load(URLRequest(url: url))
    }

    func goHome() {
        homeLocked = true
        showingHome = true
        errorMessage = nil
        webView.stopLoading()
    }

    func goBack() {
        if showingHome {
            // The page is still loaded underneath the start page.
            if url != nil {
                homeLocked = false
                showingHome = false
            }
            return
        }
        if webView.canGoBack {
            webView.goBack()
        } else {
            goHome()
        }
    }

    func goForward() {
        if !showingHome, webView.canGoForward {
            webView.goForward()
        }
    }

    func reloadOrStop() {
        if isLoading {
            webView.stopLoading()
        } else if !showingHome {
            errorMessage = nil
            if webView.url == nil, let url {
                webView.load(URLRequest(url: url))
            } else {
                webView.reload()
            }
        }
    }

    func captureSnapshot() {
        guard !showingHome, webView.bounds.width > 10 else { return }
        webView.takeSnapshot(with: nil) { [weak self] image, _ in
            if let image {
                DispatchQueue.main.async { self?.snapshot = image }
            }
        }
    }

    func findInPage(_ text: String) {
        guard !text.isEmpty,
              let data = try? JSONSerialization.data(withJSONObject: [text]),
              let json = String(data: data, encoding: .utf8) else { return }
        // json is ["..."] — strip the brackets to get a JS string literal.
        let literal = String(json.dropFirst().dropLast())
        webView.evaluateJavaScript("window.find(\(literal), false, false, true)") { _, _ in }
    }
}

// MARK: - Navigation

extension BrowserTab: WKNavigationDelegate {
    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
    ) {
        if navigationAction.shouldPerformDownload {
            decisionHandler(.download)
            return
        }
        guard let target = navigationAction.request.url,
              let scheme = target.scheme?.lowercased() else {
            decisionHandler(.allow)
            return
        }
        let webSchemes = ["http", "https", "about", "data", "blob", "javascript"]
        if webSchemes.contains(scheme) {
            decisionHandler(.allow)
            return
        }
        // tel:, mailto:, app links etc. go to the system.
        if UIApplication.shared.canOpenURL(target) {
            UIApplication.shared.open(target)
        }
        decisionHandler(.cancel)
    }

    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationResponse: WKNavigationResponse,
        decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void
    ) {
        if navigationResponse.canShowMIMEType {
            decisionHandler(.allow)
        } else {
            decisionHandler(.download)
        }
    }

    func webView(
        _ webView: WKWebView,
        navigationAction: WKNavigationAction,
        didBecome download: WKDownload
    ) {
        download.delegate = self
    }

    func webView(
        _ webView: WKWebView,
        navigationResponse: WKNavigationResponse,
        didBecome download: WKDownload
    ) {
        download.delegate = self
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        if !homeLocked {
            showingHome = false
        }
        errorMessage = nil
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        progress = 1
        onPageFinished?(self)
        captureSnapshot()
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        report(error)
    }

    func webView(
        _ webView: WKWebView,
        didFailProvisionalNavigation navigation: WKNavigation!,
        withError error: Error
    ) {
        report(error)
    }

    private func report(_ error: Error) {
        let nsError = error as NSError
        // -999 = cancelled (redirects, stop button) — not a real failure.
        if nsError.code == NSURLErrorCancelled { return }
        if homeLocked { return }
        errorMessage = nsError.localizedDescription
    }
}

// MARK: - Downloads

extension BrowserTab: WKDownloadDelegate {
    func download(
        _ download: WKDownload,
        decideDestinationUsing response: URLResponse,
        suggestedFilename: String,
        completionHandler: @escaping (URL?) -> Void
    ) {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("Downloads", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let destination = dir.appendingPathComponent(suggestedFilename)
        try? FileManager.default.removeItem(at: destination)
        completionHandler(destination)
    }

    func downloadDidFinish(_ download: WKDownload) {
        // The destination was chosen above; find the newest file there.
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("Downloads", isDirectory: true)
        let files = (try? FileManager.default.contentsOfDirectory(
            at: dir,
            includingPropertiesForKeys: [.contentModificationDateKey]
        )) ?? []
        let newest = files.max { a, b in
            let da = (try? a.resourceValues(forKeys: [.contentModificationDateKey]))?
                .contentModificationDate ?? .distantPast
            let db = (try? b.resourceValues(forKeys: [.contentModificationDateKey]))?
                .contentModificationDate ?? .distantPast
            return da < db
        }
        if let newest {
            DispatchQueue.main.async { [weak self] in
                self?.onDownload?(newest)
            }
        }
    }

    func download(
        _ download: WKDownload,
        didFailWithError error: Error,
        resumeData: Data?
    ) {
        DispatchQueue.main.async { [weak self] in
            self?.errorMessage = "Не удалось скачать файл: \(error.localizedDescription)"
        }
    }
}

// MARK: - UI delegate (popups, JS panels, media permission)

extension BrowserTab: WKUIDelegate {
    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        // target="_blank" and window.open() become a new tab.
        if let target = navigationAction.request.url {
            DispatchQueue.main.async { [weak self] in
                self?.onNewTab?(target)
            }
        }
        return nil
    }

    func webView(
        _ webView: WKWebView,
        runJavaScriptAlertPanelWithMessage message: String,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping () -> Void
    ) {
        let alert = UIAlertController(
            title: frame.request.url?.host,
            message: message,
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: "OK", style: .default) { _ in
            completionHandler()
        })
        Self.present(alert, fallback: completionHandler)
    }

    func webView(
        _ webView: WKWebView,
        runJavaScriptConfirmPanelWithMessage message: String,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping (Bool) -> Void
    ) {
        let alert = UIAlertController(
            title: frame.request.url?.host,
            message: message,
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: "Отмена", style: .cancel) { _ in
            completionHandler(false)
        })
        alert.addAction(UIAlertAction(title: "OK", style: .default) { _ in
            completionHandler(true)
        })
        Self.present(alert) { completionHandler(false) }
    }

    func webView(
        _ webView: WKWebView,
        runJavaScriptTextInputPanelWithPrompt prompt: String,
        defaultText: String?,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping (String?) -> Void
    ) {
        let alert = UIAlertController(
            title: frame.request.url?.host,
            message: prompt,
            preferredStyle: .alert
        )
        alert.addTextField { $0.text = defaultText }
        alert.addAction(UIAlertAction(title: "Отмена", style: .cancel) { _ in
            completionHandler(nil)
        })
        alert.addAction(UIAlertAction(title: "OK", style: .default) { _ in
            completionHandler(alert.textFields?.first?.text)
        })
        Self.present(alert) { completionHandler(nil) }
    }

    func webView(
        _ webView: WKWebView,
        requestMediaCapturePermissionFor origin: WKSecurityOrigin,
        initiatedByFrame frame: WKFrameInfo,
        type: WKMediaCaptureType,
        decisionHandler: @escaping (WKPermissionDecision) -> Void
    ) {
        decisionHandler(.prompt)
    }

    private static func present(_ alert: UIAlertController, fallback: @escaping () -> Void) {
        DispatchQueue.main.async {
            guard let scene = UIApplication.shared.connectedScenes
                    .compactMap({ $0 as? UIWindowScene })
                    .first(where: { $0.activationState == .foregroundActive })
                    ?? UIApplication.shared.connectedScenes
                    .compactMap({ $0 as? UIWindowScene }).first,
                  let root = scene.windows.first(where: { $0.isKeyWindow })?.rootViewController
                    ?? scene.windows.first?.rootViewController else {
                fallback()
                return
            }
            var top = root
            while let presented = top.presentedViewController {
                top = presented
            }
            top.present(alert, animated: true)
        }
    }
}
