//
//  SafariLoginController.swift
//  goofy
//
//  Handles Facebook login via a dedicated login window with a permissive WKWebView.
//  This avoids 2FA issues by using a clean WebView that allows all Facebook URLs
//  and handles popups in-app. Shares the same WKWebsiteDataStore so cookies
//  transfer automatically to the main WebView.
//

import Cocoa
import os
import WebKit

class SafariLoginController: NSObject, NSWindowDelegate, WKNavigationDelegate, WKUIDelegate {

    private var loginWindow: NSWindow?
    private var loginWebView: WKWebView?
    private var onComplete: ((Bool) -> Void)?

    /// Opens a dedicated login window pointing to Facebook login.
    /// Calls `completion(true)` after successful authentication, or
    /// `completion(false)` if the user closes the window before logging in.
    func startLogin(completion: @escaping (Bool) -> Void) {
        onComplete = completion

        let configuration = WKWebViewConfiguration()
        if WebViewHelpers.isDeveloperExtrasEnabled {
            configuration.preferences.setValue(true, forKey: "developerExtrasEnabled")
        }

        // Use the same Safari user agent
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.translatesAutoresizingMaskIntoConstraints = false
        webView.customUserAgent = WebViewHelpers.safariUserAgent

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 500, height: 700),
            styleMask: [.titled, .closable, .resizable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.title = "Login to Facebook"
        window.contentView = webView
        window.center()
        window.makeKeyAndOrderFront(nil)

        self.loginWindow = window
        self.loginWebView = webView

        // Load Facebook login page
        if let url = URL(string: "https://www.facebook.com/login") {
            webView.load(URLRequest(url: url))
        }
    }

    func windowWillClose(_ notification: Notification) {
        finishLogin(succeeded: false)
    }

    // MARK: - WKNavigationDelegate

    /// Allow Facebook and Messenger HTTPS URLs during login
    func webView(
        _ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
    ) {
        guard let url = navigationAction.request.url else {
            decisionHandler(.allow)
            return
        }

        switch GoofyPolicy.loginNavigationDecision(
            url: url,
            isLinkActivated: navigationAction.navigationType == .linkActivated
        ) {
        case .allow:
            decisionHandler(.allow)
        case .openExternally:
            WebViewHelpers.openExternalURL(url)
            decisionHandler(.cancel)
        case .cancel:
            decisionHandler(.cancel)
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard let url = webView.url else { return }

        WebViewHelpers.logger.info("[SafariLogin] Page loaded: \(url.absoluteString)")

        // Skip auth pages - login is still in progress
        if GoofyPolicy.isLoginAuthPage(url) {
            return
        }

        // After login, Facebook redirects to / or /messages or messenger.com
        // Check cookies to confirm the user is actually authenticated
        if GoofyPolicy.isLoginCompletionHost(url) {
            WebViewHelpers.hasFacebookAuthCookie { [weak self] isAuthenticated in
                guard isAuthenticated else { return }
                WebViewHelpers.logger.info(
                    "[SafariLogin] Login successful (authenticated cookie found), closing login window"
                )
                self?.finishLogin(succeeded: true)
            }
        }
    }

    private func finishLogin(succeeded: Bool) {
        guard let completion = onComplete else { return }
        onComplete = nil
        let window = loginWindow
        window?.delegate = nil
        loginWebView?.navigationDelegate = nil
        loginWebView?.uiDelegate = nil
        loginWebView?.stopLoading()
        if let blankURL = URL(string: "about:blank") {
            loginWebView?.load(URLRequest(url: blankURL))
        }
        window?.contentView = nil
        loginWindow = nil
        loginWebView = nil
        if succeeded {
            window?.close()
        }
        completion(succeeded)
    }

    // MARK: - WKUIDelegate

    /// Handle popups during login (2FA verification dialogs, etc.)
    func webView(
        _ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        if let url = navigationAction.request.url {
            if GoofyPolicy.isLoginPopupAllowed(url) {
                webView.load(URLRequest(url: url))
            } else {
                WebViewHelpers.openExternalURL(url)
            }
        }
        return nil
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
}
