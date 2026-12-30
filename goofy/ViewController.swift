//
//  ViewController.swift
//  goofy
//
//  Created by Daniel Büchele on 02/01/2026.
//

import AVFoundation
import Cocoa
import os
import UserNotifications
import WebKit

class ViewController: NSViewController {

    private var webView: GoofyWebView!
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

    static func shouldAcceptMouseDownForDrag(
        clickCount: Int, modifierFlags: NSEvent.ModifierFlags
    ) -> Bool {
        WindowChromeController.shouldAcceptMouseDownForDrag(
            clickCount: clickCount, modifierFlags: modifierFlags)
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

    private var isInActiveCall: Bool {
        webView.cameraCaptureState != .none || webView.microphoneCaptureState != .none
    }

    // MARK: - Lifecycle

    override func viewDidLoad() {
        super.viewDidLoad()
        setupWebView()
        setupReloadController()
        setupNotifications()
        loadMessenger()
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
        reloadController?.stop()
        chromeController.stop()
        webView?.configuration.userContentController.removeScriptMessageHandler(
            forName: messageHandlerName, contentWorld: .defaultClient)
    }

    // MARK: - WebView Setup

    private func setupWebView() {
        let configuration = WKWebViewConfiguration()
        configuration.preferences.setValue(true, forKey: "developerExtrasEnabled")

        let userContentController = WKUserContentController()

        // Use .defaultClient world to isolate our code from the page's JS
        userContentController.add(
            WeakScriptMessageHandler(self), contentWorld: .defaultClient, name: messageHandlerName)

        // Inject style.css at document start (before page renders)
        if let cssURL = Bundle.main.url(forResource: "style", withExtension: "css"),
            let cssContent = try? String(contentsOf: cssURL, encoding: .utf8)
        {
            let escapedCSS = cssContent
                .replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "`", with: "\\`")
                .replacingOccurrences(of: "$", with: "\\$")
            let initialInsetJS: String
            if let inset = GoofyPolicy.trafficLightsHeaderInsetCSS(
                zoomLevel: Double(zoomLevel), isFullScreen: false)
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
                        \(initialInsetJS)
                    })();
                    """,
                injectionTime: .atDocumentStart,
                forMainFrameOnly: true,
                in: .page
            )
            userContentController.addUserScript(cssScript)
        }

        // Inject content.js at document end
        if let scriptURL = Bundle.main.url(forResource: "content", withExtension: "js"),
            let scriptContent = try? String(contentsOf: scriptURL, encoding: .utf8)
        {
            let userScript = WKUserScript(
                source: scriptContent,
                injectionTime: .atDocumentEnd,
                forMainFrameOnly: true,
                in: .defaultClient
            )
            userContentController.addUserScript(userScript)
        }

        configuration.userContentController = userContentController

        // Create WebView
        webView = GoofyWebView(frame: view.bounds, configuration: configuration)
        webView.translatesAutoresizingMaskIntoConstraints = false
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.underPageBackgroundColor = .windowBackgroundColor

        webView.allowsBackForwardNavigationGestures = true

        // Set custom user agent to appear as Safari
        webView.customUserAgent = WebViewHelpers.safariUserAgent

        webView.pageZoom = zoomLevel

        chromeController.install(in: view, webView: webView) { [weak self] in
            self?.zoomLevel ?? 1.0
        }
    }

    private func setupReloadController() {
        reloadController = ReloadController(
            isLoginActive: { [weak self] in self?.safariLoginController != nil },
            isInActiveCall: { [weak self] in self?.isInActiveCall ?? false },
            hasLoadedURL: { [weak self] in self?.webView.url != nil },
            onReload: { [weak self] _ in
                guard let self else { return }
                if GoofyPolicy.shouldReloadCurrentURLInPlace(self.webView.url) {
                    self.webView.reload()
                } else {
                    self.loadMessenger()
                }
            }
        )
    }

    private func loadMessenger() {
        guard let url = URL(string: "https://www.facebook.com/messages/") else { return }
        let request = URLRequest(url: url)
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

    // MARK: - Reload Action (CMD+R)

    @IBAction func reloadPage(_ sender: Any?) {
        reloadController?.manualReload()
    }

    // MARK: - New Message Action (CMD+N)

    @IBAction func newMessage(_ sender: Any?) {
        let script = "window.__GOOFY.newMessage();"
        webView.evaluateJavaScript(script, in: nil, in: .defaultClient) { result in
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
        webView.evaluateJavaScript(script, in: nil, in: .defaultClient) { result in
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
            }
            self?.view.window?.makeKeyAndOrderFront(nil)
        }
    }

    // MARK: - Log Out Action

    @IBAction func logOut(_ sender: Any?) {
        reloadController?.cancelPending()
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

    func navigateToThread(threadKey: String) {
        webView.callAsyncJavaScript(
            "window.__GOOFY.navigateToThread(threadKey);",
            arguments: ["threadKey": threadKey],
            in: nil,
            in: .defaultClient
        ) { result in
            if case .failure(let error) = result {
                WebViewHelpers.logger.error(
                    "Failed to navigate to thread: \(error.localizedDescription, privacy: .public)"
                )
            }
        }

        // Bring window to front (including restoring from Dock if minimized)
        NSApp.activate(ignoringOtherApps: true)
        if let window = view.window {
            if window.isMiniaturized {
                window.deminiaturize(nil)
            }
            window.makeKeyAndOrderFront(nil)
        }
    }
}

// MARK: - WKScriptMessageHandler

extension ViewController: WKScriptMessageHandler {
    func userContentController(
        _ userContentController: WKUserContentController, didReceive message: WKScriptMessage
    ) {
        guard message.name == messageHandlerName,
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
        if panel.runModal() == .OK {
            completionHandler(panel.urls)
        } else {
            completionHandler(nil)
        }
    }

    // Handle new window requests (target="_blank" links)
    func webView(
        _ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        if let url = navigationAction.request.url {
            if url.scheme?.lowercased() == "blob" {
                // Load in current webview so decidePolicyFor can handle it as .download
                webView.load(navigationAction.request)
            } else {
                WebViewHelpers.openExternalURL(url)
            }
        }
        return nil
    }

    // Handle camera/microphone permission requests
    func webView(
        _ webView: WKWebView,
        requestMediaCapturePermissionFor origin: WKSecurityOrigin,
        initiatedByFrame frame: WKFrameInfo,
        type: WKMediaCaptureType,
        decisionHandler: @escaping (WKPermissionDecision) -> Void
    ) {
        // Only allow HTTPS origins on messenger.com and facebook.com
        guard GoofyPolicy.isAllowedMediaCaptureOrigin(protocol: origin.protocol, host: origin.host)
        else {
            decisionHandler(.deny)
            return
        }

        // Determine which media types are being requested
        let mediaTypes: [AVMediaType] = {
            switch type {
            case .camera:
                return [.video]
            case .microphone:
                return [.audio]
            case .cameraAndMicrophone:
                return [.video, .audio]
            @unknown default:
                return []
            }
        }()

        guard !mediaTypes.isEmpty else {
            decisionHandler(.deny)
            return
        }

        // Check and request permissions sequentially on the main actor to avoid races
        Task { @MainActor in
            let deniedTypes = await self.requestMediaPermissions(for: mediaTypes)
            if deniedTypes.isEmpty {
                decisionHandler(.grant)
            } else {
                decisionHandler(.deny)
                self.showPermissionDeniedAlert(for: deniedTypes)
            }
        }
    }

    private func requestMediaPermissions(for mediaTypes: [AVMediaType]) async -> [AVMediaType] {
        var deniedTypes: [AVMediaType] = []

        for mediaType in mediaTypes {
            let status = AVCaptureDevice.authorizationStatus(for: mediaType)
            switch status {
            case .authorized:
                break
            case .notDetermined:
                let granted = await AVCaptureDevice.requestAccess(for: mediaType)
                if !granted {
                    deniedTypes.append(mediaType)
                }
            case .denied, .restricted:
                deniedTypes.append(mediaType)
            @unknown default:
                deniedTypes.append(mediaType)
            }
        }

        return deniedTypes
    }

    struct PermissionDeniedAlertInfo: Equatable {
        let deviceName: String
        let settingsPane: String?
        let urlString: String
    }

    static func permissionDeniedAlertInfo(for deniedTypes: [AVMediaType])
        -> PermissionDeniedAlertInfo
    {
        let needsCamera = deniedTypes.contains(.video)
        let needsMicrophone = deniedTypes.contains(.audio)

        if needsCamera && needsMicrophone {
            return PermissionDeniedAlertInfo(
                deviceName: "camera and microphone",
                settingsPane: "Camera and Microphone",
                urlString: "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera"
            )
        } else if needsMicrophone {
            return PermissionDeniedAlertInfo(
                deviceName: "microphone",
                settingsPane: "Microphone",
                urlString:
                    "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone"
            )
        } else if needsCamera {
            return PermissionDeniedAlertInfo(
                deviceName: "camera",
                settingsPane: "Camera",
                urlString: "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera"
            )
        } else {
            return PermissionDeniedAlertInfo(
                deviceName: "media device",
                settingsPane: nil,
                urlString: "x-apple.systempreferences:com.apple.preference.security"
            )
        }
    }

    private func showPermissionDeniedAlert(for deniedTypes: [AVMediaType]) {
        let info = Self.permissionDeniedAlertInfo(for: deniedTypes)
        let alert = NSAlert()

        alert.messageText = "\(info.deviceName.capitalized) Access Required"
        if let settingsPane = info.settingsPane {
            alert.informativeText =
                "Goofy needs \(info.deviceName) access for calls. Please enable it in System Settings > Privacy & Security > \(settingsPane)."
        } else {
            alert.informativeText =
                "Goofy needs \(info.deviceName) access for calls. Please enable it in System Settings > Privacy & Security."
        }
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Open System Settings")
        alert.addButton(withTitle: "Cancel")

        if alert.runModal() == .alertFirstButtonReturn {
            if let url = URL(string: info.urlString) {
                NSWorkspace.shared.open(url)
            }
        }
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
        return true
    }
}
