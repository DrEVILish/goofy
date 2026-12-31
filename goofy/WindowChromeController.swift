//
//  WindowChromeController.swift
//  goofy
//
//  Owns window chrome configuration, custom vertical traffic lights, fullscreen
//  transitions, CSS theme syncing, and dead-space window dragging.
//

import Cocoa
import os
import WebKit

final class WindowChromeController: NSObject {
    static let lastThemeColorKey = "LastThemeBackgroundColor"

    let trafficLightsView = VerticalTrafficLightsView(frame: .zero)
    var onWindowShown: (() -> Void)?

    private var themeBackgroundColor: NSColor?
    private var lastPersistedThemeColor: String?
    nonisolated(unsafe) private var mouseEventMonitor: Any?
    private var lastLeftMouseDownEvent: NSEvent?
    private weak var window: NSWindow?
    private weak var webView: WKWebView?
    private var currentZoomLevel: () -> CGFloat = { 1.0 }

    override init() {
        super.init()
        if let savedColor = UserDefaults.standard.string(forKey: Self.lastThemeColorKey),
            let parsed = GoofyPolicy.parseCSSColor(savedColor)
        {
            themeBackgroundColor = NSColor(
                srgbRed: parsed.red, green: parsed.green, blue: parsed.blue, alpha: 1.0)
            trafficLightsView.isDarkSurface = parsed.isDark
            lastPersistedThemeColor = savedColor
        }
    }

    static func shouldAcceptMouseDownForDrag(
        clickCount: Int, modifierFlags: NSEvent.ModifierFlags
    ) -> Bool {
        let disallowed: NSEvent.ModifierFlags = [.command, .control, .option]
        return clickCount == 1 && modifierFlags.intersection(disallowed).isEmpty
    }

    deinit {
        if let monitor = mouseEventMonitor {
            NSEvent.removeMonitor(monitor)
        }
        NotificationCenter.default.removeObserver(self)
    }

    func install(
        in containerView: NSView,
        webView: WKWebView,
        zoomLevelProvider: @escaping () -> CGFloat
    ) {
        self.webView = webView
        self.currentZoomLevel = zoomLevelProvider

        webView.translatesAutoresizingMaskIntoConstraints = false
        webView.underPageBackgroundColor = themeBackgroundColor ?? .windowBackgroundColor

        if trafficLightsView.superview === containerView {
            containerView.addSubview(webView, positioned: .below, relativeTo: trafficLightsView)
        } else {
            containerView.addSubview(webView)
            trafficLightsView.translatesAutoresizingMaskIntoConstraints = false
            containerView.addSubview(trafficLightsView)
            NSLayoutConstraint.activate([
                trafficLightsView.topAnchor.constraint(equalTo: containerView.topAnchor),
                trafficLightsView.leadingAnchor.constraint(equalTo: containerView.leadingAnchor),
                trafficLightsView.widthAnchor.constraint(
                    equalToConstant: VerticalTrafficLightsView.viewWidth),
                trafficLightsView.heightAnchor.constraint(
                    equalToConstant: VerticalTrafficLightsView.viewHeight),
            ])
        }

        NSLayoutConstraint.activate([
            webView.topAnchor.constraint(equalTo: containerView.topAnchor),
            webView.leadingAnchor.constraint(equalTo: containerView.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: containerView.trailingAnchor),
            webView.bottomAnchor.constraint(equalTo: containerView.bottomAnchor),
        ])
    }

    func configure(window: NSWindow) {
        self.window = window

        window.minSize = NSSize(width: 400, height: 600)

        if UserDefaults.standard.string(forKey: "NSWindow Frame MainWindow") == nil {
            window.setContentSize(NSSize(width: 1200, height: 800))
            window.center()
        }

        window.styleMask.insert(.resizable)
        window.styleMask.insert(.fullSizeContentView)
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.titlebarSeparatorStyle = .none
        window.toolbar = nil

        window.backgroundColor = themeBackgroundColor ?? .windowBackgroundColor
        VerticalTrafficLightsView.hideStandardTrafficLights(in: window)

        NotificationCenter.default.removeObserver(self)
        let center = NotificationCenter.default
        center.addObserver(
            self, selector: #selector(windowWillEnterFullScreen(_:)),
            name: NSWindow.willEnterFullScreenNotification, object: window)
        center.addObserver(
            self, selector: #selector(windowDidEnterFullScreen(_:)),
            name: NSWindow.didEnterFullScreenNotification, object: window)
        center.addObserver(
            self, selector: #selector(windowWillExitFullScreen(_:)),
            name: NSWindow.willExitFullScreenNotification, object: window)
        center.addObserver(
            self, selector: #selector(windowDidExitFullScreen(_:)),
            name: NSWindow.didExitFullScreenNotification, object: window)
        center.addObserver(
            self, selector: #selector(windowDidResize(_:)),
            name: NSWindow.didResizeNotification, object: window)
        center.addObserver(
            self, selector: #selector(windowDidBecomeKey(_:)),
            name: NSWindow.didBecomeKeyNotification, object: window)
        center.addObserver(
            self, selector: #selector(windowDidDeminiaturize(_:)),
            name: NSWindow.didDeminiaturizeNotification, object: window)
        center.addObserver(
            self, selector: #selector(windowDidResignKey(_:)),
            name: NSWindow.didResignKeyNotification, object: window)

        if mouseEventMonitor == nil {
            mouseEventMonitor = NSEvent.addLocalMonitorForEvents(
                matching: [.leftMouseDown, .leftMouseUp]
            ) { [weak self] event in
                guard let self, let window = self.window, event.window === window else {
                    return event
                }
                if event.type == .leftMouseDown {
                    if Self.shouldAcceptMouseDownForDrag(
                        clickCount: event.clickCount, modifierFlags: event.modifierFlags)
                    {
                        self.lastLeftMouseDownEvent = event
                    } else {
                        self.lastLeftMouseDownEvent = nil
                    }
                } else if event.type == .leftMouseUp {
                    self.lastLeftMouseDownEvent = nil
                }
                return event
            }
        }

        let isFullScreen = window.styleMask.contains(.fullScreen)
        trafficLightsView.isHidden = isFullScreen
        applyLayoutToWebView(isFullScreen: isFullScreen)
        window.contentView?.needsLayout = true
    }

    func stop() {
        if let monitor = mouseEventMonitor {
            NSEvent.removeMonitor(monitor)
            mouseEventMonitor = nil
        }
        lastLeftMouseDownEvent = nil
        NotificationCenter.default.removeObserver(self)
    }

    @discardableResult
    func applyTheme(backgroundColor: String, persist: Bool = true) -> Bool {
        guard let parsed = GoofyPolicy.parseCSSColor(backgroundColor) else { return false }
        let color = NSColor(
            srgbRed: parsed.red, green: parsed.green, blue: parsed.blue, alpha: 1.0)
        themeBackgroundColor = color
        webView?.underPageBackgroundColor = color
        window?.backgroundColor = color
        trafficLightsView.isDarkSurface = parsed.isDark
        if persist && lastPersistedThemeColor != backgroundColor {
            lastPersistedThemeColor = backgroundColor
            UserDefaults.standard.set(backgroundColor, forKey: Self.lastThemeColorKey)
        }
        WebViewHelpers.logger.info(
            "Applied theme background color: \(backgroundColor, privacy: .public)")
        return true
    }

    func applyLayoutToWebView(isFullScreen: Bool? = nil) {
        guard let webView else { return }
        let fullScreen = isFullScreen ?? (window?.styleMask.contains(.fullScreen) ?? false)
        let insetJS: String
        if let inset = GoofyPolicy.trafficLightsHeaderInsetCSS(
            zoomLevel: Double(currentZoomLevel()), isFullScreen: fullScreen)
        {
            insetJS =
                "document.documentElement.style.setProperty('--goofy-traffic-lights-inset', '\(inset)');"
        } else {
            insetJS =
                "document.documentElement.style.removeProperty('--goofy-traffic-lights-inset');"
        }
        let script = """
            if (document.documentElement) {
                document.documentElement.classList.toggle('goofy-fullscreen', \(fullScreen ? "true" : "false"));
                \(insetJS)
            }
            """
        webView.evaluateJavaScript(script, in: nil, in: .page) { result in
            if case .failure(let error) = result {
                WebViewHelpers.logger.error(
                    "Failed to update titlebar layout: \(error.localizedDescription, privacy: .public)"
                )
            }
        }
    }

    func startWindowDrag() {
        guard let window,
            !window.styleMask.contains(.fullScreen),
            (NSEvent.pressedMouseButtons & 1) != 0,
            let downEvent = lastLeftMouseDownEvent,
            downEvent.type == .leftMouseDown,
            downEvent.window === window
        else {
            return
        }
        lastLeftMouseDownEvent = nil
        window.performDrag(with: downEvent)
    }

    func toggleWindowZoom() {
        guard let window, !window.styleMask.contains(.fullScreen) else {
            return
        }
        window.performZoom(nil)
    }

    @objc private func windowWillEnterFullScreen(_ notification: Notification) {
        trafficLightsView.isHidden = true
        applyLayoutToWebView(isFullScreen: true)
    }

    @objc private func windowDidEnterFullScreen(_ notification: Notification) {
        trafficLightsView.isHidden = true
        applyLayoutToWebView(isFullScreen: true)
    }

    @objc private func windowWillExitFullScreen(_ notification: Notification) {
        guard let window else { return }
        VerticalTrafficLightsView.hideStandardTrafficLights(in: window)
    }

    @objc private func windowDidExitFullScreen(_ notification: Notification) {
        guard let window else { return }
        VerticalTrafficLightsView.hideStandardTrafficLights(in: window)
        trafficLightsView.isHidden = false
        applyLayoutToWebView(isFullScreen: false)
    }

    @objc private func windowDidResize(_ notification: Notification) {
        guard let window, !window.styleMask.contains(.fullScreen) else { return }
        VerticalTrafficLightsView.hideStandardTrafficLights(in: window)
    }

    @objc private func windowDidBecomeKey(_ notification: Notification) {
        onWindowShown?()
    }

    @objc private func windowDidDeminiaturize(_ notification: Notification) {
        onWindowShown?()
    }

    @objc private func windowDidResignKey(_ notification: Notification) {
        lastLeftMouseDownEvent = nil
    }
}

// MARK: - Custom WebView

/// WKWebView subclass that passes through only a slim top drag strip in windowed mode
/// so the window can be dragged without blocking clicks on the sidebar header or controls.
class GoofyWebView: WKWebView {
    static let topDragStripHeight: CGFloat = 10

    override func hitTest(_ point: NSPoint) -> NSView? {
        if window?.styleMask.contains(.fullScreen) == true {
            return super.hitTest(point)
        }
        let localY = point.y - frame.minY
        if localY > bounds.height - Self.topDragStripHeight {
            return nil
        }
        return super.hitTest(point)
    }
}
