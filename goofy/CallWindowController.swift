//
//  CallWindowController.swift
//  goofy
//
//  Hosts Messenger WebRTC call popups in a dedicated window sharing the
//  opener's WKWebViewConfiguration, and releases media hardware on close.
//

import Cocoa
import WebKit

final class CallWindowController: NSObject, NSWindowDelegate, WKNavigationDelegate, WKUIDelegate {

    let webView: WKWebView
    private let window: NSWindow
    private var onClose: ((CallWindowController) -> Void)?
    private var isClosed = false

    var isCallActive: Bool { !isClosed }

    init(
        configuration: WKWebViewConfiguration,
        onClose: @escaping (CallWindowController) -> Void
    ) {
        let contentRect = NSRect(x: 0, y: 0, width: 960, height: 640)
        self.onClose = onClose
        self.webView = WKWebView(frame: contentRect, configuration: configuration)
        self.window = NSWindow(
            contentRect: contentRect,
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        super.init()

        webView.customUserAgent = WebViewHelpers.safariUserAgent
        webView.navigationDelegate = self
        webView.uiDelegate = self

        window.minSize = NSSize(width: 480, height: 360)
        window.title = "Goofy Call"
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.contentView = webView
        window.center()
        window.makeKeyAndOrderFront(nil)
    }

    func closeCall() {
        finishCall(closeWindow: true)
    }

    private func finishCall(closeWindow: Bool) {
        guard !isClosed else { return }
        isClosed = true
        webView.navigationDelegate = nil
        webView.uiDelegate = nil
        webView.stopLoading()
        if let blankURL = URL(string: "about:blank") {
            webView.load(URLRequest(url: blankURL))
        }
        window.contentView = nil
        window.delegate = nil
        if closeWindow {
            window.close()
        }
        let callback = onClose
        onClose = nil
        callback?(self)
    }

    // MARK: - NSWindowDelegate

    func windowWillClose(_ notification: Notification) {
        finishCall(closeWindow: false)
    }

    // MARK: - WKNavigationDelegate

    func webView(
        _ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
    ) {
        guard let url = navigationAction.request.url else {
            decisionHandler(.allow)
            return
        }

        let isMainFrame = navigationAction.targetFrame?.isMainFrame ?? true
        switch GoofyPolicy.callNavigationDecision(url: url, isMainFrame: isMainFrame) {
        case .allow:
            decisionHandler(.allow)
        case .openExternally:
            WebViewHelpers.openExternalURL(url)
            decisionHandler(.cancel)
        case .cancel:
            decisionHandler(.cancel)
        }
    }

    // MARK: - WKUIDelegate

    func webViewDidClose(_ webView: WKWebView) {
        closeCall()
    }

    func webView(
        _ webView: WKWebView,
        requestMediaCapturePermissionFor origin: WKSecurityOrigin,
        initiatedByFrame frame: WKFrameInfo,
        type: WKMediaCaptureType,
        decisionHandler: @escaping (WKPermissionDecision) -> Void
    ) {
        WebViewHelpers.handleMediaCapturePermission(
            origin: origin, type: type, decisionHandler: decisionHandler)
    }

    func webView(
        _ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
        initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void
    ) {
        WebViewHelpers.presentJavaScriptAlert(message: message, completionHandler: completionHandler)
    }

    func webView(
        _ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
        initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void
    ) {
        WebViewHelpers.presentJavaScriptConfirm(
            message: message, completionHandler: completionHandler)
    }

    func webView(
        _ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        if let url = navigationAction.request.url {
            WebViewHelpers.openExternalURL(url)
        }
        return nil
    }
}
