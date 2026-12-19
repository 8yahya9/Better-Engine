import SwiftUI
import AppKit
import WebKit

/// WKWebView subclass that properly accepts mouse clicks and keyboard focus inside macOS SwiftUI sheets.
final class InteractiveSteamWebView: WKWebView {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        super.mouseDown(with: event)
    }
}

/// Observable controller for the embedded Steam Workshop browser inside Better Engine.
final class SteamBrowserController: NSObject, ObservableObject, WKNavigationDelegate, WKUIDelegate {
    @Published var currentURL: String = "https://steamcommunity.com/app/431960/workshop/"
    @Published var pageTitle: String = ""
    @Published var detectedWorkshopID: String? = nil
    @Published var canGoBack: Bool = false
    @Published var canGoForward: Bool = false
    @Published var isLoading: Bool = false
    @Published var lastError: String? = nil

    weak var webView: WKWebView?
    private var urlObservation: NSKeyValueObservation?
    private var titleObservation: NSKeyValueObservation?
    private var backObservation: NSKeyValueObservation?
    private var forwardObservation: NSKeyValueObservation?
    private var loadingObservation: NSKeyValueObservation?

    func attach(to wv: WKWebView) {
        self.webView = wv
        wv.navigationDelegate = self
        wv.uiDelegate = self

        urlObservation = wv.observe(\.url, options: [.initial, .new]) { [weak self] view, _ in
            DispatchQueue.main.async {
                let str = view.url?.absoluteString ?? ""
                self?.currentURL = str
                self?.detectedWorkshopID = SteamWorkshopImporter.extractWorkshopIDs(from: str).first
            }
        }
        titleObservation = wv.observe(\.title, options: [.initial, .new]) { [weak self] view, _ in
            DispatchQueue.main.async {
                let raw = view.title ?? ""
                self?.pageTitle = raw.replacingOccurrences(of: "Steam Workshop::", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        backObservation = wv.observe(\.canGoBack, options: [.initial, .new]) { [weak self] view, _ in
            DispatchQueue.main.async { self?.canGoBack = view.canGoBack }
        }
        forwardObservation = wv.observe(\.canGoForward, options: [.initial, .new]) { [weak self] view, _ in
            DispatchQueue.main.async { self?.canGoForward = view.canGoForward }
        }
        loadingObservation = wv.observe(\.isLoading, options: [.initial, .new]) { [weak self] view, _ in
            DispatchQueue.main.async { self?.isLoading = view.isLoading }
        }
    }

    func load(_ urlString: String) {
        guard let url = URL(string: urlString) else { return }
        lastError = nil
        webView?.load(URLRequest(url: url))
    }

    func searchWorkshop(_ query: String) {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            load("https://steamcommunity.com/app/431960/workshop/")
            return
        }
        let encoded = trimmed.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? trimmed
        load("https://steamcommunity.com/workshop/browse/?appid=431960&searchtext=\(encoded)&browsesort=trend&section=readytouseitems")
    }

    func goBack() { webView?.goBack() }
    func goForward() { webView?.goForward() }
    func reload() { webView?.reload() }

    // MARK: - WKNavigationDelegate

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        // Ensure all Steam links, redirects, and cookie preference POST/reloads are allowed
        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        if (error as NSError).code != NSURLErrorCancelled {
            DispatchQueue.main.async { self.lastError = error.localizedDescription }
        }
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        if (error as NSError).code != NSURLErrorCancelled {
            DispatchQueue.main.async { self.lastError = error.localizedDescription }
        }
    }

    // MARK: - WKUIDelegate (Required for Steam popups, cookie dialogs, and JS alerts/confirms)

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let url = navigationAction.request.url {
            webView.load(URLRequest(url: url))
        }
        return nil
    }

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) {
        let alert = NSAlert()
        alert.messageText = message
        alert.addButton(withTitle: "OK")
        alert.runModal()
        completionHandler()
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
        let alert = NSAlert()
        alert.messageText = message
        alert.addButton(withTitle: "OK")
        alert.addButton(withTitle: "Cancel")
        completionHandler(alert.runModal() == .alertFirstButtonReturn)
    }
}

struct SteamWorkshopBrowserView: NSViewRepresentable {
    @ObservedObject var controller: SteamBrowserController
    let initialURL: String

    func makeNSView(context: Context) -> WKWebView {
        let cfg = WKWebViewConfiguration()
        cfg.websiteDataStore = .default()
        cfg.defaultWebpagePreferences.allowsContentJavaScript = true
        cfg.preferences.javaScriptCanOpenWindowsAutomatically = true

        // Allow Steam's cookie banner & session cookies to persist cleanly across page loads
        let wv = InteractiveSteamWebView(frame: NSRect(x: 0, y: 0, width: 880, height: 480), configuration: cfg)
        wv.allowsBackForwardNavigationGestures = true
        controller.attach(to: wv)
        if let url = URL(string: initialURL) {
            wv.load(URLRequest(url: url))
        }
        return wv
    }

    func updateNSView(_ nsView: WKWebView, context: Context) {}
}
