//
//  ViewController.swift
//  goofy
//
//  Created by Daniel Büchele on 02/01/2026.
//

import Cocoa
import os
import UserNotifications
import WebKit

class ViewController: NSViewController {

    var webView: GoofyWebView!
    private let chromeController = WindowChromeController()
    private var reloadController: ReloadController?
    private let messageHandlerName = "goofy"

    // Zoom properties
    private static let zoomKey = "WebViewZoomLevel"
    static func clampZoomLevel(_ value: CGFloat) -> CGFloat {
        min(max(value, 0.5), 3.0)
    }

    static func resolvedZoomLevel(stored: Double) -> CGFloat {
        stored == 0 ? 1.0 : clampZoomLevel(CGFloat(stored))
    }

    private var zoomLevel: CGFloat {
        get {
            Self.resolvedZoomLevel(stored: UserDefaults.standard.double(forKey: Self.zoomKey))
        }
        set {
            let clamped = Self.clampZoomLevel(newValue)
            UserDefaults.standard.set(Double(clamped), forKey: Self.zoomKey)
            webView.pageZoom = clamped
            chromeController.applyLayoutToWebView()
        }
    }

    // Notification preference
    static let showNotificationsWhenActiveKey = "ShowNotificationsWhenActive"

    private var showNotificationsWhenActive: Bool {
        get {
            UserDefaults.standard.bool(forKey: Self.showNotificationsWhenActiveKey)
        }
        set {
            UserDefaults.standard.set(newValue, forKey: Self.showNotificationsWhenActiveKey)
        }
    }

    static func presentationOptions(
        forThreadKey threadKey: String,
        isAppActive: Bool,
        isWindowVisible: Bool,
        isWindowMiniaturized: Bool,
        currentURL: URL?,
        showWhenActive: Bool
    ) -> UNNotificationPresentationOptions {
        let isCurrentThread = GoofyPolicy.isSameMessageThread(
            currentURL: currentURL, threadKey: threadKey)
        switch GoofyPolicy.foregroundNotificationPresentation(
            isAppActive: isAppActive,
            isWindowVisible: isWindowVisible,
            isWindowMiniaturized: isWindowMiniaturized,
            isCurrentThread: isCurrentThread,
            showWhenActive: showWhenActive
        ) {
        case .bannerAndSound:
            return [.banner, .sound]
        case .none:
            return []
        }
    }

    private var windowConfigured = false
    private var isAuthenticated = false
    private var safariLoginController: SafariLoginController?
    private var callWindowControllers: [CallWindowController] = []
    private(set) var pendingThreadKey: String?
    private var threadNavigationGeneration: UInt64 = 0
    private(set) var isMediaPlaybackSuspended = false
    nonisolated(unsafe) private var urlObservation: NSKeyValueObservation?

    private var isInActiveCall: Bool {
        webView.cameraCaptureState != .none
            || webView.microphoneCaptureState != .none
            || callWindowControllers.contains(where: { $0.isCallActive })
    }

    // MARK: - Lifecycle

    override func viewDidLoad() {
        super.viewDidLoad()
        setupWebViewAndLoad()
        setupReloadController()
        setupNotifications()
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        if !windowConfigured {
            if let window = view.window {
                chromeController.configure(window: window)
            }
            reloadController?.start()
            windowConfigured = true
        }
    }

    deinit {
        urlObservation?.invalidate()
        reloadController?.stop()
        chromeController.stop()
        webView?.configuration.userContentController.removeScriptMessageHandler(
            forName: messageHandlerName, contentWorld: .defaultClient)
    }

    // MARK: - WebView Setup

    private static let defaultMessengerURL = URL(string: "https://www.facebook.com/messages/")!

    private static let cachedEscapedStyleCSS: String? = {
        guard let url = Bundle.main.url(forResource: "style", withExtension: "css"),
            let cssContent = try? String(contentsOf: url, encoding: .utf8)
        else {
            return nil
        }
        return cssContent
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "`", with: "\\`")
            .replacingOccurrences(of: "$", with: "\\$")
    }()

    private static let cachedContentJS: String? = {
        guard let url = Bundle.main.url(forResource: "content", withExtension: "js") else {
            return nil
        }
        return try? String(contentsOf: url, encoding: .utf8)
    }()

    private func setupWebViewAndLoad() {
        webView = makeWebView(isFullScreen: false)
        // Kick off WebKit XPC spawn and HTTP/3 navigation before installing chrome views,
        // constraints, reload timers, or notification XPC so network fetch runs in parallel.
        loadMessenger()
        attachURLObserver(to: webView)
        chromeController.onWindowShown = { [weak self] in
            self?.handleWindowShown()
        }
        chromeController.install(in: view, webView: webView) { [weak self] in
            self?.zoomLevel ?? 1.0
        }
    }

    private func attachURLObserver(to targetWebView: GoofyWebView) {
        urlObservation?.invalidate()
        urlObservation = targetWebView.observe(\.url, options: [.old, .new]) {
            [weak self] observedWebView, change in
            guard change.oldValue != change.newValue else { return }
            DispatchQueue.main.async { [weak self, weak observedWebView] in
                guard let self, let observedWebView, self.webView === observedWebView else {
                    return
                }
                self.notifyWebViewLayoutChange()
            }
        }
    }

    func notifyWebViewLayoutChange() {
        webView?.evaluateJavaScript(
            "window.__GOOFY?.notifyLayoutChange?.();",
            in: nil,
            in: .defaultClient
        ) { _ in }
    }

    func trimWebKitMemoryCache() {
        // Trim RAM-only WebKit memory cache without touching cookies, E2EE IndexedDB, or disk cache
        WKWebsiteDataStore.default().removeData(
            ofTypes: [WKWebsiteDataTypeMemoryCache],
            modifiedSince: .distantPast
        ) {}
    }

    func handleWindowHidden() {
        if let webView, GoofyPolicy.shouldSuspendMediaPlaybackOnHide(isInActiveCall: isInActiveCall)
        {
            isMediaPlaybackSuspended = true
            webView.setAllMediaPlaybackSuspended(true, completionHandler: nil)
        }
        trimWebKitMemoryCache()
    }

    func handleWindowShown() {
        guard isMediaPlaybackSuspended else { return }
        isMediaPlaybackSuspended = false
        webView?.setAllMediaPlaybackSuspended(false, completionHandler: nil)
    }

    private func makeWebView(isFullScreen: Bool) -> GoofyWebView {
        let configuration = WKWebViewConfiguration()
        if WebViewHelpers.isDeveloperExtrasEnabled {
            configuration.preferences.setValue(true, forKey: "developerExtrasEnabled")
        }
        // Keep Safari's default user-gesture requirement on the main window so Messenger's
        // startup WebAudio probe cannot open a 375 Hz silent CoreAudio stream or hold
        // PreventUserIdleSystemSleep. Call popups opt out per-window in createWebViewWith.
        configuration.mediaTypesRequiringUserActionForPlayback = .all

        let userContentController = WKUserContentController()

        // Use .defaultClient world to isolate our code from the page's JS
        userContentController.add(
            WeakScriptMessageHandler(self), contentWorld: .defaultClient, name: messageHandlerName)

        // Inject style.css at document start (before page renders)
        if let escapedCSS = Self.cachedEscapedStyleCSS {
            let initialInsetJS: String
            if let inset = GoofyPolicy.trafficLightsHeaderInsetCSS(
                zoomLevel: Double(zoomLevel), isFullScreen: isFullScreen)
            {
                initialInsetJS =
                    "document.documentElement.style.setProperty('--goofy-traffic-lights-inset', '\(inset)');"
            } else {
                initialInsetJS = ""
            }
            let cssScript = WKUserScript(
                source: """
                    (function() {
                        const style = document.createElement('style');
                        style.textContent = `\(escapedCSS)`;
                        (document.head || document.documentElement).appendChild(style);
                        document.documentElement.classList.toggle('goofy-fullscreen', \(isFullScreen ? "true" : "false"));
                        \(initialInsetJS)
                    })();
                    """,
                injectionTime: .atDocumentStart,
                forMainFrameOnly: true,
                in: .page
            )
            userContentController.addUserScript(cssScript)
        }

        // Inject content.js at document start so dead-space drag and FCP header padding
        // activate while Messenger's BigPipe HTML streams; full observers start on DOMContentLoaded.
        if let scriptContent = Self.cachedContentJS {
            let userScript = WKUserScript(
                source: scriptContent,
                injectionTime: .atDocumentStart,
                forMainFrameOnly: true,
                in: .defaultClient
            )
            userContentController.addUserScript(userScript)
        }

        configuration.userContentController = userContentController

        // Create WebView
        let newWebView = GoofyWebView(frame: view.bounds, configuration: configuration)
        newWebView.translatesAutoresizingMaskIntoConstraints = false
        newWebView.navigationDelegate = self
        newWebView.uiDelegate = self
        newWebView.allowsBackForwardNavigationGestures = true

        // Set custom user agent to appear as Safari
        newWebView.customUserAgent = WebViewHelpers.safariUserAgent
        newWebView.pageZoom = zoomLevel
        return newWebView
    }

    private func tearDownWebView(_ oldWebView: GoofyWebView) {
        urlObservation?.invalidate()
        urlObservation = nil
        oldWebView.navigationDelegate = nil
        oldWebView.uiDelegate = nil
        oldWebView.stopLoading()
        let ucc = oldWebView.configuration.userContentController
        ucc.removeScriptMessageHandler(forName: messageHandlerName, contentWorld: .defaultClient)
        ucc.removeAllUserScripts()
        oldWebView.removeFromSuperview()
    }

    func recycleWebView(loading url: URL, clearMemoryCache: Bool = true) {
        let isFullScreen = view.window?.styleMask.contains(.fullScreen) ?? false
        if let oldWebView = webView {
            tearDownWebView(oldWebView)
        }
        isMediaPlaybackSuspended = false
        let newWebView = makeWebView(isFullScreen: isFullScreen)
        webView = newWebView
        attachURLObserver(to: newWebView)
        chromeController.install(in: view, webView: newWebView) { [weak self] in
            self?.zoomLevel ?? 1.0
        }
        chromeController.applyLayoutToWebView(isFullScreen: isFullScreen)

        if clearMemoryCache {
            trimWebKitMemoryCache()
        }

        WebViewHelpers.logger.info("Recycled WKWebView to reclaim WebContent memory")
        newWebView.load(URLRequest(url: url))
    }

    private func setupReloadController() {
        reloadController = ReloadController(
            isLoginActive: { [weak self] in self?.safariLoginController != nil },
            isInActiveCall: { [weak self] in self?.isInActiveCall ?? false },
            hasLoadedURL: { [weak self] in self?.webView.url != nil },
            onReload: { [weak self] reason in
                guard let self else { return }
                if GoofyPolicy.shouldRecycleWebViewOnReload(reason: reason) {
                    let targetURL =
                        GoofyPolicy.shouldReloadCurrentURLInPlace(self.webView.url)
                        ? (self.webView.url ?? Self.defaultMessengerURL)
                        : Self.defaultMessengerURL
                    self.recycleWebView(loading: targetURL)
                } else if GoofyPolicy.shouldReloadCurrentURLInPlace(self.webView.url) {
                    self.webView.reload()
                } else {
                    self.loadMessenger()
                }
            },
            onMemoryPressureTrim: { [weak self] in
                self?.trimWebKitMemoryCache()
            },
            checkHasUnsentDraft: { [weak self] completion in
                guard let webView = self?.webView else {
                    completion(false)
                    return
                }
                webView.evaluateJavaScript(
                    "Boolean(window.__GOOFY && window.__GOOFY.hasUnsentDraft());",
                    in: nil,
                    in: .defaultClient
                ) { result in
                    if case .success(let value) = result, let hasDraft = value as? Bool {
                        completion(hasDraft)
                    } else {
                        completion(false)
                    }
                }
            }
        )
    }

    private func loadMessenger() {
        let request = URLRequest(url: Self.defaultMessengerURL)
        webView.load(request)
    }

    // MARK: - Zoom Actions

    @IBAction func zoomIn(_ sender: Any?) {
        zoomLevel += 0.1
    }

    @IBAction func zoomOut(_ sender: Any?) {
        zoomLevel -= 0.1
    }

    @IBAction func resetZoom(_ sender: Any?) {
        zoomLevel = 1.0
    }

    // MARK: - Navigation Actions (CMD+[, CMD+])

    @IBAction func goBack(_ sender: Any?) {
        if let webView = webView, webView.canGoBack {
            webView.goBack()
        }
    }

    @IBAction func goForward(_ sender: Any?) {
        if let webView = webView, webView.canGoForward {
            webView.goForward()
        }
    }

    // MARK: - Reload Action (CMD+R)

    @IBAction func reloadPage(_ sender: Any?) {
        reloadController?.manualReload()
    }

    // MARK: - New Message Action (CMD+N)

    @IBAction func newMessage(_ sender: Any?) {
        let script = "window.__GOOFY.newMessage();"
        webView?.evaluateJavaScript(script, in: nil, in: .defaultClient) { result in
            if case .failure(let error) = result {
                WebViewHelpers.logger.error(
                    "Failed to trigger new message: \(error.localizedDescription, privacy: .public)"
                )
            }
        }
    }

    // MARK: - Search Action (CMD+F)

    @IBAction func focusSearch(_ sender: Any?) {
        let script = "window.__GOOFY.focusSearch();"
        webView?.evaluateJavaScript(script, in: nil, in: .defaultClient) { result in
            if case .failure(let error) = result {
                WebViewHelpers.logger.error(
                    "Failed to focus search: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    // MARK: - Login with Safari Action

    @IBAction func loginWithSafari(_ sender: Any?) {
        guard safariLoginController == nil else { return }
        reloadController?.cancelPending()
        view.window?.orderOut(nil)
        let controller = SafariLoginController()
        safariLoginController = controller
        controller.startLogin { [weak self] loggedIn in
            self?.safariLoginController = nil
            if loggedIn {
                self?.loadMessenger()
            } else {
                self?.clearPendingThreadNavigation()
            }
            self?.view.window?.makeKeyAndOrderFront(nil)
        }
    }

    // MARK: - Log Out Action

    @IBAction func logOut(_ sender: Any?) {
        reloadController?.cancelPending()
        clearPendingThreadNavigation()
        let activeCalls = callWindowControllers
        callWindowControllers.removeAll()
        for controller in activeCalls {
            controller.closeCall()
        }
        isAuthenticated = false
        updateBadge(count: 0)
        UNUserNotificationCenter.current().removeAllDeliveredNotifications()
        let dataStore = WKWebsiteDataStore.default()
        let dataTypes = WKWebsiteDataStore.allWebsiteDataTypes()

        dataStore.fetchDataRecords(ofTypes: dataTypes) { records in
            let messengerRecords = records.filter { record in
                GoofyPolicy.isDataRecordDomainMatch(record.displayName)
            }
            dataStore.removeData(ofTypes: dataTypes, for: messengerRecords) {
                DispatchQueue.main.async {
                    self.loadMessenger()
                }
            }
        }
    }

    // MARK: - Notifications Preference Action

    @IBAction func toggleNotificationsWhenActive(_ sender: Any?) {
        showNotificationsWhenActive.toggle()
    }

    // MARK: - Notifications Setup

    private func setupNotifications() {
        let center = UNUserNotificationCenter.current()
        center.delegate = self

        // Request permission
        center.requestAuthorization(options: [.alert, .sound, .badge]) { granted, error in
            if let error = error {
                WebViewHelpers.logger.error(
                    "Notification authorization error: \(error.localizedDescription, privacy: .public)"
                )
            }
            WebViewHelpers.logger.info(
                "Notification permission granted: \(granted, privacy: .public)")
        }
    }

    // MARK: - Badge Updates

    private func updateBadge(count: Int) {
        DispatchQueue.main.async {
            if count > 0 {
                NSApp.dockTile.badgeLabel = "\(count)"
            } else {
                NSApp.dockTile.badgeLabel = nil
            }
        }
    }

    // MARK: - Theme Updates

    private func applyTheme(backgroundColor: String) {
        chromeController.applyTheme(backgroundColor: backgroundColor)
    }

    // MARK: - Show Notification

    private func showNotification(title: String, body: String, threadKey: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        content.userInfo = ["threadKey": threadKey]

        // Use threadKey as identifier to group/replace notifications from same thread
        let identifier = threadKey.replacingOccurrences(of: "/", with: "_")
        let request = UNNotificationRequest(identifier: identifier, content: content, trigger: nil)

        UNUserNotificationCenter.current().add(request) { error in
            if let error = error {
                WebViewHelpers.logger.error(
                    "Failed to show notification: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    // MARK: - Navigate to Thread

    func clearPendingThreadNavigation() {
        pendingThreadKey = nil
        threadNavigationGeneration &+= 1
    }

    func navigateToThread(threadKey: String) {
        pendingThreadKey = threadKey
        threadNavigationGeneration &+= 1
        deliverPendingThread(keepOnFailure: true)

        // Bring window to front (including restoring from Dock if minimized)
        handleWindowShown()
        NSApp.activate(ignoringOtherApps: true)
        if let window = view.window {
            if window.isMiniaturized {
                window.deminiaturize(nil)
            }
            window.makeKeyAndOrderFront(nil)
        }
    }

    func deliverPendingThread(keepOnFailure: Bool) {
        guard let webView,
            !webView.isLoading,
            safariLoginController == nil,
            GoofyPolicy.shouldReloadCurrentURLInPlace(webView.url),
            let threadKey = pendingThreadKey
        else {
            return
        }
        pendingThreadKey = nil
        threadNavigationGeneration &+= 1
        let generation = threadNavigationGeneration
        webView.callAsyncJavaScript(
            "if (!window.__GOOFY) return false; window.__GOOFY.navigateToThread(threadKey); return true;",
            arguments: ["threadKey": threadKey],
            in: nil,
            in: .defaultClient
        ) { [weak self] result in
            if case .success(let value) = result, value as? Bool == true {
                return
            }
            if case .failure(let error) = result {
                WebViewHelpers.logger.error(
                    "Failed to navigate to thread: \(error.localizedDescription, privacy: .public)"
                )
            }
            if keepOnFailure,
                let self,
                self.threadNavigationGeneration == generation,
                self.pendingThreadKey == nil
            {
                self.pendingThreadKey = threadKey
            }
        }
    }
}

// MARK: - WKScriptMessageHandler

extension ViewController: WKScriptMessageHandler {
    func userContentController(
        _ userContentController: WKUserContentController, didReceive message: WKScriptMessage
    ) {
        guard message.name == messageHandlerName,
            message.webView === self.webView,
            let body = message.body as? [String: Any],
            let type = body["type"] as? String
        else {
            return
        }

        switch type {
        case "badge":
            if let count = body["count"] as? Int {
                updateBadge(count: count)
            }

        case "notification":
            if let title = body["title"] as? String,
                let notificationBody = body["body"] as? String,
                let threadKey = body["threadKey"] as? String
            {
                showNotification(title: title, body: notificationBody, threadKey: threadKey)
            }

        case "log":
            if let logMessage = body["message"] as? String {
                WebViewHelpers.logger.info("[Goofy JS] \(logMessage, privacy: .public)")
            }

        case "theme":
            if let backgroundColor = body["backgroundColor"] as? String {
                applyTheme(backgroundColor: backgroundColor)
            }

        case "startWindowDrag":
            chromeController.startWindowDrag()

        case "toggleWindowZoom":
            chromeController.toggleWindowZoom()

        default:
            break
        }
    }
}

// MARK: - WKNavigationDelegate

extension ViewController: WKNavigationDelegate {

    func webView(
        _ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
    ) {
        guard let url = navigationAction.request.url else {
            decisionHandler(.allow)
            return
        }

        let isMainFrame = navigationAction.targetFrame?.isMainFrame ?? true
        switch GoofyPolicy.mainNavigationDecision(
            url: url,
            isMainFrame: isMainFrame,
            shouldPerformDownload: navigationAction.shouldPerformDownload,
            isAuthenticated: isAuthenticated
        ) {
        case .allow:
            decisionHandler(.allow)
        case .download:
            decisionHandler(.download)
        case .openExternally:
            WebViewHelpers.openExternalURL(url)
            decisionHandler(.cancel)
        case .requireLogin:
            isAuthenticated = false
            decisionHandler(.cancel)
            if safariLoginController == nil {
                loginWithSafari(nil)
            }
        case .cancel:
            decisionHandler(.cancel)
        }
    }

    func webView(
        _ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload
    ) {
        download.delegate = self
    }

    func webView(
        _ webView: WKWebView, navigationResponse: WKNavigationResponse,
        didBecome download: WKDownload
    ) {
        download.delegate = self
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        chromeController.applyLayoutToWebView()
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard let url = webView.url else { return }
        reloadController?.didFinishNavigation()
        WebViewHelpers.logger.info(
            "Page finished loading (messages=\(GoofyPolicy.shouldReloadCurrentURLInPlace(url), privacy: .public)): \(url.absoluteString)"
        )
        chromeController.applyLayoutToWebView()

        guard GoofyPolicy.isHTTPS(url),
            GoofyPolicy.hostMatches(url.host, domains: ["facebook.com"]),
            safariLoginController == nil
        else { return }

        // Check if the user is authenticated; if not, open Safari login
        WebViewHelpers.hasFacebookAuthCookie { [weak self] authenticated in
            if authenticated {
                self?.isAuthenticated = true
                self?.deliverPendingThread(keepOnFailure: false)
            } else {
                WebViewHelpers.logger.info(
                    "[Goofy] Not authenticated, opening Safari login window")
                self?.loginWithSafari(nil)
            }
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        WebViewHelpers.logger.error(
            "Navigation failed: \(error.localizedDescription, privacy: .public)")
        reloadController?.didFailNavigation(error)
    }

    func webView(
        _ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!,
        withError error: Error
    ) {
        WebViewHelpers.logger.error(
            "Provisional navigation failed: \(error.localizedDescription, privacy: .public)")
        reloadController?.didFailNavigation(error)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        reloadController?.handleWebContentProcessTerminated()
    }
}

// MARK: - WKUIDelegate

extension ViewController: WKUIDelegate {
    // Handle JavaScript alerts
    func webView(
        _ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
        initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void
    ) {
        WebViewHelpers.presentJavaScriptAlert(message: message, completionHandler: completionHandler)
    }

    // Handle JavaScript confirms
    func webView(
        _ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
        initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void
    ) {
        WebViewHelpers.presentJavaScriptConfirm(
            message: message, completionHandler: completionHandler)
    }

    // Handle file upload picker
    func webView(
        _ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters,
        initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping ([URL]?) -> Void
    ) {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = parameters.allowsMultipleSelection
        panel.canChooseDirectories = parameters.allowsDirectories
        if let window = view.window {
            panel.beginSheetModal(for: window) { response in
                completionHandler(response == .OK ? panel.urls : nil)
            }
        } else {
            completionHandler(panel.runModal() == .OK ? panel.urls : nil)
        }
    }

    // Handle new window requests (target="_blank" links and call popups)
    func webView(
        _ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        guard let url = navigationAction.request.url else {
            return nil
        }
        if url.scheme?.lowercased() == "blob" {
            // Load in current webview so decidePolicyFor can handle it as .download
            webView.load(navigationAction.request)
            return nil
        } else if GoofyPolicy.isCallPopupURL(url) {
            configuration.userContentController = WKUserContentController()
            configuration.mediaTypesRequiringUserActionForPlayback = []
            let controller = CallWindowController(configuration: configuration) {
                [weak self] closed in
                self?.callWindowControllers.removeAll { $0 === closed }
            }
            callWindowControllers.append(controller)
            return controller.webView
        } else {
            WebViewHelpers.openExternalURL(url)
            return nil
        }
    }

    // Handle camera/microphone permission requests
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
}

// MARK: - WKDownloadDelegate

extension ViewController: WKDownloadDelegate {
    @discardableResult
    static func prepareDownloadDestination(at url: URL) throws -> URL? {
        guard FileManager.default.fileExists(atPath: url.path) else {
            return nil
        }

        do {
            var trashedURL: NSURL?
            try FileManager.default.trashItem(at: url, resultingItemURL: &trashedURL)
            return trashedURL as URL?
        } catch let error as NSError
            where error.domain == NSCocoaErrorDomain && error.code == NSFeatureUnsupportedError
        {
            try FileManager.default.removeItem(at: url)
            return nil
        }
    }

    func download(
        _ download: WKDownload, decideDestinationUsing response: URLResponse,
        suggestedFilename: String, completionHandler: @escaping (URL?) -> Void
    ) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = suggestedFilename
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else {
            completionHandler(nil)
            return
        }

        do {
            try Self.prepareDownloadDestination(at: url)
        } catch {
            WebViewHelpers.logger.error(
                "Failed to replace existing file: \(error.localizedDescription, privacy: .public)")
            let alert = NSAlert()
            alert.messageText = "Could Not Replace File"
            alert.informativeText = error.localizedDescription
            alert.alertStyle = .warning
            alert.addButton(withTitle: "OK")
            alert.runModal()
            completionHandler(nil)
            return
        }

        completionHandler(url)
    }

    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        let nsError = error as NSError
        if nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled {
            return
        }
        WebViewHelpers.logger.error(
            "Download failed: \(error.localizedDescription, privacy: .public)")
        let alert = NSAlert()
        alert.messageText = "Download Failed"
        alert.informativeText = error.localizedDescription
        alert.alertStyle = .warning
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }
}

// MARK: - UNUserNotificationCenterDelegate

extension ViewController: UNUserNotificationCenterDelegate {
    // Handle notification when app is in foreground
    func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification,
        withCompletionHandler completionHandler:
            @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        let threadKey = notification.request.content.userInfo["threadKey"] as? String ?? ""
        let options = Self.presentationOptions(
            forThreadKey: threadKey,
            isAppActive: NSApp.isActive,
            isWindowVisible: view.window?.isVisible ?? false,
            isWindowMiniaturized: view.window?.isMiniaturized ?? false,
            currentURL: webView?.url,
            showWhenActive: showNotificationsWhenActive
        )
        completionHandler(options)
    }

    // Handle notification click
    func userNotificationCenter(
        _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let userInfo = response.notification.request.content.userInfo
        if let threadKey = userInfo["threadKey"] as? String {
            navigateToThread(threadKey: threadKey)
        }
        completionHandler()
    }
}

// MARK: - NSMenuItemValidation

extension ViewController: NSMenuItemValidation {
    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if menuItem.action == #selector(toggleNotificationsWhenActive(_:)) {
            menuItem.state = showNotificationsWhenActive ? .on : .off
            return true
        }
        if menuItem.action == #selector(goBack(_:)) {
            return webView?.canGoBack ?? false
        }
        if menuItem.action == #selector(goForward(_:)) {
            return webView?.canGoForward ?? false
        }
        return true
    }
}
