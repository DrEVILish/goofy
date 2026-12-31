import AVFoundation
import Cocoa
import UserNotifications
import WebKit

@main
enum WebKitIntegrationTests {
    static var passed = 0
    static var failed = 0

    static func expectEqual<T: Equatable>(
        _ actual: T,
        _ expected: T,
        _ label: String,
        line: Int = #line
    ) {
        if actual == expected {
            passed += 1
        } else {
            failed += 1
            print("FAIL [line \(line)] \(label): expected \(expected), got \(actual)")
        }
    }

    static func expectTrue(
        _ condition: Bool,
        _ label: String,
        line: Int = #line
    ) {
        expectEqual(condition, true, label, line: line)
    }

    static func pumpUntil(timeout: TimeInterval = 10.0, condition: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return true }
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        }
        return condition()
    }

    static func evalJS(
        _ webView: WKWebView,
        _ script: String,
        in world: WKContentWorld = .page
    ) -> (Any?, Error?) {
        var done = false
        var value: Any?
        var err: Error?
        if world == .page {
            webView.evaluateJavaScript(script) { v, e in
                value = v
                err = e
                done = true
            }
        } else {
            webView.callAsyncJavaScript(script, arguments: [:], in: nil, in: world) { result in
                switch result {
                case .success(let v):
                    value = v
                case .failure(let e):
                    err = e
                }
                done = true
            }
        }
        let finished = pumpUntil(timeout: 5.0) { done }
        if !finished {
            return (nil, NSError(domain: "WebKitIntegrationTests", code: 1, userInfo: [NSLocalizedDescriptionKey: "JS evaluation timed out"]))
        }
        return (value, err)
    }

    final class DummyHandler: NSObject, WKScriptMessageHandler {
        func userContentController(
            _ userContentController: WKUserContentController, didReceive message: WKScriptMessage
        ) {}
    }

    final class CaptureHandler: NSObject, WKScriptMessageHandler {
        var messages: [[String: Any]] = []

        func userContentController(
            _ userContentController: WKUserContentController, didReceive message: WKScriptMessage
        ) {
            if let body = message.body as? [String: Any] {
                messages.append(body)
            }
        }

        var badgeCounts: [Int] {
            messages.compactMap { msg in
                guard msg["type"] as? String == "badge", let count = msg["count"] as? Int else {
                    return nil
                }
                return count
            }
        }

        var notifications: [[String: Any]] {
            messages.filter { $0["type"] as? String == "notification" }
        }
    }

    final class NavWaiter: NSObject, WKNavigationDelegate {
        var finished = false
        var failedError: Error?

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            finished = true
        }

        func webView(
            _ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error
        ) {
            failedError = error
            finished = true
        }

        func webView(
            _ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!,
            withError error: Error
        ) {
            failedError = error
            finished = true
        }
    }

    static func testSafariUserAgent() {
        let ua = WebViewHelpers.safariUserAgent
        let os = ProcessInfo.processInfo.operatingSystemVersion
        let versionToken = "\(os.majorVersion)_\(os.minorVersion)_\(os.patchVersion)"
        expectTrue(ua.contains("Macintosh; Intel Mac OS X"), "UA has macOS token")
        expectTrue(ua.contains(versionToken), "UA includes live OS version \(versionToken)")
        expectTrue(ua.contains("AppleWebKit/605.1.15"), "UA includes WebKit token")
        expectTrue(ua.contains("Safari/605.1.15"), "UA includes Safari token")
    }

    static func testWeakScriptMessageHandler() {
        let ucc = WKUserContentController()
        weak var weakDummy: DummyHandler?
        autoreleasepool {
            let dummy = DummyHandler()
            weakDummy = dummy
            ucc.add(WeakScriptMessageHandler(dummy), contentWorld: .defaultClient, name: "test")
        }
        expectTrue(weakDummy == nil, "WeakScriptMessageHandler breaks retain cycle")
        ucc.removeScriptMessageHandler(forName: "test", contentWorld: .defaultClient)
    }

    static func testWeakScriptMessageHandlerForwardingAndPostDealloc() {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        let ucc = WKUserContentController()
        config.userContentController = ucc

        var capture: CaptureHandler? = CaptureHandler()
        weak var weakCapture: CaptureHandler?
        autoreleasepool {
            if let handler = capture {
                weakCapture = handler
                ucc.add(WeakScriptMessageHandler(handler), contentWorld: .defaultClient, name: "fwd")
            }
        }

        let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 400, height: 300), configuration: config)
        let navWaiter = NavWaiter()
        webView.navigationDelegate = navWaiter
        webView.loadHTMLString("<!doctype html><html><body></body></html>", baseURL: URL(string: "https://www.facebook.com/messages/")!)
        expectTrue(pumpUntil(timeout: 10.0) { navWaiter.finished }, "forwarding page loaded")

        let (_, firstErr) = evalJS(
            webView,
            "window.webkit.messageHandlers.fwd.postMessage({hello: 'world'});",
            in: .defaultClient
        )
        expectTrue(firstErr == nil, "posted message while target alive")
        expectTrue(pumpUntil(timeout: 2.0) { capture?.messages.count == 1 }, "forwarded message delivered")
        expectEqual(capture?.messages.first?["hello"] as? String, "world", "forwarded message payload matches")

        autoreleasepool {
            capture = nil
        }
        expectTrue(weakCapture == nil, "forwarding target deallocated")

        let (_, secondErr) = evalJS(
            webView,
            "window.webkit.messageHandlers.fwd.postMessage({after: 'dealloc'});",
            in: .defaultClient
        )
        expectTrue(secondErr == nil, "post after target dealloc did not error or crash")
        _ = pumpUntil(timeout: 0.2) { false }
        ucc.removeScriptMessageHandler(forName: "fwd", contentWorld: .defaultClient)
    }

    static func testVerticalTrafficLightsAndTopDragStrip() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 900, height: 640),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.titlebarSeparatorStyle = .none
        window.toolbar = nil

        let container = NSView(frame: NSRect(x: 0, y: 0, width: 900, height: 640))
        window.contentView = container

        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        let webView = GoofyWebView(frame: .zero, configuration: config)
        webView.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(webView)

        let trafficLights = VerticalTrafficLightsView(frame: .zero)
        trafficLights.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(trafficLights)

        NSLayoutConstraint.activate([
            webView.topAnchor.constraint(equalTo: container.topAnchor),
            webView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            webView.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            trafficLights.topAnchor.constraint(equalTo: container.topAnchor),
            trafficLights.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            trafficLights.widthAnchor.constraint(equalToConstant: VerticalTrafficLightsView.viewWidth),
            trafficLights.heightAnchor.constraint(equalToConstant: VerticalTrafficLightsView.viewHeight),
        ])

        VerticalTrafficLightsView.hideStandardTrafficLights(in: window)
        container.layoutSubtreeIfNeeded()
        window.layoutIfNeeded()

        for buttonType: NSWindow.ButtonType in [.closeButton, .miniaturizeButton, .zoomButton] {
            expectTrue(
                window.standardWindowButton(buttonType)?.isHidden == true,
                "standard window button \(buttonType.rawValue) is hidden"
            )
        }

        let closeFrame = trafficLights.closeButton.frame
        let minFrame = trafficLights.minimizeButton.frame
        let zoomFrame = trafficLights.zoomButton.frame
        expectEqual(closeFrame.minX, 12, "close button x == 12")
        expectEqual(minFrame.minX, 12, "minimize button x == 12")
        expectEqual(zoomFrame.minX, 12, "zoom button x == 12")
        expectEqual(VerticalTrafficLightsView.viewHeight, 52, "traffic light viewHeight == 52")
        expectEqual(closeFrame.minY, 7, "close button y == 7")
        expectEqual(minFrame.minY, 22, "minimize button y == 22")
        expectEqual(zoomFrame.minY, 37, "zoom button y == 37")
        expectTrue(
            closeFrame.minY < minFrame.minY && minFrame.minY < zoomFrame.minY,
            "traffic lights stacked vertically (ys=\(closeFrame.minY),\(minFrame.minY),\(zoomFrame.minY))"
        )
        expectTrue(
            closeFrame.minY >= 0 && zoomFrame.maxY <= VerticalTrafficLightsView.viewHeight,
            "traffic lights fit inside 52pt height"
        )

        expectTrue(
            webView.hitTest(NSPoint(x: 120, y: webView.frame.maxY - 4)) == nil,
            "top 10pt drag strip passes through for window dragging"
        )
        expectTrue(
            webView.hitTest(NSPoint(x: 60, y: webView.frame.maxY - 28)) != nil,
            "left sidebar header clicks at y-28 reach web content"
        )
        expectTrue(
            webView.hitTest(NSPoint(x: 310, y: webView.frame.maxY - 28)) != nil,
            "right sidebar header clicks at y-28 reach web content"
        )

        if let themeFrame = container.superview {
            for (name, button) in [
                ("close", trafficLights.closeButton!),
                ("minimize", trafficLights.minimizeButton!),
                ("zoom", trafficLights.zoomButton!),
            ] {
                let centerInLights = NSPoint(x: button.frame.midX, y: button.frame.midY)
                let pointInTheme = themeFrame.convert(centerInLights, from: trafficLights)
                let hit = themeFrame.hitTest(pointInTheme)
                expectTrue(
                    hit === button,
                    "NSThemeFrame hitTest hits vertical \(name) button (got \(String(describing: hit)))"
                )
            }
        } else {
            expectTrue(false, "window contentView has superview NSThemeFrame")
        }

        window.close()
    }

    static func testVerticalTrafficLightsActionsAndDragGuard() {
        final class CloseSpyDelegate: NSObject, NSWindowDelegate {
            var closeRequested = false
            func windowShouldClose(_ sender: NSWindow) -> Bool {
                closeRequested = true
                return false
            }
        }

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 500, height: 400),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        let spyDelegate = CloseSpyDelegate()
        window.delegate = spyDelegate

        let trafficLights = VerticalTrafficLightsView(
            frame: NSRect(x: 0, y: 0, width: VerticalTrafficLightsView.viewWidth, height: VerticalTrafficLightsView.viewHeight)
        )
        window.contentView?.addSubview(trafficLights)

        expectEqual(trafficLights.closeButton.accessibilityLabel(), "Close", "close button accessibility label")
        expectEqual(trafficLights.minimizeButton.accessibilityLabel(), "Minimize", "minimize button accessibility label")
        expectEqual(trafficLights.zoomButton.accessibilityLabel(), "Full Screen", "zoom button accessibility label")

        trafficLights.isDarkSurface = true
        expectTrue(trafficLights.closeButton.isDarkSurface, "isDarkSurface propagates to buttons")
        trafficLights.isDarkSurface = false
        expectTrue(!trafficLights.closeButton.isDarkSurface, "isDarkSurface false propagates to buttons")

        trafficLights.closeButton.performClick(nil)
        expectTrue(spyDelegate.closeRequested, "vertical close button invokes windowShouldClose")

        expectTrue(WindowChromeController.shouldAcceptMouseDownForDrag(clickCount: 1, modifierFlags: []), "single unmodified click accepted for drag")
        expectTrue(!WindowChromeController.shouldAcceptMouseDownForDrag(clickCount: 2, modifierFlags: []), "double click rejected for drag")
        expectTrue(!WindowChromeController.shouldAcceptMouseDownForDrag(clickCount: 1, modifierFlags: [.command]), "command-click rejected for drag")
        expectTrue(!WindowChromeController.shouldAcceptMouseDownForDrag(clickCount: 1, modifierFlags: [.control]), "control-click rejected for drag")
        expectTrue(!WindowChromeController.shouldAcceptMouseDownForDrag(clickCount: 1, modifierFlags: [.option]), "option-click rejected for drag")

        window.delegate = nil
        window.close()
    }

    static func testReloadControllerLifecycle() {
        var loginActive = false
        var appActive = true
        var inActiveCall = false
        var loadedURL = true
        var reloadedReasons: [String] = []
        var scheduled: [(delay: TimeInterval, item: DispatchWorkItem)] = []

        let controller = ReloadController(
            isLoginActive: { loginActive },
            isAppActive: { appActive },
            isInActiveCall: { inActiveCall },
            hasLoadedURL: { loadedURL },
            onReload: { reason in reloadedReasons.append(reason) },
            scheduleAfter: { delay, work in
                let item = DispatchWorkItem(block: work)
                scheduled.append((delay, item))
                return item
            }
        )

        // Cancelled and policy errors do not schedule retries
        controller.didFailNavigation(NSError(domain: NSURLErrorDomain, code: NSURLErrorCancelled))
        controller.didFailNavigation(NSError(domain: "WebKitErrorDomain", code: 102))
        expectEqual(scheduled.count, 0, "cancelled and policy errors do not schedule retry")
        expectTrue(!controller.lastLoadFailed, "ignored errors do not mark lastLoadFailed")

        // Retryable errors back off [3, 6, 12] and cap at 3 attempts
        let offlineError = NSError(domain: NSURLErrorDomain, code: NSURLErrorNotConnectedToInternet)
        controller.didFailNavigation(offlineError)
        controller.didFailNavigation(offlineError)
        controller.didFailNavigation(offlineError)
        controller.didFailNavigation(offlineError)
        expectEqual(scheduled.map(\.delay), [3, 6, 12], "navigation retry backoff is [3, 6, 12]")
        expectTrue(controller.lastLoadFailed, "retryable error marks lastLoadFailed")

        // didFinishNavigation resets retry state and cancels queued retry
        controller.didFinishNavigation()
        expectEqual(controller.retryAttempts, 0, "didFinishNavigation resets retryAttempts")
        expectTrue(!controller.lastLoadFailed, "didFinishNavigation clears lastLoadFailed")
        expectTrue(scheduled.last?.item.isCancelled == true, "didFinishNavigation cancels pending retry")

        // Active app defers timer reload, resignActive schedules grace-delayed flush only when not on a call
        scheduled.removeAll()
        appActive = true
        inActiveCall = false
        controller.handleTimerFired()
        expectTrue(controller.reloadPending, "active app defers timer reload")
        expectEqual(reloadedReasons.count, 0, "deferred timer does not reload immediately")

        appActive = false
        inActiveCall = true
        controller.handleApplicationDidResignActive()
        expectEqual(scheduled.count, 0, "active call blocks scheduling deferred background reload")
        expectEqual(reloadedReasons.count, 0, "active call blocks deferred background reload")

        inActiveCall = false
        controller.handleApplicationDidResignActive()
        expectEqual(
            scheduled.map(\.delay),
            [GoofyPolicy.resignActiveReloadGraceDelay],
            "resignActive schedules grace-delayed reload when idle"
        )
        expectEqual(reloadedReasons.count, 0, "resignActive does not reload immediately")
        scheduled.last?.item.perform()
        expectEqual(reloadedReasons, ["deferred-background"], "resignActive flushes deferred reload after grace delay")
        expectTrue(!controller.reloadPending, "reloadPending cleared after flush")

        // Login active blocks automatic reload
        loginActive = true
        appActive = false
        controller.handleTimerFired()
        expectEqual(reloadedReasons.count, 1, "login active blocks automatic timer reload")
        loginActive = false

        // WebContent termination recovers [1, 3, 10] and stops on 4th consecutive crash
        scheduled.removeAll()
        controller.handleWebContentProcessTerminated()
        controller.handleWebContentProcessTerminated()
        controller.handleWebContentProcessTerminated()
        controller.handleWebContentProcessTerminated()
        expectEqual(scheduled.map(\.delay), [1, 3, 10], "process recovery backoff is [1, 3, 10]")
        expectEqual(controller.processRecoveryAttempts, 3, "process recovery capped at 3 attempts")

        // Execute queued recovery item -> reloads
        scheduled.last?.item.perform()
        expectEqual(reloadedReasons.last, "process-terminated-2", "scheduled process recovery triggers reload")

        // Manual reload cancels pending work and resets retry & recovery counters
        controller.didFailNavigation(offlineError)
        controller.manualReload()
        expectEqual(reloadedReasons.last, "manual", "manualReload triggers reload")
        expectEqual(controller.retryAttempts, 0, "manualReload resets retryAttempts")
        expectEqual(controller.processRecoveryAttempts, 0, "manualReload resets processRecoveryAttempts")

        loadedURL = false
        scheduled.removeAll()
        controller.handleNetworkStatus(isConnected: true)
        expectEqual(scheduled.map(\.delay), [1], "connected with nil url schedules network-restored reload")
        controller.stop()
    }

    static func testReloadControllerResignGraceAndDraftProtection() {
        var appActive = true
        var hasDraft = false
        var draftChecks = 0
        var reloadedReasons: [String] = []
        var scheduled: [(delay: TimeInterval, item: DispatchWorkItem)] = []

        let controller = ReloadController(
            isLoginActive: { false },
            isAppActive: { appActive },
            isInActiveCall: { false },
            hasLoadedURL: { true },
            onReload: { reason in reloadedReasons.append(reason) },
            scheduleAfter: { delay, work in
                let item = DispatchWorkItem(block: work)
                scheduled.append((delay, item))
                return item
            },
            resignActiveGraceDelay: 60.0,
            checkHasUnsentDraft: { completion in
                draftChecks += 1
                completion(hasDraft)
            },
            memoryFootprintMB: { 123.4 }
        )

        // 1. didBecomeActive cancels resign grace delay while preserving reloadPending
        controller.handleTimerFired()
        expectTrue(controller.reloadPending, "grace test: active timer sets reloadPending")
        appActive = false
        controller.handleApplicationDidResignActive()
        expectEqual(scheduled.map(\.delay), [60.0], "grace test: resignActive schedules 60s delay")
        let cancelledItem = scheduled[0].item
        appActive = true
        controller.handleApplicationDidBecomeActive()
        expectTrue(cancelledItem.isCancelled, "didBecomeActive cancels resign grace work item")
        expectTrue(controller.reloadPending, "didBecomeActive preserves reloadPending")
        cancelledItem.perform()
        expectEqual(reloadedReasons.count, 0, "cancelled resign grace item does not reload even if invoked")

        // 2. Resign grace fires after delay when inactive and idle and no draft
        scheduled.removeAll()
        appActive = false
        controller.handleApplicationDidResignActive()
        expectEqual(scheduled.count, 1, "second resignActive schedules grace item")
        scheduled[0].item.perform()
        expectEqual(draftChecks, 1, "deferred-background checks unsent draft")
        expectEqual(reloadedReasons, ["deferred-background"], "grace reload runs when no unsent draft")
        expectTrue(!controller.reloadPending, "reloadPending cleared after grace reload")

        // 3. Unsent draft defers both timer and deferred-background reloads and keeps reloadPending true
        hasDraft = true
        controller.handleTimerFired()
        expectEqual(draftChecks, 2, "timer reload checks unsent draft when inactive")
        expectEqual(reloadedReasons.count, 1, "unsent draft defers timer reload")
        expectTrue(controller.reloadPending, "unsent draft keeps reloadPending true after timer")

        scheduled.removeAll()
        controller.handleApplicationDidResignActive()
        expectEqual(scheduled.count, 1, "resignActive schedules grace reload while draft exists")
        scheduled[0].item.perform()
        expectEqual(draftChecks, 3, "deferred-background re-checks unsent draft")
        expectEqual(reloadedReasons.count, 1, "unsent draft defers deferred-background reload")
        expectTrue(controller.reloadPending, "unsent draft keeps reloadPending true after deferred-background")

        // 4. Wake and manualReload bypass draft check; manualReload cancels pending grace item
        scheduled.removeAll()
        controller.handleSystemDidWake()
        expectEqual(scheduled.map(\.delay), [2.5], "wake schedules 2.5s reload")
        scheduled[0].item.perform()
        expectEqual(draftChecks, 3, "wake reload bypasses draft check")
        expectEqual(reloadedReasons.last, "wake", "wake reload executes even with draft")

        scheduled.removeAll()
        appActive = true
        controller.handleTimerFired()
        appActive = false
        controller.handleApplicationDidResignActive()
        expectEqual(scheduled.count, 1, "grace item queued before manualReload")
        let preManualGraceItem = scheduled[0].item
        controller.manualReload()
        expectTrue(preManualGraceItem.isCancelled, "manualReload cancels pending grace work item")
        expectEqual(draftChecks, 3, "manualReload bypasses draft check")
        expectEqual(reloadedReasons.last, "manual", "manualReload executes even with draft")
        expectTrue(!controller.reloadPending, "manualReload clears reloadPending")

        controller.stop()
    }

    static func testReloadControllerAsyncDraftCheckRaceGuards() {
        func makeHarness() -> (
            controller: ReloadController,
            getCompletions: () -> [(Bool) -> Void],
            getReloads: () -> [String],
            setAppActive: (Bool) -> Void,
            setInActiveCall: (Bool) -> Void,
            setLoginActive: (Bool) -> Void
        ) {
            var appActive = false
            var inActiveCall = false
            var loginActive = false
            var reloads: [String] = []
            var completions: [(Bool) -> Void] = []

            let controller = ReloadController(
                isLoginActive: { loginActive },
                isAppActive: { appActive },
                isInActiveCall: { inActiveCall },
                hasLoadedURL: { true },
                onReload: { reason in reloads.append(reason) },
                scheduleAfter: { _, work in DispatchWorkItem(block: work) },
                checkHasUnsentDraft: { completion in completions.append(completion) },
                memoryFootprintMB: { 100.0 }
            )
            return (
                controller,
                { completions },
                { reloads },
                { appActive = $0 },
                { inActiveCall = $0 },
                { loginActive = $0 }
            )
        }

        // 1. Control: completion(false) with unchanged state performs timer reload
        let c1 = makeHarness()
        c1.controller.handleTimerFired()
        expectEqual(c1.getCompletions().count, 1, "async draft control captures completion")
        c1.getCompletions()[0](false)
        expectEqual(c1.getReloads(), ["timer"], "async draft control reloads on false")
        expectTrue(!c1.controller.reloadPending, "async draft control clears reloadPending")
        c1.controller.stop()

        // 2. appActive flips true before reply
        let c2 = makeHarness()
        c2.controller.handleTimerFired()
        c2.setAppActive(true)
        c2.getCompletions()[0](false)
        expectEqual(c2.getReloads(), [], "appActive flip blocks stale draft-checked reload")
        expectTrue(c2.controller.reloadPending, "appActive flip keeps reloadPending true")
        c2.controller.stop()

        // 3. inActiveCall flips true before reply
        let c3 = makeHarness()
        c3.controller.handleTimerFired()
        c3.setInActiveCall(true)
        c3.getCompletions()[0](false)
        expectEqual(c3.getReloads(), [], "inActiveCall flip blocks stale draft-checked reload")
        expectTrue(c3.controller.reloadPending, "inActiveCall flip keeps reloadPending true")
        c3.controller.stop()

        // 4. loginActive flips true before reply
        let c4 = makeHarness()
        c4.controller.handleTimerFired()
        c4.setLoginActive(true)
        c4.getCompletions()[0](false)
        expectEqual(c4.getReloads(), [], "loginActive flip blocks stale draft-checked reload")
        expectTrue(!c4.controller.reloadPending, "loginActive flip leaves reloadPending false")
        c4.controller.stop()

        // 5. manualReload runs before stale reply (both false and true)
        let c5a = makeHarness()
        c5a.controller.handleTimerFired()
        c5a.controller.manualReload()
        c5a.getCompletions()[0](false)
        expectEqual(c5a.getReloads(), ["manual"], "stale false reply after manualReload adds no reload")
        expectTrue(!c5a.controller.reloadPending, "stale false reply after manualReload keeps reloadPending false")
        c5a.controller.stop()

        let c5b = makeHarness()
        c5b.controller.handleTimerFired()
        c5b.controller.manualReload()
        c5b.getCompletions()[0](true)
        expectEqual(c5b.getReloads(), ["manual"], "stale true reply after manualReload adds no reload")
        expectTrue(!c5b.controller.reloadPending, "stale true reply after manualReload cannot restore reloadPending")
        c5b.controller.stop()

        // 6. didFinishNavigation runs before stale reply (both false and true)
        let c6a = makeHarness()
        c6a.controller.handleTimerFired()
        c6a.controller.didFinishNavigation()
        c6a.getCompletions()[0](false)
        expectEqual(c6a.getReloads(), [], "stale false reply after didFinishNavigation fires no reload")
        expectTrue(!c6a.controller.reloadPending, "stale false reply after didFinishNavigation leaves reloadPending false")
        c6a.controller.stop()

        let c6b = makeHarness()
        c6b.controller.handleTimerFired()
        c6b.controller.didFinishNavigation()
        c6b.getCompletions()[0](true)
        expectEqual(c6b.getReloads(), [], "stale true reply after didFinishNavigation fires no reload")
        expectTrue(!c6b.controller.reloadPending, "stale true reply after didFinishNavigation cannot restore reloadPending")
        c6b.controller.stop()
    }

    static func testCurrentMemoryFootprintMB() {
        let footprint = WebViewHelpers.currentMemoryFootprintMB()
        expectTrue(footprint != nil, "currentMemoryFootprintMB returns a value")
        if let footprint {
            expectTrue(footprint.isFinite && footprint > 0, "currentMemoryFootprintMB is positive finite (got \(footprint))")
        }
    }

    static func testWindowChromeControllerThemeAndDragGuard() {
        let defaults = UserDefaults.standard
        let themeKey = WindowChromeController.lastThemeColorKey
        let prevTheme = defaults.object(forKey: themeKey)
        defer {
            if let prevTheme {
                defaults.set(prevTheme, forKey: themeKey)
            } else {
                defaults.removeObject(forKey: themeKey)
            }
        }
        defaults.removeObject(forKey: themeKey)

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 800, height: 600),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        let container = NSView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
        window.contentView = container

        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        let webView = GoofyWebView(frame: .zero, configuration: config)
        let chrome = WindowChromeController()
        chrome.install(in: container, webView: webView) { 1.0 }
        chrome.configure(window: window)

        expectTrue(window.standardWindowButton(.closeButton)?.isHidden == true, "chrome hides close button")
        expectTrue(window.toolbar == nil, "chrome clears toolbar")
        expectTrue(chrome.applyTheme(backgroundColor: "rgb(37, 39, 40)"), "dark theme applied")
        expectTrue(chrome.trafficLightsView.isDarkSurface, "dark theme sets isDarkSurface true")
        expectEqual(defaults.string(forKey: themeKey), "rgb(37, 39, 40)", "dark theme persisted in UserDefaults")

        // Fresh WindowChromeController preloads persisted theme color before first paint
        let preloadedChrome = WindowChromeController()
        expectTrue(preloadedChrome.trafficLightsView.isDarkSurface, "fresh chrome preloads dark surface from UserDefaults")

        expectTrue(chrome.applyTheme(backgroundColor: "rgb(255, 255, 255)"), "light theme applied")
        expectTrue(!chrome.trafficLightsView.isDarkSurface, "light theme sets isDarkSurface false")
        expectEqual(defaults.string(forKey: themeKey), "rgb(255, 255, 255)", "light theme persisted in UserDefaults")
        expectTrue(!chrome.applyTheme(backgroundColor: "transparent"), "invalid theme rejected")
        expectTrue(WindowChromeController.shouldAcceptMouseDownForDrag(clickCount: 1, modifierFlags: []), "chrome accepts unmodified single click")
        expectTrue(!WindowChromeController.shouldAcceptMouseDownForDrag(clickCount: 1, modifierFlags: [.command]), "chrome rejects command click")

        NotificationCenter.default.post(name: NSWindow.didEnterFullScreenNotification, object: window)
        expectTrue(chrome.trafficLightsView.isHidden, "didEnterFullScreen hides vertical traffic lights")
        NotificationCenter.default.post(name: NSWindow.didExitFullScreenNotification, object: window)
        expectTrue(!chrome.trafficLightsView.isHidden, "didExitFullScreen restores vertical traffic lights")

        chrome.stop()
        window.close()
    }

    static func testZoomLevelClamping() {
        expectEqual(ViewController.resolvedZoomLevel(stored: 0), 1.0, "default zoom when unset")
        expectEqual(ViewController.resolvedZoomLevel(stored: 0.1), 0.5, "stored zoom clamped to min 0.5")
        expectEqual(ViewController.resolvedZoomLevel(stored: 5.0), 3.0, "stored zoom clamped to max 3.0")
        expectEqual(ViewController.resolvedZoomLevel(stored: 1.5), 1.5, "normal stored zoom preserved")
        expectEqual(ViewController.clampZoomLevel(0.2), 0.5, "clamp min 0.5")
        expectEqual(ViewController.clampZoomLevel(4.2), 3.0, "clamp max 3.0")
        expectEqual(ViewController.clampZoomLevel(1.25), 1.25, "clamp preserves in-range")
    }

    static func testPermissionDeniedAlertInfo() {
        let cam = WebViewHelpers.permissionDeniedAlertInfo(for: [.video])
        expectEqual(cam.deviceName, "camera", "camera deviceName")
        expectEqual(cam.settingsPane, "Camera", "camera settingsPane")
        expectTrue(cam.urlString.hasSuffix("Privacy_Camera"), "camera settings URL")

        let mic = WebViewHelpers.permissionDeniedAlertInfo(for: [.audio])
        expectEqual(mic.deviceName, "microphone", "mic deviceName")
        expectEqual(mic.settingsPane, "Microphone", "mic settingsPane")
        expectTrue(mic.urlString.hasSuffix("Privacy_Microphone"), "mic settings URL")

        let both = WebViewHelpers.permissionDeniedAlertInfo(for: [.video, .audio])
        expectEqual(both.deviceName, "camera and microphone", "both deviceName")
        expectEqual(both.settingsPane, "Camera and Microphone", "both settingsPane wording")
        expectTrue(both.urlString.hasSuffix("Privacy_Camera"), "both settings URL")

        let none = WebViewHelpers.permissionDeniedAlertInfo(for: [])
        expectEqual(none.deviceName, "media device", "unknown deviceName")
        expectTrue(none.settingsPane == nil, "unknown settingsPane is nil")
    }

    static func testNotificationPresentationOptions() {
        let threadURL = URL(string: "https://www.facebook.com/messages/t/12345/")!
        let e2eeURL = URL(string: "https://www.facebook.com/messages/e2ee/t/67890/?ref=notif")!

        expectEqual(
            ViewController.presentationOptions(
                forThreadKey: "/messages/t/12345",
                isAppActive: false,
                isWindowVisible: true,
                isWindowMiniaturized: false,
                currentURL: threadURL,
                showWhenActive: false
            ),
            [.banner, .sound],
            "inactive app presents banner and sound"
        )
        expectEqual(
            ViewController.presentationOptions(
                forThreadKey: "/messages/t/12345",
                isAppActive: true,
                isWindowVisible: false,
                isWindowMiniaturized: false,
                currentURL: threadURL,
                showWhenActive: false
            ),
            [.banner, .sound],
            "hidden window presents banner and sound"
        )
        expectEqual(
            ViewController.presentationOptions(
                forThreadKey: "/messages/t/12345",
                isAppActive: true,
                isWindowVisible: true,
                isWindowMiniaturized: true,
                currentURL: threadURL,
                showWhenActive: false
            ),
            [.banner, .sound],
            "miniaturized window presents banner and sound"
        )
        expectEqual(
            ViewController.presentationOptions(
                forThreadKey: "/messages/t/12345",
                isAppActive: true,
                isWindowVisible: true,
                isWindowMiniaturized: false,
                currentURL: threadURL,
                showWhenActive: false
            ),
            [],
            "active current thread suppressed when showWhenActive is false"
        )
        expectEqual(
            ViewController.presentationOptions(
                forThreadKey: "/messages/t/12345",
                isAppActive: true,
                isWindowVisible: true,
                isWindowMiniaturized: false,
                currentURL: threadURL,
                showWhenActive: true
            ),
            [],
            "active current thread suppressed even when showWhenActive is true"
        )
        expectEqual(
            ViewController.presentationOptions(
                forThreadKey: "/messages/t/99999",
                isAppActive: true,
                isWindowVisible: true,
                isWindowMiniaturized: false,
                currentURL: threadURL,
                showWhenActive: false
            ),
            [],
            "active other thread suppressed when showWhenActive is false"
        )
        expectEqual(
            ViewController.presentationOptions(
                forThreadKey: "/messages/t/99999",
                isAppActive: true,
                isWindowVisible: true,
                isWindowMiniaturized: false,
                currentURL: threadURL,
                showWhenActive: true
            ),
            [.banner, .sound],
            "active other thread presents banner and sound when showWhenActive is true"
        )
        expectEqual(
            ViewController.presentationOptions(
                forThreadKey: "/messages/e2ee/t/67890/",
                isAppActive: true,
                isWindowVisible: true,
                isWindowMiniaturized: false,
                currentURL: e2eeURL,
                showWhenActive: true
            ),
            [],
            "active e2ee thread suppressed across trailing slash and query params"
        )
        expectEqual(
            ViewController.presentationOptions(
                forThreadKey: "/messages/t/12345",
                isAppActive: true,
                isWindowVisible: true,
                isWindowMiniaturized: false,
                currentURL: nil,
                showWhenActive: true
            ),
            [.banner, .sound],
            "nil currentURL with showWhenActive true presents banner and sound"
        )
        expectEqual(
            ViewController.presentationOptions(
                forThreadKey: "/messages/t/12345",
                isAppActive: true,
                isWindowVisible: true,
                isWindowMiniaturized: false,
                currentURL: nil,
                showWhenActive: false
            ),
            [],
            "nil currentURL with showWhenActive false suppresses notification"
        )
    }

    static func testPushStateUpdatesActiveThreadDetection() {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 400, height: 300), configuration: config)
        let navWaiter = NavWaiter()
        webView.navigationDelegate = navWaiter
        webView.loadHTMLString(
            "<!doctype html><html><body></body></html>",
            baseURL: URL(string: "https://www.facebook.com/messages/")!
        )
        expectTrue(pumpUntil(timeout: 10.0) { navWaiter.finished }, "pushState page loaded")

        expectEqual(
            ViewController.presentationOptions(
                forThreadKey: "/messages/t/12345",
                isAppActive: true,
                isWindowVisible: true,
                isWindowMiniaturized: false,
                currentURL: webView.url,
                showWhenActive: true
            ),
            [.banner, .sound],
            "inbox root does not suppress thread notification when showWhenActive is true"
        )

        let (_, pushErr1) = evalJS(
            webView,
            "(() => { history.pushState({}, '', '/messages/t/12345/'); return window.location.href; })()"
        )
        expectTrue(pushErr1 == nil, "first history.pushState succeeded")
        expectTrue(
            pumpUntil(timeout: 3.0) {
                GoofyPolicy.isSameMessageThread(currentURL: webView.url, threadKey: "/messages/t/12345")
            },
            "webView.url updated after pushState to /messages/t/12345/"
        )
        expectEqual(
            ViewController.presentationOptions(
                forThreadKey: "/messages/t/12345",
                isAppActive: true,
                isWindowVisible: true,
                isWindowMiniaturized: false,
                currentURL: webView.url,
                showWhenActive: true
            ),
            [],
            "pushed current thread suppresses notification even when showWhenActive is true"
        )
        expectEqual(
            ViewController.presentationOptions(
                forThreadKey: "/messages/t/12345/?ref=notif",
                isAppActive: true,
                isWindowVisible: true,
                isWindowMiniaturized: false,
                currentURL: webView.url,
                showWhenActive: true
            ),
            [],
            "pushed current thread matches threadKey with query params"
        )
        expectEqual(
            ViewController.presentationOptions(
                forThreadKey: "/messages/t/99999",
                isAppActive: true,
                isWindowVisible: true,
                isWindowMiniaturized: false,
                currentURL: webView.url,
                showWhenActive: true
            ),
            [.banner, .sound],
            "other thread still presents when showWhenActive is true"
        )

        let (_, pushErr2) = evalJS(
            webView,
            "(() => { history.pushState({}, '', '/messages/e2ee/t/67890/?foo=bar#baz'); return window.location.href; })()"
        )
        expectTrue(pushErr2 == nil, "second history.pushState succeeded")
        expectTrue(
            pumpUntil(timeout: 3.0) {
                GoofyPolicy.isSameMessageThread(currentURL: webView.url, threadKey: "/messages/e2ee/t/67890")
            },
            "webView.url updated after pushState to e2ee thread"
        )
        expectEqual(
            ViewController.presentationOptions(
                forThreadKey: "/messages/e2ee/t/67890/",
                isAppActive: true,
                isWindowVisible: true,
                isWindowMiniaturized: false,
                currentURL: webView.url,
                showWhenActive: true
            ),
            [],
            "pushed e2ee current thread suppresses notification"
        )
        expectEqual(
            ViewController.presentationOptions(
                forThreadKey: "/messages/t/12345",
                isAppActive: true,
                isWindowVisible: true,
                isWindowMiniaturized: false,
                currentURL: webView.url,
                showWhenActive: true
            ),
            [.banner, .sound],
            "previous thread presents again after navigating to e2ee thread"
        )
    }

    static func testNotificationsWhenActiveMenuValidation() {
        let defaults = UserDefaults.standard
        let key = ViewController.showNotificationsWhenActiveKey
        let previousValue = defaults.object(forKey: key)
        defer {
            if let previousValue {
                defaults.set(previousValue, forKey: key)
            } else {
                defaults.removeObject(forKey: key)
            }
        }

        defaults.removeObject(forKey: key)

        let vc = ViewController(nibName: nil, bundle: nil)
        let toggleItem = NSMenuItem(
            title: "Notifications When Active",
            action: #selector(ViewController.toggleNotificationsWhenActive(_:)),
            keyEquivalent: ""
        )

        expectTrue(vc.validateMenuItem(toggleItem), "validateMenuItem returns true for toggle item (default)")
        expectEqual(toggleItem.state, .off, "default menu item state is off")
        expectEqual(defaults.bool(forKey: key), false, "default preference value is false")

        vc.toggleNotificationsWhenActive(toggleItem)
        expectEqual(defaults.bool(forKey: key), true, "toggle sets preference to true")
        expectTrue(vc.validateMenuItem(toggleItem), "validateMenuItem returns true when enabled")
        expectEqual(toggleItem.state, .on, "menu item state is on after first toggle")

        vc.toggleNotificationsWhenActive(toggleItem)
        expectEqual(defaults.bool(forKey: key), false, "second toggle sets preference to false")
        expectTrue(vc.validateMenuItem(toggleItem), "validateMenuItem returns true when disabled")
        expectEqual(toggleItem.state, .off, "menu item state is off after second toggle")

        let otherItem = NSMenuItem(
            title: "Reload Page",
            action: #selector(ViewController.reloadPage(_:)),
            keyEquivalent: "r"
        )
        otherItem.state = .mixed
        expectTrue(vc.validateMenuItem(otherItem), "validateMenuItem returns true for unrelated selector")
        expectEqual(otherItem.state, .mixed, "validateMenuItem leaves unrelated item state unchanged")
    }

    static func testPrepareDownloadDestination(repoDir: URL) {
        let fm = FileManager.default
        let missingURL = repoDir.appendingPathComponent(".goofy-missing-\(UUID().uuidString).txt")
        do {
            let result = try ViewController.prepareDownloadDestination(at: missingURL)
            expectTrue(result == nil, "non-existent download destination returns nil")
        } catch {
            failed += 1
            print("FAIL non-existent download destination threw: \(error)")
        }

        let existingURL = repoDir.appendingPathComponent(".goofy-trash-test-\(UUID().uuidString).txt")
        let payload = Data("original-file-bytes".utf8)
        do {
            try payload.write(to: existingURL)
            let trashedURL = try ViewController.prepareDownloadDestination(at: existingURL)
            expectTrue(!fm.fileExists(atPath: existingURL.path), "original path cleared for WKDownload")
            if let trashedURL {
                expectTrue(fm.fileExists(atPath: trashedURL.path), "existing file moved to Trash")
                let trashedData = try? Data(contentsOf: trashedURL)
                expectEqual(trashedData, payload, "trashed file kept original bytes")
                try? fm.removeItem(at: trashedURL)
            } else {
                failed += 1
                print("FAIL expected trashedURL to be non-nil on macOS")
            }
        } catch {
            try? fm.removeItem(at: existingURL)
            failed += 1
            print("FAIL prepareDownloadDestination threw: \(error)")
        }
    }

    static func testSafariLoginControllerCloseCleanup() {
        let controller = SafariLoginController()
        var completions: [Bool] = []
        controller.startLogin { loggedIn in
            completions.append(loggedIn)
        }

        let loginWindow = NSApplication.shared.windows.first { $0.title == "Login to Facebook" }
        expectTrue(loginWindow != nil, "SafariLoginController opens login window")
        guard let window = loginWindow else { return }

        window.close()
        _ = pumpUntil(timeout: 0.3) { !completions.isEmpty }
        expectEqual(completions, [false], "closing login window fires completion(false) once")
        expectTrue(window.delegate == nil, "window.delegate cleared after close")
        expectTrue(window.contentView == nil, "login window contentView cleared to release WebView")

        window.close()
        _ = pumpUntil(timeout: 0.2) { false }
        expectEqual(completions, [false], "second close does not double-fire completion")
    }

    static func testCallWindowControllerLifecycle() {
        var closedIDs1: [ObjectIdentifier] = []
        let config1 = WKWebViewConfiguration()
        config1.websiteDataStore = .nonPersistent()
        let controller1 = CallWindowController(configuration: config1) { closed in
            closedIDs1.append(ObjectIdentifier(closed))
        }

        expectTrue(controller1.isCallActive, "CallWindowController starts active")
        expectEqual(controller1.webView.customUserAgent, WebViewHelpers.safariUserAgent, "call webView uses safariUserAgent")
        expectTrue((controller1.webView.navigationDelegate as AnyObject?) === controller1, "call webView navigationDelegate set")
        expectTrue((controller1.webView.uiDelegate as AnyObject?) === controller1, "call webView uiDelegate set")

        let window1 = NSApplication.shared.windows.first { ($0.delegate as AnyObject?) === controller1 }
        expectTrue(window1 != nil, "CallWindowController opens window")
        guard let window1 else { return }
        expectEqual(window1.title, "Goofy Call", "call window title is Goofy Call")
        expectEqual(window1.minSize, NSSize(width: 480, height: 360), "call window minSize is 480x360")
        expectTrue(window1.contentView === controller1.webView, "call window hosts controller webView")

        controller1.webViewDidClose(controller1.webView)
        expectTrue(!controller1.isCallActive, "isCallActive is false after webViewDidClose")
        expectEqual(closedIDs1, [ObjectIdentifier(controller1)], "webViewDidClose fires onClose once with controller1")
        expectTrue(controller1.webView.navigationDelegate == nil, "navigationDelegate cleared after webViewDidClose")
        expectTrue(controller1.webView.uiDelegate == nil, "uiDelegate cleared after webViewDidClose")
        expectTrue(window1.delegate == nil, "window.delegate cleared after webViewDidClose")
        expectTrue(window1.contentView == nil, "call window1 contentView cleared after webViewDidClose")

        controller1.webViewDidClose(controller1.webView)
        controller1.closeCall()
        controller1.windowWillClose(Notification(name: NSWindow.willCloseNotification, object: window1))
        expectEqual(closedIDs1.count, 1, "repeated close calls do not double-fire onClose")

        var closedIDs2: [ObjectIdentifier] = []
        let config2 = WKWebViewConfiguration()
        config2.websiteDataStore = .nonPersistent()
        let controller2 = CallWindowController(configuration: config2) { closed in
            closedIDs2.append(ObjectIdentifier(closed))
        }

        let window2 = NSApplication.shared.windows.first { ($0.delegate as AnyObject?) === controller2 }
        expectTrue(window2 != nil, "second CallWindowController opens window")
        guard let window2 else { return }

        window2.close()
        _ = pumpUntil(timeout: 0.3) { !closedIDs2.isEmpty }
        expectTrue(!controller2.isCallActive, "isCallActive is false after windowWillClose")
        expectEqual(closedIDs2, [ObjectIdentifier(controller2)], "window close fires onClose once with controller2")
        expectTrue(controller2.webView.navigationDelegate == nil, "navigationDelegate cleared after window close")
        expectTrue(controller2.webView.uiDelegate == nil, "uiDelegate cleared after window close")
        expectTrue(window2.delegate == nil, "window.delegate cleared after window close")
        expectTrue(window2.contentView == nil, "call window2 contentView cleared after window close")

        window2.close()
        controller2.closeCall()
        _ = pumpUntil(timeout: 0.2) { false }
        expectEqual(closedIDs2.count, 1, "second window close does not double-fire onClose")
    }

    static func testCallWindowControllerDefersReload() {
        var callControllers: [CallWindowController] = []
        var reloadedReasons: [String] = []
        var scheduled: [(delay: TimeInterval, item: DispatchWorkItem)] = []

        let reloadController = ReloadController(
            isLoginActive: { false },
            isAppActive: { false },
            isInActiveCall: { callControllers.contains(where: { $0.isCallActive }) },
            hasLoadedURL: { true },
            onReload: { reason in reloadedReasons.append(reason) },
            scheduleAfter: { delay, work in
                let item = DispatchWorkItem(block: work)
                scheduled.append((delay, item))
                return item
            }
        )

        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        let callController = CallWindowController(configuration: config) { closed in
            callControllers.removeAll { $0 === closed }
        }
        callControllers.append(callController)

        reloadController.handleTimerFired()
        expectTrue(reloadController.reloadPending, "active call window defers timer reload")
        expectEqual(reloadedReasons.count, 0, "timer reload does not fire while call window is active")

        reloadController.handleSystemDidWake()
        expectEqual(scheduled.count, 1, "wake schedules a reload work item")
        scheduled.last?.item.perform()
        expectEqual(reloadedReasons.count, 0, "wake reload is deferred while call window is active")
        expectTrue(reloadController.reloadPending, "deferred wake reload sets reloadPending")

        reloadController.handleApplicationDidResignActive()
        expectEqual(reloadedReasons.count, 0, "resignActive does not reload while call window is active")

        callController.closeCall()
        expectTrue(!callController.isCallActive, "call window is inactive after closeCall")
        expectEqual(callControllers.count, 0, "onClose removes closed call window from tracking array")

        reloadController.handleApplicationDidResignActive()
        scheduled.last?.item.perform()
        expectEqual(reloadedReasons, ["deferred-background"], "resignActive flushes deferred reload after call closes")
        expectTrue(!reloadController.reloadPending, "reloadPending cleared after deferred reload flushes")

        reloadController.stop()
    }

    static func testWebViewEndToEnd(repoDir: URL) {
        let cssURL = repoDir.appendingPathComponent("goofy/style.css")
        let jsURL = repoDir.appendingPathComponent("goofy/content.js")

        guard let cssContent = try? String(contentsOf: cssURL, encoding: .utf8),
            let jsContent = try? String(contentsOf: jsURL, encoding: .utf8)
        else {
            failed += 1
            print("FAIL could not read style.css or content.js from \(repoDir.path)")
            return
        }

        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()

        let capture = CaptureHandler()
        let ucc = WKUserContentController()
        ucc.add(WeakScriptMessageHandler(capture), contentWorld: .defaultClient, name: "goofy")

        let escapedCSS = cssContent
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "`", with: "\\`")
            .replacingOccurrences(of: "$", with: "\\$")
        let cssScript = WKUserScript(
            source: """
                (function() {
                    const style = document.createElement('style');
                    style.textContent = `\(escapedCSS)`;
                    (document.head || document.documentElement).appendChild(style);
                })();
                """,
            injectionTime: .atDocumentStart,
            forMainFrameOnly: true,
            in: .page
        )
        ucc.addUserScript(cssScript)

        let jsScript = WKUserScript(
            source: jsContent,
            injectionTime: .atDocumentStart,
            forMainFrameOnly: true,
            in: .defaultClient
        )
        ucc.addUserScript(jsScript)
        configuration.userContentController = ucc

        let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 800, height: 600), configuration: configuration)
        let navWaiter = NavWaiter()
        webView.navigationDelegate = navWaiter

        let html = """
            <!doctype html>
            <html>
            <body style="background-color: rgb(28, 28, 29)">
              <div role="banner">Facebook Header<div role="navigation" id="banner-nav"></div></div>
              <div role="tablist">
                <button role="tab" id="tab-inbox" aria-selected="true">Inbox</button>
                <button role="tab" id="tab-other" aria-selected="false">Other</button>
              </div>
              <div role="navigation">
                <header style="display: flex; justify-content: flex-start;">
                  <button type="button">Back</button>
                  <h1 class="html-h1">Marketplace</h1>
                </header>
                <div role="grid" id="chat-grid">
                  <div role="row">
                    <a href="/messages/t/old1">
                      <span class="xlyipyv">Alice</span>
                      <div class="xi81zsa"><span>Existing unread</span></div>
                      <div role="button"><span class="x1spa7qu"></span></div>
                    </a>
                  </div>
                  <div role="row">
                    <a href="/messages/t/chat2">
                      <span class="xlyipyv">Bob</span>
                      <div class="xi81zsa"><span>Already read</span></div>
                    </a>
                  </div>
                </div>
              </div>
              <script>
                document.addEventListener('click', (e) => {
                  const a = e.target.closest('a[href]');
                  if (a) {
                    e.preventDefault();
                    window.__clickedHref = a.getAttribute('href');
                  }
                });
              </script>
            </body>
            </html>
            """

        webView.loadHTMLString(html, baseURL: URL(string: "https://www.facebook.com/messages/")!)
        expectTrue(pumpUntil(timeout: 10.0) { navWaiter.finished }, "synthetic page finished loading")
        expectTrue(navWaiter.failedError == nil, "synthetic page loaded without error")

        // (a) style.css hides [role="banner"] while preserving h1.html-h1 and header alignment
        let (bannerDisplay, bannerErr) = evalJS(
            webView,
            "getComputedStyle(document.querySelector('[role=\"banner\"]')).display"
        )
        let (h1Display, h1Err) = evalJS(
            webView,
            "getComputedStyle(document.querySelector('h1.html-h1')).display"
        )
        let (headerJustify, headerErr) = evalJS(
            webView,
            "getComputedStyle(document.querySelector('[role=\"navigation\"] header')).justifyContent"
        )
        expectTrue(bannerErr == nil && h1Err == nil && headerErr == nil, "computed style check succeeded")
        expectEqual(bannerDisplay as? String, "none", "style.css hides banner")
        expectTrue((h1Display as? String) != "none", "style.css does not hide h1.html-h1")
        expectTrue((headerJustify as? String) != "flex-end", "style.css does not force header flex-end")

        // Header receives 38px left padding, respects --goofy-traffic-lights-inset, and clears in fullscreen
        let (defaultPadL, defaultPadErr) = evalJS(
            webView,
            "getComputedStyle(document.querySelector('[role=\"navigation\"] header')).paddingLeft"
        )
        expectTrue(defaultPadErr == nil, "default header paddingLeft check succeeded")
        expectEqual(defaultPadL as? String, "38px", "style.css shifts sidebar header right by 38px")

        let (zoomedPadL, zoomedPadErr) = evalJS(
            webView,
            """
            (() => {
              document.documentElement.style.setProperty('--goofy-traffic-lights-inset', '76px');
              return getComputedStyle(document.querySelector('[role="navigation"] header')).paddingLeft;
            })();
            """
        )
        expectTrue(zoomedPadErr == nil, "zoomed header paddingLeft check succeeded")
        expectEqual(zoomedPadL as? String, "76px", "header padding tracks --goofy-traffic-lights-inset")

        let (fsPadL, fsPadErr) = evalJS(
            webView,
            """
            (() => {
              document.documentElement.classList.add('goofy-fullscreen');
              const pad = getComputedStyle(document.querySelector('[role="navigation"] header')).paddingLeft;
              document.documentElement.classList.remove('goofy-fullscreen');
              document.documentElement.style.removeProperty('--goofy-traffic-lights-inset');
              return pad;
            })();
            """
        )
        expectTrue(fsPadErr == nil, "fullscreen header paddingLeft check succeeded")
        expectEqual(fsPadL as? String, "0px", "goofy-fullscreen restores header paddingLeft")

        // Comet hidden-subtree Marketplace -> Back reproduction (hidden cached <header> & unread dots ignored)
        let (cometResult, cometErr) = evalJS(
            webView,
            """
            return (() => {
              const origNav = Array.from(document.querySelectorAll('[role="navigation"]')).find(
                (el) => !el.closest('[role="banner"]')
              );
              const origTablist = document.querySelector('[role="tablist"]');
              origNav.style.display = 'none';
              origTablist.style.display = 'none';

              const routeMp = document.createElement('div');
              routeMp.id = 'route-marketplace';
              routeMp.style.cssText = 'position:fixed;top:0;left:0;width:360px;height:600px;display:none;';
              routeMp.innerHTML = `
                <div role="navigation" style="height:600px;">
                  <header id="mp-header" style="height:49px;"><button type="button">Back</button><h1 class="html-h1">Marketplace</h1></header>
                  <div role="grid" id="mp-grid">
                    <div role="row"><a href="/messages/t/mp1"><div role="button"><span class="x1spa7qu"></span></div></a></div>
                    <div role="row"><a href="/messages/t/mp2"><div role="button"><span class="x1spa7qu"></span></div></a></div>
                    <div role="row"><a href="/messages/t/mp3"><div role="button"><span class="x1spa7qu"></span></div></a></div>
                  </div>
                </div>
              `;

              const routeInbox = document.createElement('div');
              routeInbox.id = 'route-inbox';
              routeInbox.style.cssText = 'position:fixed;top:0;left:0;width:360px;height:600px;display:block;';
              routeInbox.innerHTML = `
                <div role="tablist"><button role="tab" aria-selected="true">Inbox</button></div>
                <div role="navigation" style="height:600px;">
                  <div id="chats-header" style="height:49px;"><h1 class="html-h1">Chats</h1></div>
                  <div role="grid" id="inbox-grid">
                    <div role="row"><a href="/messages/t/in1"><div role="button"><span class="x1spa7qu"></span></div></a></div>
                  </div>
                </div>
              `;

              document.body.prepend(routeMp, routeInbox);

              // Phase 1: Inbox visible, Marketplace cached hidden earlier in DOM
              window.__GOOFY.markSidebarHeader();
              const p1ChatsMarked = document.getElementById('chats-header').getAttribute('data-goofy-header');
              const p1ChatsPad = getComputedStyle(document.getElementById('chats-header')).paddingLeft;
              const p1MpMarked = document.getElementById('mp-header').getAttribute('data-goofy-header');
              const savedSnapshots = window.__GOOFY.threadSnapshots;
              window.__GOOFY.threadSnapshots = null;
              const p1Unread = window.__GOOFY.checkForNewMessages(document.getElementById('inbox-grid'));
              window.__GOOFY.threadSnapshots = savedSnapshots;

              // Phase 2: Switch to Marketplace (Inbox hidden)
              routeInbox.style.display = 'none';
              routeMp.style.display = 'block';
              window.__GOOFY.markSidebarHeader();
              const p2MpMarked = document.getElementById('mp-header').getAttribute('data-goofy-header');
              const p2MpPad = getComputedStyle(document.getElementById('mp-header')).paddingLeft;
              const p2ChatsMarked = document.getElementById('chats-header').getAttribute('data-goofy-header');

              // Phase 3: Back to Inbox (Marketplace stays hidden cached in DOM)
              routeMp.style.display = 'none';
              routeInbox.style.display = 'block';
              window.__GOOFY.markSidebarHeader();
              const p3ChatsMarked = document.getElementById('chats-header').getAttribute('data-goofy-header');
              const p3ChatsPad = getComputedStyle(document.getElementById('chats-header')).paddingLeft;
              const p3MpMarked = document.getElementById('mp-header').getAttribute('data-goofy-header');

              routeMp.remove();
              routeInbox.remove();
              origNav.style.display = '';
              origTablist.style.display = '';
              window.__GOOFY.markSidebarHeader();

              return { p1ChatsMarked, p1ChatsPad, p1MpMarked, p1Unread, p2MpMarked, p2MpPad, p2ChatsMarked, p3ChatsMarked, p3ChatsPad, p3MpMarked };
            })();
            """,
            in: .defaultClient
        )
        expectTrue(cometErr == nil, "Comet Marketplace->Back check succeeded")
        let cometDict = cometResult as? [String: Any]
        expectEqual(cometDict?["p1ChatsMarked"] as? String, "true", "phase 1 marks visible Chats header")
        expectEqual(cometDict?["p1ChatsPad"] as? String, "38px", "phase 1 pads Chats header 38px")
        expectTrue(cometDict?["p1MpMarked"] == nil || cometDict?["p1MpMarked"] is NSNull, "phase 1 skips hidden Marketplace header")
        expectEqual(cometDict?["p1Unread"] as? Int, 1, "phase 1 counts only visible Inbox unread dot (1, not 3 hidden)")
        expectEqual(cometDict?["p2MpMarked"] as? String, "true", "phase 2 marks visible Marketplace header")
        expectEqual(cometDict?["p2MpPad"] as? String, "38px", "phase 2 pads Marketplace header 38px")
        expectTrue(cometDict?["p2ChatsMarked"] == nil || cometDict?["p2ChatsMarked"] is NSNull, "phase 2 unmarks hidden Chats header")
        expectEqual(cometDict?["p3ChatsMarked"] as? String, "true", "phase 3 restores Chats header after Back")
        expectEqual(cometDict?["p3ChatsPad"] as? String, "38px", "phase 3 restores 38px pad on Chats header after Back")
        expectTrue(cometDict?["p3MpMarked"] == nil || cometDict?["p3MpMarked"] is NSNull, "phase 3 unmarks cached hidden Marketplace header")

        // Real WebKit dead-space dragging & header double-click zoom
        let dragCount: () -> Int = {
            capture.messages.filter { $0["type"] as? String == "startWindowDrag" }.count
        }
        let zoomCount: () -> Int = {
            capture.messages.filter { $0["type"] as? String == "toggleWindowZoom" }.count
        }
        let (_, dragSetupErr) = evalJS(
            webView,
            """
            (() => {
              const headerDead = document.createElement('div');
              headerDead.id = 'drag-header-dead';
              headerDead.style.cssText = 'position:fixed;top:0;left:200px;width:100px;height:40px;';
              const chatDead = document.createElement('div');
              chatDead.id = 'drag-chat-dead';
              chatDead.style.cssText = 'position:fixed;top:200px;left:400px;width:100px;height:100px;';
              const btn = document.createElement('button');
              btn.id = 'drag-btn';
              btn.textContent = 'Click';
              const link = document.createElement('a');
              link.id = 'drag-link';
              link.href = 'https://example.com';
              link.textContent = 'Link';
              const input = document.createElement('input');
              input.id = 'drag-input';
              const span = document.createElement('span');
              span.id = 'drag-text';
              span.textContent = 'Selectable message text';
              const multiLine = document.createElement('div');
              multiLine.setAttribute('dir', 'auto');
              multiLine.innerHTML = '<span>Line 1</span><br><span>Line 2</span>';
              const svg = document.createElementNS('http://www.w3.org/2000/svg', 'svg');
              const focusable = document.createElement('div');
              focusable.setAttribute('tabindex', '0');
              document.body.append(headerDead, chatDead, btn, link, input, span, multiLine, svg, focusable);

              const fireDrag = (el, x, y) => {
                el.dispatchEvent(new MouseEvent('mousedown', { bubbles: true, cancelable: true, button: 0, buttons: 1, clientX: x, clientY: y }));
                el.dispatchEvent(new MouseEvent('mousemove', { bubbles: true, cancelable: true, button: 0, buttons: 1, clientX: x + 10, clientY: y }));
                el.dispatchEvent(new MouseEvent('mouseup', { bubbles: true, cancelable: true, button: 0, buttons: 0, clientX: x + 10, clientY: y }));
              };
              fireDrag(headerDead, 220, 20);
              fireDrag(chatDead, 420, 220);
              fireDrag(btn, 10, 10);
              fireDrag(link, 10, 10);
              fireDrag(input, 10, 10);
              fireDrag(span, 10, 10);
              fireDrag(multiLine, 10, 10);
              fireDrag(svg, 10, 10);
              fireDrag(focusable, 10, 10);
              headerDead.dispatchEvent(new MouseEvent('dblclick', { bubbles: true, cancelable: true, button: 0, clientX: 220, clientY: 24 }));
              headerDead.remove();
              chatDead.remove();
              btn.remove();
              link.remove();
              input.remove();
              span.remove();
              multiLine.remove();
              svg.remove();
              focusable.remove();
            })();
            """
        )
        expectTrue(dragSetupErr == nil, "dead-space drag dispatch succeeded")
        expectTrue(pumpUntil(timeout: 3.0) { dragCount() == 2 }, "only header & chat dead-space drags post startWindowDrag (got \(dragCount()))")
        expectTrue(pumpUntil(timeout: 3.0) { zoomCount() == 1 }, "header dead-space dblclick posts toggleWindowZoom (got \(zoomCount()))")

        // markSidebarHeader fallback marks non-<header> sub-page bar and shifts it right by 38px
        let (fallbackResult, fallbackErr) = evalJS(
            webView,
            """
            return (() => {
              const nav = Array.from(document.querySelectorAll('[role="navigation"]')).find(
                (el) => !el.closest('[role="banner"]')
              );
              const oldHeader = nav.querySelector('header');
              const wrapper = document.createElement('div');
              wrapper.id = 'subpage-header';
              wrapper.innerHTML = '<button type="button">Back</button><h1 class="html-h1">Marketplace</h1>';
              oldHeader.replaceWith(wrapper);
              window.__GOOFY.markSidebarHeader();
              const marked = wrapper.getAttribute('data-goofy-header');
              const pad = getComputedStyle(wrapper).paddingLeft;
              wrapper.replaceWith(oldHeader);
              window.__GOOFY.markSidebarHeader();
              return { marked, pad };
            })();
            """,
            in: .defaultClient
        )
        expectTrue(fallbackErr == nil, "fallback sub-page header check succeeded")
        let fallbackDict = fallbackResult as? [String: Any]
        expectEqual(fallbackDict?["marked"] as? String, "true", "fallback sub-page bar marked with data-goofy-header")
        expectEqual(fallbackDict?["pad"] as? String, "38px", "fallback sub-page bar receives 38px paddingLeft")

        let themeMessages: () -> [String] = {
            capture.messages.compactMap { $0["type"] as? String == "theme" ? $0["backgroundColor"] as? String : nil }
        }
        expectTrue(
            pumpUntil(timeout: 3.0) { themeMessages() == ["rgb(28, 28, 29)"] },
            "content.js posts initial dark theme color"
        )

        // (b) onSetup emits badge count 1, 0 notifications, and privacy-safe Health(setup) log
        expectTrue(pumpUntil(timeout: 3.0) { capture.badgeCounts == [1] }, "onSetup emits initial badge count 1")
        expectEqual(capture.notifications.count, 0, "onSetup silences pre-existing unread thread")
        let logMessages = capture.messages.compactMap { $0["type"] as? String == "log" ? $0["message"] as? String : nil }
        let healthSetupLog = logMessages.first { $0.contains("Health(setup):") }
        expectTrue(healthSetupLog != nil, "Health(setup) log delivered through WeakScriptMessageHandler")
        if let healthSetupLog {
            expectTrue(healthSetupLog.contains("bannerHidden=true"), "health log confirms bannerHidden=true")
            expectTrue(healthSetupLog.contains("tablist=true"), "health log confirms tablist=true")
            expectTrue(healthSetupLog.contains("inboxActive=true"), "health log confirms inboxActive=true")
            expectTrue(healthSetupLog.contains("rows=2"), "health log confirms rows=2")
            expectTrue(healthSetupLog.contains("titles=2"), "health log confirms titles=2")
            expectTrue(healthSetupLog.contains("snippets=2"), "health log confirms snippets=2")
            expectTrue(healthSetupLog.contains("unread=1"), "health log confirms unread=1")
            expectTrue(healthSetupLog.contains("theme=rgb(28, 28, 29)"), "health log includes theme color")
            expectTrue(!healthSetupLog.contains("Alice") && !healthSetupLog.contains("Existing unread"), "health log omits private text")
        }

        // Switching body background color emits updated light theme message
        let (_, lightErr) = evalJS(
            webView,
            "document.body.style.backgroundColor = 'rgb(255, 255, 255)';"
        )
        expectTrue(lightErr == nil, "switched body background to light mode")
        expectTrue(
            pumpUntil(timeout: 3.0) { themeMessages() == ["rgb(28, 28, 29)", "rgb(255, 255, 255)"] },
            "content.js posts updated light theme color"
        )

        // (c) Prepending a new unread row emits 1 notification after debounce and updates badge to 2
        let (_, prependErr) = evalJS(
            webView,
            """
            (() => {
              const grid = document.getElementById('chat-grid');
              const row = document.createElement('div');
              row.setAttribute('role', 'row');
              row.innerHTML = `
                <a href="/messages/t/new1">
                  <span class="xlyipyv">Carol</span>
                  <div class="xi81zsa"><span id="carol-snippet">Hey there</span></div>
                  <div role="button"><span class="x1spa7qu"></span></div>
                </a>
              `;
              grid.prepend(row);
            })();
            """
        )
        expectTrue(prependErr == nil, "prepended new unread row")
        expectTrue(pumpUntil(timeout: 3.0) { capture.notifications.count == 1 }, "new unread row notifies after debounce")
        expectEqual(capture.notifications.first?["title"] as? String, "Carol", "notification title is Carol")
        expectEqual(capture.notifications.first?["body"] as? String, "Hey there", "notification body matches")
        expectEqual(capture.notifications.first?["threadKey"] as? String, "/messages/t/new1", "notification threadKey matches")
        expectEqual(capture.badgeCounts, [1, 2], "badge updates from 1 to 2")

        // (d) Pure characterData mutation on Carol's snippet emits 2nd notification and 0 redundant badge IPC
        let (_, charErr) = evalJS(
            webView,
            "document.getElementById('carol-snippet').firstChild.nodeValue = 'Second text-only message';"
        )
        expectTrue(charErr == nil, "mutated textNode.nodeValue")
        expectTrue(pumpUntil(timeout: 3.0) { capture.notifications.count == 2 }, "characterData mutation notifies")
        expectEqual(capture.notifications.last?["body"] as? String, "Second text-only message", "follow-up notification body matches")
        expectEqual(capture.badgeCounts, [1, 2], "no redundant badge IPC on same unread count")

        // (e) Switching away from Inbox tab suppresses new notifications and badge updates
        let (_, tabErr) = evalJS(
            webView,
            """
            (() => {
              document.getElementById('tab-inbox').setAttribute('aria-selected', 'false');
              document.getElementById('tab-other').setAttribute('aria-selected', 'true');
              const grid = document.getElementById('chat-grid');
              const row = document.createElement('div');
              row.setAttribute('role', 'row');
              row.innerHTML = `
                <a href="/messages/t/archived">
                  <span class="xlyipyv">Archived</span>
                  <div class="xi81zsa"><span>Old archived</span></div>
                  <div role="button"><span class="x1spa7qu"></span></div>
                </a>
              `;
              grid.prepend(row);
            })();
            """
        )
        expectTrue(tabErr == nil, "switched tab and prepended archived row")
        _ = pumpUntil(timeout: 0.5) { false }
        expectEqual(capture.notifications.count, 2, "non-Inbox tab emits 0 new notifications")
        expectEqual(capture.badgeCounts, [1, 2], "non-Inbox tab emits 0 new badge messages")

        // (f) callAsyncJavaScript navigateToThread handles quotes/backslashes safely and blocks javascript:
        let specialKey = "/messages/t/special\"\\test"
        let (_, addSpecialErr) = evalJS(
            webView,
            """
            (() => {
              const grid = document.getElementById('chat-grid');
              const row = document.createElement('div');
              row.setAttribute('role', 'row');
              const a = document.createElement('a');
              a.setAttribute('href', '/messages/t/special"\\\\test');
              a.textContent = 'Special';
              row.appendChild(a);
              grid.appendChild(row);
            })();
            """
        )
        expectTrue(addSpecialErr == nil, "added special-character link")

        var navDone = false
        var navError: Error?
        webView.callAsyncJavaScript(
            "window.__GOOFY.navigateToThread(threadKey);",
            arguments: ["threadKey": specialKey],
            in: nil,
            in: .defaultClient
        ) { result in
            if case .failure(let e) = result {
                navError = e
            }
            navDone = true
        }
        expectTrue(pumpUntil(timeout: 5.0) { navDone }, "callAsyncJavaScript completed for specialKey")
        expectTrue(navError == nil, "callAsyncJavaScript had no error for specialKey")

        let (clickedHref, clickedErr) = evalJS(webView, "window.__clickedHref")
        expectTrue(clickedErr == nil, "read window.__clickedHref")
        expectEqual(clickedHref as? String, specialKey, "exact specialKey link clicked")

        var xssDone = false
        var xssError: Error?
        webView.callAsyncJavaScript(
            "window.__GOOFY.navigateToThread(threadKey);",
            arguments: ["threadKey": "javascript:window.__xss=1"],
            in: nil,
            in: .defaultClient
        ) { result in
            if case .failure(let e) = result {
                xssError = e
            }
            xssDone = true
        }
        expectTrue(pumpUntil(timeout: 5.0) { xssDone }, "callAsyncJavaScript completed for javascript: payload")
        expectTrue(xssError == nil, "callAsyncJavaScript had no error for javascript: payload")

        let (xssValue, xssReadErr) = evalJS(webView, "typeof window.__xss")
        expectTrue(xssReadErr == nil, "read typeof window.__xss")
        expectEqual(xssValue as? String, "undefined", "javascript: payload did not execute")

        // (g) Muted thread, self-sent You: behind screen-reader span, and emoji img alt conversion
        let (_, restoreTabErr) = evalJS(
            webView,
            """
            (() => {
              document.getElementById('tab-inbox').setAttribute('aria-selected', 'true');
              document.getElementById('tab-other').setAttribute('aria-selected', 'false');
              const arch = document.querySelector('a[href="/messages/t/archived"]');
              if (arch) arch.closest('[role="row"]').remove();
            })();
            """
        )
        expectTrue(restoreTabErr == nil, "restored inbox tab for suppression/emoji checks")
        let notifCountBefore = capture.notifications.count

        let (_, mutedErr) = evalJS(
            webView,
            """
            (() => {
              const grid = document.getElementById('chat-grid');
              const row = document.createElement('div');
              row.setAttribute('role', 'row');
              row.innerHTML = `
                <a href="/messages/t/muted1">
                  <span class="xlyipyv">Muted Group</span>
                  <div class="xi81zsa"><span>Muted noise</span></div>
                  <svg class="x14rh7hd"></svg>
                  <div role="button"><span class="x1spa7qu"></span></div>
                </a>
              `;
              grid.prepend(row);
            })();
            """
        )
        expectTrue(mutedErr == nil, "prepended muted unread row")
        _ = pumpUntil(timeout: 0.5) { false }
        expectEqual(capture.notifications.count, notifCountBefore, "muted unread row emits 0 notifications")

        let (_, selfErr) = evalJS(
            webView,
            """
            (() => {
              const grid = document.getElementById('chat-grid');
              const row = document.createElement('div');
              row.setAttribute('role', 'row');
              row.innerHTML = `
                <a href="/messages/t/self1">
                  <span class="xlyipyv">Me</span>
                  <div class="xi81zsa"><span><span class="x1i1rx1s">Unread: </span>You: hi</span></div>
                  <div role="button"><span class="x1spa7qu"></span></div>
                </a>
              `;
              grid.prepend(row);
            })();
            """
        )
        expectTrue(selfErr == nil, "prepended self-sent unread row")
        _ = pumpUntil(timeout: 0.5) { false }
        expectEqual(capture.notifications.count, notifCountBefore, "self-sent You: row behind screen-reader span emits 0 notifications")

        let (_, emojiErr) = evalJS(
            webView,
            """
            (() => {
              const grid = document.getElementById('chat-grid');
              const row = document.createElement('div');
              row.setAttribute('role', 'row');
              row.innerHTML = `
                <a href="/messages/t/emoji1">
                  <span class="xlyipyv">Dana</span>
                  <div class="xi81zsa"><span><span class="x1i1rx1s">Unread: </span>Nice <img alt="(Y)"><img alt="❤"></span></div>
                  <div role="button"><span class="x1spa7qu"></span></div>
                </a>
              `;
              grid.prepend(row);
            })();
            """
        )
        expectTrue(emojiErr == nil, "prepended emoji unread row")
        expectTrue(pumpUntil(timeout: 3.0) { capture.notifications.count == notifCountBefore + 1 }, "emoji unread row notifies")
        expectEqual(capture.notifications.last?["title"] as? String, "Dana", "emoji notification title is Dana")
        expectEqual(capture.notifications.last?["body"] as? String, "Nice 👍❤️", "emoji img alts converted cleanly")
        expectEqual(capture.notifications.last?["threadKey"] as? String, "/messages/t/emoji1", "emoji notification threadKey matches")

        // (h) newMessage() and focusSearch() click and focus DOM controls in .defaultClient
        let (_, controlsErr) = evalJS(
            webView,
            """
            (() => {
              const nav = Array.from(document.querySelectorAll('[role="navigation"]')).find(
                (el) => !el.closest('[role="banner"]')
              );
              const newLink = document.createElement('a');
              newLink.setAttribute('href', '/messages/new/');
              newLink.textContent = 'New';
              newLink.addEventListener('click', (e) => {
                e.preventDefault();
                window.__newClicked = true;
              });
              nav.appendChild(newLink);

              const search = document.createElement('input');
              search.type = 'search';
              search.id = 'sidebar-search';
              search.addEventListener('click', () => { window.__searchClicked = true; });
              search.addEventListener('focus', () => { window.__searchFocused = true; });
              nav.appendChild(search);
            })();
            """
        )
        expectTrue(controlsErr == nil, "added newMessage link and search input")

        let (_, newMsgErr) = evalJS(webView, "window.__GOOFY.newMessage();", in: .defaultClient)
        let (_, focusErr) = evalJS(webView, "window.__GOOFY.focusSearch();", in: .defaultClient)
        expectTrue(newMsgErr == nil && focusErr == nil, "invoked newMessage and focusSearch")
        let (newClicked, _) = evalJS(webView, "window.__newClicked")
        let (searchClicked, _) = evalJS(webView, "window.__searchClicked")
        let (searchFocused, _) = evalJS(
            webView,
            "document.activeElement === document.getElementById('sidebar-search')"
        )
        expectEqual(newClicked as? Bool, true, "newMessage clicked /messages/new/ link")
        expectEqual(searchClicked as? Bool, true, "focusSearch clicked search input")
        expectEqual(searchFocused as? Bool, true, "focusSearch focused search input")

        // (i) Path traversal in navigateToThread does not navigate or click
        let (_, clearClickErr) = evalJS(webView, "window.__clickedHref = null;")
        expectTrue(clearClickErr == nil, "cleared window.__clickedHref")
        var travDone = false
        var travError: Error?
        webView.callAsyncJavaScript(
            "window.__GOOFY.navigateToThread(threadKey);",
            arguments: ["threadKey": "/messages/../settings"],
            in: nil,
            in: .defaultClient
        ) { result in
            if case .failure(let e) = result {
                travError = e
            }
            travDone = true
        }
        expectTrue(pumpUntil(timeout: 5.0) { travDone }, "callAsyncJavaScript completed for traversal payload")
        expectTrue(travError == nil, "callAsyncJavaScript had no error for traversal payload")
        let (afterTravClick, _) = evalJS(webView, "window.__clickedHref")
        let (afterTravHref, _) = evalJS(webView, "window.location.href")
        expectTrue(afterTravClick == nil || afterTravClick is NSNull, "traversal payload clicked no link")
        expectEqual(afterTravHref as? String, "https://www.facebook.com/messages/", "traversal payload did not navigate")

        // (j) Row without div.xi81zsa falls back to second span.xlyipyv for snippet
        let notifBeforeFallback = capture.notifications.count
        let (_, noXiErr) = evalJS(
            webView,
            """
            (() => {
              const grid = document.getElementById('chat-grid');
              const row = document.createElement('div');
              row.setAttribute('role', 'row');
              row.innerHTML = `
                <a href="/messages/t/noxi1">
                  <span><span class="xlyipyv">Eve</span></span>
                  <span><span class="xlyipyv">Fallback snippet</span></span>
                  <div role="button"><span class="x1spa7qu"></span></div>
                </a>
              `;
              grid.prepend(row);
            })();
            """
        )
        expectTrue(noXiErr == nil, "prepended fallback span.xlyipyv row")
        expectTrue(pumpUntil(timeout: 3.0) { capture.notifications.count == notifBeforeFallback + 1 }, "fallback span.xlyipyv row notifies")
        expectEqual(capture.notifications.last?["title"] as? String, "Eve", "fallback title is Eve")
        expectEqual(capture.notifications.last?["body"] as? String, "Fallback snippet", "fallback snippet extracted from span.xlyipyv[1]")
        expectEqual(capture.notifications.last?["threadKey"] as? String, "/messages/t/noxi1", "fallback threadKey matches")

        ucc.removeScriptMessageHandler(forName: "goofy", contentWorld: .defaultClient)
    }

    static func testLightboxAndNarrowLayoutGeometry(repoDir: URL) {
        let cssURL = repoDir.appendingPathComponent("goofy/style.css")
        let jsURL = repoDir.appendingPathComponent("goofy/content.js")

        guard let cssContent = try? String(contentsOf: cssURL, encoding: .utf8),
            let jsContent = try? String(contentsOf: jsURL, encoding: .utf8)
        else {
            failed += 1
            print("FAIL could not read style.css or content.js from \(repoDir.path)")
            return
        }

        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()

        let capture = CaptureHandler()
        let ucc = WKUserContentController()
        ucc.add(WeakScriptMessageHandler(capture), contentWorld: .defaultClient, name: "goofy")

        let escapedCSS = cssContent
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "`", with: "\\`")
            .replacingOccurrences(of: "$", with: "\\$")
        let cssScript = WKUserScript(
            source: """
                (function() {
                    const style = document.createElement('style');
                    style.textContent = `\(escapedCSS)`;
                    (document.head || document.documentElement).appendChild(style);
                })();
                """,
            injectionTime: .atDocumentStart,
            forMainFrameOnly: true,
            in: .page
        )
        ucc.addUserScript(cssScript)

        let jsScript = WKUserScript(
            source: jsContent,
            injectionTime: .atDocumentStart,
            forMainFrameOnly: true,
            in: .defaultClient
        )
        ucc.addUserScript(jsScript)
        configuration.userContentController = ucc

        let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 520, height: 600), configuration: configuration)
        let navWaiter = NavWaiter()
        webView.navigationDelegate = navWaiter

        let html = """
            <!doctype html>
            <html>
            <head>
              <style>
                body { margin: 0; padding: 0; }
                button { margin: 0; border: 0; padding: 0; -webkit-appearance: none; appearance: none; }
              </style>
            </head>
            <body>
              <div role="navigation" id="sidebar-nav" style="position: fixed; top: 0; left: 0; width: 320px; height: 600px;">
                <div id="subpage-common-row" style="display: flex; align-items: center; width: 320px; height: 48px;">
                  <div id="back-wrapper">
                    <button type="button" id="subpage-back-btn" style="width: 32px; height: 32px;">Back</button>
                  </div>
                  <header id="subpage-inner-header" style="display: flex; align-items: center; height: 48px;">
                    <h1 class="html-h1" style="margin: 0;">Requests</h1>
                  </header>
                </div>
              </div>
              <div role="main" id="main-pane" style="position: fixed; top: 0; left: 0; width: 520px; height: 600px; display: none;">
                <div id="main-topbar" style="display: flex; align-items: center; width: 520px; height: 48px;">
                  <button type="button" id="main-back-btn" style="width: 32px; height: 32px;">Back</button>
                </div>
              </div>
            </body>
            </html>
            """

        webView.loadHTMLString(html, baseURL: URL(string: "https://www.facebook.com/messages/")!)
        expectTrue(pumpUntil(timeout: 10.0) { navWaiter.finished }, "lightbox/narrow geometry page loaded")
        expectTrue(navWaiter.failedError == nil, "lightbox/narrow geometry page loaded without error")

        // 1. Sub-page Back button in sibling wrapper outside <header>
        let (subPageResult, subPageErr) = evalJS(
            webView,
            """
            return (() => {
              const row = document.getElementById('subpage-common-row');
              const inner = document.getElementById('subpage-inner-header');
              const btn = document.getElementById('subpage-back-btn');
              window.__GOOFY.markSidebarHeader();
              const run1Row = row.getAttribute('data-goofy-header');
              const run1Inner = inner.getAttribute('data-goofy-header');
              const run1Left = btn.getBoundingClientRect().left;
              window.__GOOFY.markSidebarHeader();
              const run2Row = row.getAttribute('data-goofy-header');
              const run2Left = btn.getBoundingClientRect().left;
              return { run1Row, run1Inner, run1Left, run2Row, run2Left };
            })();
            """,
            in: .defaultClient
        )
        expectTrue(subPageErr == nil, "sub-page sibling Back button geometry check succeeded")
        let subPageDict = subPageResult as? [String: Any]
        expectEqual(subPageDict?["run1Row"] as? String, "true", "sub-page common row marked on run 1")
        expectTrue(subPageDict?["run1Inner"] == nil || subPageDict?["run1Inner"] is NSNull, "sub-page inner <header> not double-marked")
        expectTrue(((subPageDict?["run1Left"] as? NSNumber)?.doubleValue ?? -1) >= 38.0, "sub-page Back button shifted >= 38px on run 1")
        expectEqual(subPageDict?["run2Row"] as? String, "true", "sub-page common row stays marked on run 2")
        expectTrue(((subPageDict?["run2Left"] as? NSNumber)?.doubleValue ?? -1) >= 38.0, "sub-page Back button stays shifted >= 38px on run 2")

        // 2. Standalone fixed lightbox close button in windowed vs fullscreen vs closed
        let (standaloneResult, standaloneErr) = evalJS(
            webView,
            """
            return (() => {
              const dialog = document.createElement('div');
              dialog.setAttribute('role', 'dialog');
              dialog.style.cssText = 'position: fixed; top: 0; left: 0; width: 520px; height: 600px;';
              const btn = document.createElement('button');
              btn.type = 'button';
              btn.id = 'lb-standalone-close';
              btn.style.cssText = 'position: fixed; top: 12px; left: 0px; width: 36px; height: 36px;';
              btn.textContent = 'Close';
              dialog.appendChild(btn);
              document.body.appendChild(dialog);

              window.__GOOFY.markSidebarHeader();
              const run1Attr = btn.getAttribute('data-goofy-lightbox-control');
              const run1Margin = getComputedStyle(btn).marginLeft;
              const run1Left = btn.getBoundingClientRect().left;

              window.__GOOFY.markSidebarHeader();
              const run2Attr = btn.getAttribute('data-goofy-lightbox-control');
              const run2Left = btn.getBoundingClientRect().left;

              document.documentElement.classList.add('goofy-fullscreen');
              const fsMargin = getComputedStyle(btn).marginLeft;
              const fsLeft = btn.getBoundingClientRect().left;

              document.documentElement.classList.remove('goofy-fullscreen');
              const restoredLeft = btn.getBoundingClientRect().left;

              dialog.remove();
              window.__GOOFY.markSidebarHeader();
              const afterCloseCount = document.querySelectorAll('[data-goofy-lightbox-control="true"]').length;
              return { run1Attr, run1Margin, run1Left, run2Attr, run2Left, fsMargin, fsLeft, restoredLeft, afterCloseCount };
            })();
            """,
            in: .defaultClient
        )
        expectTrue(standaloneErr == nil, "standalone lightbox geometry check succeeded")
        let standaloneDict = standaloneResult as? [String: Any]
        expectEqual(standaloneDict?["run1Attr"] as? String, "true", "standalone lightbox close button marked")
        expectEqual(standaloneDict?["run1Margin"] as? String, "38px", "standalone lightbox close button marginLeft is 38px")
        expectTrue(((standaloneDict?["run1Left"] as? NSNumber)?.doubleValue ?? -1) >= 38.0, "standalone lightbox close button shifted >= 38px on run 1")
        expectEqual(standaloneDict?["run2Attr"] as? String, "true", "standalone lightbox close button stays marked on run 2")
        expectTrue(((standaloneDict?["run2Left"] as? NSNumber)?.doubleValue ?? -1) >= 38.0, "standalone lightbox close button stays >= 38px on run 2")
        expectEqual(standaloneDict?["fsMargin"] as? String, "0px", "standalone lightbox marginLeft returns to 0px in fullscreen")
        expectEqual((standaloneDict?["fsLeft"] as? NSNumber)?.doubleValue, 0.0, "standalone lightbox left returns to 0px in fullscreen")
        expectTrue(((standaloneDict?["restoredLeft"] as? NSNumber)?.doubleValue ?? -1) >= 38.0, "standalone lightbox restores >= 38px after exiting fullscreen")
        expectEqual(standaloneDict?["afterCloseCount"] as? Int, 0, "stale data-goofy-lightbox-control cleared on dialog close")

        // 3. Top-bar lightbox dialog in windowed vs fullscreen vs closed
        let (topBarResult, topBarErr) = evalJS(
            webView,
            """
            return (() => {
              const dialog = document.createElement('div');
              dialog.setAttribute('role', 'dialog');
              dialog.style.cssText = 'position: fixed; top: 0; left: 0; width: 520px; height: 600px;';
              const bar = document.createElement('div');
              bar.id = 'lb-topbar';
              bar.style.cssText = 'width: 520px; height: 48px; display: flex; align-items: center;';
              const btn = document.createElement('button');
              btn.type = 'button';
              btn.style.cssText = 'width: 32px; height: 32px;';
              btn.textContent = 'Close';
              bar.appendChild(btn);
              dialog.appendChild(bar);
              document.body.appendChild(dialog);

              window.__GOOFY.markSidebarHeader();
              const barAttr = bar.getAttribute('data-goofy-header');
              const btnLightboxAttr = btn.getAttribute('data-goofy-lightbox-control');
              const run1Pad = getComputedStyle(bar).paddingLeft;
              const run1Left = btn.getBoundingClientRect().left;

              window.__GOOFY.markSidebarHeader();
              const run2Left = btn.getBoundingClientRect().left;

              document.documentElement.classList.add('goofy-fullscreen');
              const fsPad = getComputedStyle(bar).paddingLeft;
              const fsLeft = btn.getBoundingClientRect().left;
              document.documentElement.classList.remove('goofy-fullscreen');

              dialog.remove();
              window.__GOOFY.markSidebarHeader();
              const barAfterClose = bar.getAttribute('data-goofy-header');
              return { barAttr, btnLightboxAttr, run1Pad, run1Left, run2Left, fsPad, fsLeft, barAfterClose };
            })();
            """,
            in: .defaultClient
        )
        expectTrue(topBarErr == nil, "top-bar lightbox geometry check succeeded")
        let topBarDict = topBarResult as? [String: Any]
        expectEqual(topBarDict?["barAttr"] as? String, "true", "lightbox top bar marked with data-goofy-header")
        expectTrue(topBarDict?["btnLightboxAttr"] == nil || topBarDict?["btnLightboxAttr"] is NSNull, "top-bar lightbox button not marked as standalone")
        expectEqual(topBarDict?["run1Pad"] as? String, "38px", "lightbox top bar paddingLeft is 38px")
        expectTrue(((topBarDict?["run1Left"] as? NSNumber)?.doubleValue ?? -1) >= 38.0, "lightbox top bar button shifted >= 38px on run 1")
        expectTrue(((topBarDict?["run2Left"] as? NSNumber)?.doubleValue ?? -1) >= 38.0, "lightbox top bar button stays >= 38px on run 2")
        expectEqual(topBarDict?["fsPad"] as? String, "0px", "lightbox top bar paddingLeft returns to 0px in fullscreen")
        expectEqual((topBarDict?["fsLeft"] as? NSNumber)?.doubleValue, 0.0, "lightbox top bar button returns to 0px in fullscreen")
        expectTrue(topBarDict?["barAfterClose"] == nil || topBarDict?["barAfterClose"] is NSNull, "lightbox top bar unmarked on dialog close")

        // 4. Narrow-width [role="main"] fallback when sidebar is hidden, plus unmarking when sidebar returns
        let (narrowResult, narrowErr) = evalJS(
            webView,
            """
            return (() => {
              const nav = document.getElementById('sidebar-nav');
              const main = document.getElementById('main-pane');
              const mainBar = document.getElementById('main-topbar');
              const mainBtn = document.getElementById('main-back-btn');

              nav.style.display = 'none';
              main.style.display = 'block';
              window.__GOOFY.markSidebarHeader();
              const markedNarrow = mainBar.getAttribute('data-goofy-header');
              const padNarrow = getComputedStyle(mainBar).paddingLeft;
              const leftNarrow = mainBtn.getBoundingClientRect().left;

              document.documentElement.classList.add('goofy-fullscreen');
              const leftFullScreen = mainBtn.getBoundingClientRect().left;
              document.documentElement.classList.remove('goofy-fullscreen');

              nav.style.display = 'block';
              main.style.display = 'none';
              window.__GOOFY.markSidebarHeader();
              const markedAfterReturn = mainBar.getAttribute('data-goofy-header');
              const padAfterReturn = getComputedStyle(mainBar).paddingLeft;
              return { markedNarrow, padNarrow, leftNarrow, leftFullScreen, markedAfterReturn, padAfterReturn };
            })();
            """,
            in: .defaultClient
        )
        expectTrue(narrowErr == nil, "narrow-width [role=\"main\"] geometry check succeeded")
        let narrowDict = narrowResult as? [String: Any]
        expectEqual(narrowDict?["markedNarrow"] as? String, "true", "narrow [role=\"main\"] top bar marked when sidebar hidden")
        expectEqual(narrowDict?["padNarrow"] as? String, "38px", "narrow [role=\"main\"] top bar paddingLeft is 38px")
        expectTrue(((narrowDict?["leftNarrow"] as? NSNumber)?.doubleValue ?? -1) >= 38.0, "narrow [role=\"main\"] Back button shifted >= 38px")
        expectEqual((narrowDict?["leftFullScreen"] as? NSNumber)?.doubleValue, 0.0, "narrow [role=\"main\"] Back button returns to 0px in fullscreen")
        expectTrue(narrowDict?["markedAfterReturn"] == nil || narrowDict?["markedAfterReturn"] is NSNull, "narrow [role=\"main\"] top bar unmarked when sidebar returns")
        expectEqual(narrowDict?["padAfterReturn"] as? String, "0px", "narrow [role=\"main\"] top bar paddingLeft cleared when sidebar returns")

        // 5-7. Positioned controls inside padded <header>: left:0, static in absolute wrapper, left:auto
        let (posHeaderResult, posHeaderErr) = evalJS(
            webView,
            """
            return (() => {
              const nav = document.getElementById('sidebar-nav');
              const origRow = document.getElementById('subpage-common-row');
              origRow.style.display = 'none';

              const hdr = document.createElement('header');
              hdr.id = 'pos-test-header';
              hdr.style.cssText = 'position: relative; width: 320px; height: 48px; display: flex; align-items: center;';

              const absZero = document.createElement('button');
              absZero.type = 'button';
              absZero.style.cssText = 'position: absolute; left: 0px; top: 8px; width: 32px; height: 32px;';

              const absWrap = document.createElement('div');
              absWrap.style.cssText = 'position: absolute; left: 0px; top: 8px; width: 32px; height: 32px;';
              const staticInWrap = document.createElement('button');
              staticInWrap.type = 'button';
              staticInWrap.style.cssText = 'width: 32px; height: 32px;';
              absWrap.appendChild(staticInWrap);

              const absAuto = document.createElement('button');
              absAuto.type = 'button';
              absAuto.style.cssText = 'position: absolute; top: 8px; width: 32px; height: 32px;';

              const scrolledOff = document.createElement('button');
              scrolledOff.type = 'button';
              scrolledOff.style.cssText = 'position: fixed; left: 0px; top: -40px; width: 32px; height: 28px;';

              hdr.append(absZero, absWrap, absAuto, scrolledOff);
              nav.appendChild(hdr);

              window.__GOOFY.markSidebarHeader();
              const r1ZeroLeft = absZero.getBoundingClientRect().left;
              const r1ZeroAttr = absZero.getAttribute('data-goofy-lightbox-control');
              const r1WrapLeft = staticInWrap.getBoundingClientRect().left;
              const r1AutoLeft = absAuto.getBoundingClientRect().left;
              const r1AutoAttr = absAuto.getAttribute('data-goofy-lightbox-control');
              const r1ScrolledAttr = scrolledOff.getAttribute('data-goofy-lightbox-control');

              window.__GOOFY.markSidebarHeader();
              const r2ZeroLeft = absZero.getBoundingClientRect().left;
              const r2WrapLeft = staticInWrap.getBoundingClientRect().left;
              const r2AutoLeft = absAuto.getBoundingClientRect().left;

              document.documentElement.classList.add('goofy-fullscreen');
              const fsZeroLeft = absZero.getBoundingClientRect().left;
              document.documentElement.classList.remove('goofy-fullscreen');
              const restoredZeroLeft = absZero.getBoundingClientRect().left;

              hdr.remove();
              origRow.style.display = 'flex';
              window.__GOOFY.markSidebarHeader();
              return { r1ZeroLeft, r1ZeroAttr, r1WrapLeft, r1AutoLeft, r1AutoAttr, r1ScrolledAttr, r2ZeroLeft, r2WrapLeft, r2AutoLeft, fsZeroLeft, restoredZeroLeft };
            })();
            """,
            in: .defaultClient
        )
        expectTrue(posHeaderErr == nil, "positioned header controls geometry check succeeded")
        let posDict = posHeaderResult as? [String: Any]
        expectTrue(((posDict?["r1ZeroLeft"] as? NSNumber)?.doubleValue ?? -1) >= 38.0, "absolute left:0 button shifted >= 38px on run 1")
        expectEqual(posDict?["r1ZeroAttr"] as? String, "true", "absolute left:0 button gets lightbox fallback marker")
        expectTrue(((posDict?["r2ZeroLeft"] as? NSNumber)?.doubleValue ?? -1) >= 38.0, "absolute left:0 button stays >= 38px on run 2")
        expectEqual((posDict?["fsZeroLeft"] as? NSNumber)?.doubleValue, 0.0, "absolute left:0 button returns to 0px in fullscreen")
        expectTrue(((posDict?["restoredZeroLeft"] as? NSNumber)?.doubleValue ?? -1) >= 38.0, "absolute left:0 button restores >= 38px after fullscreen")
        expectTrue(((posDict?["r1WrapLeft"] as? NSNumber)?.doubleValue ?? -1) >= 38.0, "static button in absolute wrapper shifted >= 38px on run 1")
        expectTrue(((posDict?["r2WrapLeft"] as? NSNumber)?.doubleValue ?? -1) >= 38.0, "static button in absolute wrapper stays >= 38px on run 2")
        let autoLeft1 = (posDict?["r1AutoLeft"] as? NSNumber)?.doubleValue ?? -1
        let autoLeft2 = (posDict?["r2AutoLeft"] as? NSNumber)?.doubleValue ?? -1
        expectTrue(autoLeft1 >= 38.0 && autoLeft1 < 76.0, "absolute left:auto button shifted once by header padding (got \(autoLeft1))")
        expectTrue(autoLeft2 >= 38.0 && autoLeft2 < 76.0, "absolute left:auto button stays single-shifted on run 2 (got \(autoLeft2))")
        expectTrue(posDict?["r1AutoAttr"] == nil || posDict?["r1AutoAttr"] is NSNull, "absolute left:auto button not given fallback marker")
        expectTrue(posDict?["r1ScrolledAttr"] == nil || posDict?["r1ScrolledAttr"] is NSNull, "scrolled-off-top button not given fallback marker")

        // 8. Narrow [role="main"] with absolute left:0 Back button cleared when sidebar returns
        let (narrowAbsResult, narrowAbsErr) = evalJS(
            webView,
            """
            return (() => {
              const nav = document.getElementById('sidebar-nav');
              const main = document.getElementById('main-pane');
              const mainBar = document.getElementById('main-topbar');
              const mainBtn = document.getElementById('main-back-btn');
              mainBar.style.position = 'relative';
              mainBtn.style.cssText = 'position: absolute; left: 0px; top: 8px; width: 32px; height: 32px;';

              nav.style.display = 'none';
              main.style.display = 'block';
              window.__GOOFY.markSidebarHeader();
              const absLeft = mainBtn.getBoundingClientRect().left;
              const absAttr = mainBtn.getAttribute('data-goofy-lightbox-control');

              nav.style.display = 'block';
              main.style.display = 'none';
              window.__GOOFY.markSidebarHeader();
              const attrAfterReturn = mainBtn.getAttribute('data-goofy-lightbox-control');
              return { absLeft, absAttr, attrAfterReturn };
            })();
            """,
            in: .defaultClient
        )
        expectTrue(narrowAbsErr == nil, "narrow [role=\"main\"] absolute button check succeeded")
        let narrowAbsDict = narrowAbsResult as? [String: Any]
        expectTrue(((narrowAbsDict?["absLeft"] as? NSNumber)?.doubleValue ?? -1) >= 38.0, "narrow [role=\"main\"] absolute Back button shifted >= 38px")
        expectEqual(narrowAbsDict?["absAttr"] as? String, "true", "narrow [role=\"main\"] absolute Back button marked")
        expectTrue(narrowAbsDict?["attrAfterReturn"] == nil || narrowAbsDict?["attrAfterReturn"] is NSNull, "narrow [role=\"main\"] absolute Back button unmarked when sidebar returns")

        ucc.removeScriptMessageHandler(forName: "goofy", contentWorld: .defaultClient)
    }

    static func testBackForwardHistoryAndMenuValidation() {
        let vc = ViewController(nibName: nil, bundle: nil)
        let backItem = NSMenuItem(
            title: "Back",
            action: #selector(ViewController.goBack(_:)),
            keyEquivalent: "["
        )
        let forwardItem = NSMenuItem(
            title: "Forward",
            action: #selector(ViewController.goForward(_:)),
            keyEquivalent: "]"
        )
        let reloadItem = NSMenuItem(
            title: "Reload Page",
            action: #selector(ViewController.reloadPage(_:)),
            keyEquivalent: "r"
        )

        expectTrue(!vc.validateMenuItem(backItem), "goBack disabled when webView is nil")
        expectTrue(!vc.validateMenuItem(forwardItem), "goForward disabled when webView is nil")
        expectTrue(vc.validateMenuItem(reloadItem), "other menu items remain enabled when webView is nil")
        vc.goBack(nil)
        vc.goForward(nil)

        final class HistoryTestSchemeHandler: NSObject, WKURLSchemeHandler {
            func webView(_ webView: WKWebView, start urlSchemeTask: any WKURLSchemeTask) {
                guard let url = urlSchemeTask.request.url else { return }
                let data = Data("<!doctype html><html><body>Messenger</body></html>".utf8)
                let response = HTTPURLResponse(
                    url: url,
                    statusCode: 200,
                    httpVersion: "HTTP/1.1",
                    headerFields: ["Content-Type": "text/html; charset=utf-8"]
                )!
                urlSchemeTask.didReceive(response)
                urlSchemeTask.didReceive(data)
                urlSchemeTask.didFinish()
            }

            func webView(_ webView: WKWebView, stop urlSchemeTask: any WKURLSchemeTask) {}
        }

        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        let schemeHandler = HistoryTestSchemeHandler()
        config.setURLSchemeHandler(schemeHandler, forURLScheme: "goofy-test")
        let webView = GoofyWebView(
            frame: NSRect(x: 0, y: 0, width: 800, height: 600),
            configuration: config
        )
        let navWaiter = NavWaiter()
        webView.navigationDelegate = navWaiter
        vc.webView = webView

        webView.load(URLRequest(url: URL(string: "goofy-test://www.facebook.com/messages/")!))
        expectTrue(pumpUntil(timeout: 10.0) { navWaiter.finished }, "back/forward page loaded")
        expectTrue(navWaiter.failedError == nil, "back/forward page loaded without error")

        expectTrue(!webView.canGoBack, "initial canGoBack is false")
        expectTrue(!webView.canGoForward, "initial canGoForward is false")
        expectTrue(!vc.validateMenuItem(backItem), "initial goBack menu item disabled")
        expectTrue(!vc.validateMenuItem(forwardItem), "initial goForward menu item disabled")
        expectTrue(vc.validateMenuItem(reloadItem), "initial reload menu item enabled")

        let (_, pushErr) = evalJS(
            webView,
            "history.pushState({ thread: '1' }, '', '/messages/t/12345');"
        )
        expectTrue(pushErr == nil, "history.pushState succeeded")
        expectTrue(pumpUntil(timeout: 5.0) { webView.canGoBack }, "pushState enables canGoBack")
        expectTrue(webView.canGoBack, "canGoBack true after pushState")
        expectTrue(!webView.canGoForward, "canGoForward false after pushState")

        let (pushedPath, pushedPathErr) = evalJS(webView, "window.location.pathname")
        expectTrue(pushedPathErr == nil, "read pushed pathname")
        expectEqual(pushedPath as? String, "/messages/t/12345", "pathname updated by pushState")
        expectTrue(vc.validateMenuItem(backItem), "goBack menu item enabled after pushState")
        expectTrue(!vc.validateMenuItem(forwardItem), "goForward menu item disabled after pushState")
        expectTrue(vc.validateMenuItem(reloadItem), "reload menu item enabled after pushState")

        vc.goBack(nil)
        expectTrue(
            pumpUntil(timeout: 5.0) { webView.canGoForward && !webView.canGoBack },
            "goBack updates history flags"
        )
        let (backPath, backPathErr) = evalJS(webView, "window.location.pathname")
        expectTrue(backPathErr == nil, "read pathname after goBack")
        expectEqual(backPath as? String, "/messages/", "goBack returned to prior path")
        expectTrue(!vc.validateMenuItem(backItem), "goBack menu item disabled at start of history")
        expectTrue(vc.validateMenuItem(forwardItem), "goForward menu item enabled after goBack")
        expectTrue(vc.validateMenuItem(reloadItem), "reload menu item enabled after goBack")

        vc.goForward(nil)
        expectTrue(
            pumpUntil(timeout: 5.0) { webView.canGoBack && !webView.canGoForward },
            "goForward updates history flags"
        )
        let (forwardPath, forwardPathErr) = evalJS(webView, "window.location.pathname")
        expectTrue(forwardPathErr == nil, "read pathname after goForward")
        expectEqual(forwardPath as? String, "/messages/t/12345", "goForward restored pushed path")
        expectTrue(vc.validateMenuItem(backItem), "goBack menu item enabled after goForward")
        expectTrue(!vc.validateMenuItem(forwardItem), "goForward menu item disabled at end of history")
        expectTrue(vc.validateMenuItem(reloadItem), "reload menu item enabled after goForward")

        webView.navigationDelegate = nil
    }

    static func testFileDropNavigationCancelled() {
        final class FileDropPolicyDelegate: NSObject, WKNavigationDelegate {
            var decisions: [(url: URL, decision: GoofyPolicy.MainNavigationDecision)] = []
            var finishedNavigations = 0

            func webView(
                _ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
            ) {
                guard let url = navigationAction.request.url else {
                    decisionHandler(.allow)
                    return
                }
                let isMainFrame = navigationAction.targetFrame?.isMainFrame ?? true
                let decision = GoofyPolicy.mainNavigationDecision(
                    url: url,
                    isMainFrame: isMainFrame,
                    shouldPerformDownload: navigationAction.shouldPerformDownload,
                    isAuthenticated: true
                )
                decisions.append((url: url, decision: decision))
                switch decision {
                case .allow:
                    decisionHandler(.allow)
                case .download:
                    decisionHandler(.download)
                case .openExternally, .requireLogin, .cancel:
                    decisionHandler(.cancel)
                }
            }

            func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
                finishedNavigations += 1
            }
        }

        let tempFileURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("goofy-drop-test-\(UUID().uuidString).html")
        defer { try? FileManager.default.removeItem(at: tempFileURL) }

        do {
            try "<!doctype html><html><body>Hijacked</body></html>"
                .write(to: tempFileURL, atomically: true, encoding: .utf8)
        } catch {
            failed += 1
            print("FAIL could not write temp file for drop test: \(error)")
            return
        }

        expectEqual(
            GoofyPolicy.mainNavigationDecision(
                url: tempFileURL,
                isMainFrame: true,
                shouldPerformDownload: false,
                isAuthenticated: true
            ),
            .cancel,
            "file:// drop cancelled when authenticated"
        )
        expectEqual(
            GoofyPolicy.mainNavigationDecision(
                url: tempFileURL,
                isMainFrame: true,
                shouldPerformDownload: false,
                isAuthenticated: false
            ),
            .cancel,
            "file:// drop cancelled when unauthenticated"
        )

        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        let webView = WKWebView(
            frame: NSRect(x: 0, y: 0, width: 800, height: 600),
            configuration: config
        )
        let navWaiter = NavWaiter()
        webView.navigationDelegate = navWaiter
        webView.loadHTMLString(
            "<!doctype html><html><body><div id=\"messenger-root\">Messenger</div></body></html>",
            baseURL: URL(string: "https://www.facebook.com/messages/")!
        )
        expectTrue(pumpUntil(timeout: 10.0) { navWaiter.finished }, "drop test base page loaded")
        expectTrue(navWaiter.failedError == nil, "drop test base page loaded without error")

        let policyDelegate = FileDropPolicyDelegate()
        webView.navigationDelegate = policyDelegate
        webView.load(URLRequest(url: tempFileURL))

        expectTrue(
            pumpUntil(timeout: 5.0) { policyDelegate.decisions.contains { $0.url.isFileURL } },
            "policy delegate intercepted file:// navigation"
        )
        let fileDecision = policyDelegate.decisions.first { $0.url.isFileURL }?.decision
        expectEqual(fileDecision, .cancel, "WKNavigationDelegate cancels file:// drop navigation")

        _ = pumpUntil(timeout: 0.2) { false }
        expectEqual(policyDelegate.finishedNavigations, 0, "cancelled file:// navigation did not finish")

        let (currentHref, hrefErr) = evalJS(webView, "window.location.href")
        let (rootText, rootErr) = evalJS(
            webView,
            "document.getElementById('messenger-root')?.textContent"
        )
        expectTrue(hrefErr == nil && rootErr == nil, "drop test DOM inspection succeeded")
        expectEqual(
            currentHref as? String,
            "https://www.facebook.com/messages/",
            "cancelled file:// drop keeps Messenger URL"
        )
        expectEqual(rootText as? String, "Messenger", "cancelled file:// drop keeps Messenger DOM")

        webView.navigationDelegate = nil
    }

    static func testComposerPasteEventWithContentScript(repoDir: URL) {
        let jsURL = repoDir.appendingPathComponent("goofy/content.js")
        guard let jsContent = try? String(contentsOf: jsURL, encoding: .utf8) else {
            failed += 1
            print("FAIL could not read content.js from \(repoDir.path)")
            return
        }

        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()

        let capture = CaptureHandler()
        let ucc = WKUserContentController()
        ucc.add(WeakScriptMessageHandler(capture), contentWorld: .defaultClient, name: "goofy")
        ucc.addUserScript(
            WKUserScript(
                source: jsContent,
                injectionTime: .atDocumentEnd,
                forMainFrameOnly: true,
                in: .defaultClient
            )
        )
        configuration.userContentController = ucc

        let webView = WKWebView(
            frame: NSRect(x: 0, y: 0, width: 800, height: 600),
            configuration: configuration
        )
        let navWaiter = NavWaiter()
        webView.navigationDelegate = navWaiter

        let html = """
            <!doctype html>
            <html>
            <body>
              <div role="navigation"></div>
              <div role="main">
                <div id="composer" contenteditable="true" role="textbox"></div>
              </div>
            </body>
            </html>
            """
        webView.loadHTMLString(html, baseURL: URL(string: "https://www.facebook.com/messages/")!)
        expectTrue(pumpUntil(timeout: 10.0) { navWaiter.finished }, "paste test page loaded")
        expectTrue(navWaiter.failedError == nil, "paste test page loaded without error")

        let (goofyLoaded, goofyErr) = evalJS(
            webView,
            "return Boolean(window.__GOOFY);",
            in: .defaultClient
        )
        expectTrue(goofyErr == nil, "checked window.__GOOFY in defaultClient")
        expectEqual(goofyLoaded as? Bool, true, "content.js loaded in defaultClient")

        let (pasteResult, pasteErr) = evalJS(
            webView,
            """
            (() => {
              const composer = document.getElementById('composer');
              composer.focus();
              composer.dispatchEvent(new MouseEvent('mousedown', { bubbles: true, cancelable: true, button: 0, buttons: 1, clientX: 20, clientY: 20 }));
              composer.dispatchEvent(new MouseEvent('mousemove', { bubbles: true, cancelable: true, button: 0, buttons: 1, clientX: 30, clientY: 20 }));
              composer.dispatchEvent(new MouseEvent('mouseup', { bubbles: true, cancelable: true, button: 0, buttons: 0, clientX: 30, clientY: 20 }));

              let composerPasteCount = 0;
              let documentPasteCount = 0;
              let pastedText = null;
              let pastedFileName = null;
              let pastedFileType = null;
              const defaultPreventedFlags = [];

              composer.addEventListener('paste', (event) => {
                composerPasteCount += 1;
                defaultPreventedFlags.push(event.defaultPrevented);
                const text = event.clipboardData?.getData('text/plain');
                if (text) {
                  pastedText = text;
                  composer.textContent = text;
                }
                const file = event.clipboardData?.files?.[0];
                if (file) {
                  pastedFileName = file.name;
                  pastedFileType = file.type;
                }
              });

              document.addEventListener('paste', () => {
                documentPasteCount += 1;
              });

              const textDT = new DataTransfer();
              textDT.setData('text/plain', 'Hello composer');
              const textEvent = new ClipboardEvent('paste', {
                bubbles: true,
                cancelable: true,
                clipboardData: textDT,
              });
              const textDispatched = composer.dispatchEvent(textEvent);

              const fileDT = new DataTransfer();
              fileDT.items.add(new File(['img'], 'clip.png', { type: 'image/png' }));
              const fileEvent = new ClipboardEvent('paste', {
                bubbles: true,
                cancelable: true,
                clipboardData: fileDT,
              });
              const fileDispatched = composer.dispatchEvent(fileEvent);

              return {
                textDispatched,
                fileDispatched,
                textDefaultPrevented: textEvent.defaultPrevented,
                fileDefaultPrevented: fileEvent.defaultPrevented,
                defaultPreventedFlags,
                composerPasteCount,
                documentPasteCount,
                pastedText,
                composerContent: composer.textContent,
                pastedFileName,
                pastedFileType,
                stillFocused: document.activeElement === composer,
              };
            })();
            """
        )
        expectTrue(pasteErr == nil, "composer paste dispatch succeeded")
        let pasteDict = pasteResult as? [String: Any]
        expectEqual(pasteDict?["textDispatched"] as? Bool, true, "text paste event dispatched")
        expectEqual(pasteDict?["fileDispatched"] as? Bool, true, "file paste event dispatched")
        expectEqual(pasteDict?["textDefaultPrevented"] as? Bool, false, "text paste not defaultPrevented")
        expectEqual(pasteDict?["fileDefaultPrevented"] as? Bool, false, "file paste not defaultPrevented")
        expectEqual(pasteDict?["defaultPreventedFlags"] as? [Bool], [false, false], "listener saw uncancelled paste events")
        expectEqual(pasteDict?["composerPasteCount"] as? Int, 2, "composer received both paste events")
        expectEqual(pasteDict?["documentPasteCount"] as? Int, 2, "document received both bubbled paste events")
        expectEqual(pasteDict?["pastedText"] as? String, "Hello composer", "pasted text delivered intact")
        expectEqual(pasteDict?["composerContent"] as? String, "Hello composer", "composer updated with pasted text")
        expectEqual(pasteDict?["pastedFileName"] as? String, "clip.png", "pasted file name delivered intact")
        expectEqual(pasteDict?["pastedFileType"] as? String, "image/png", "pasted file type delivered intact")
        expectEqual(pasteDict?["stillFocused"] as? Bool, true, "composer retained focus after interaction and paste")

        _ = pumpUntil(timeout: 0.2) { false }
        let dragMessages = capture.messages.filter { $0["type"] as? String == "startWindowDrag" }
        expectEqual(dragMessages.count, 0, "composer interaction emitted zero startWindowDrag messages")

        ucc.removeScriptMessageHandler(forName: "goofy", contentWorld: .defaultClient)
        webView.navigationDelegate = nil
    }

    static func testCreateWebViewPopupIsolationAndMessageFilter() {
        final class FakeCallNavigationAction: WKNavigationAction {
            private let targetURL: URL

            init(url: URL) {
                self.targetURL = url
                super.init()
            }

            override var request: URLRequest {
                URLRequest(url: targetURL)
            }
        }

        final class FakeScriptMessage: WKScriptMessage {
            private let fakeName: String
            private let fakeBody: Any
            private let fakeWebView: WKWebView

            init(name: String, body: Any, webView: WKWebView) {
                self.fakeName = name
                self.fakeBody = body
                self.fakeWebView = webView
                super.init()
            }

            override var name: String { fakeName }
            override var body: Any { fakeBody }
            override var webView: WKWebView? { fakeWebView }
        }

        let mainWindow = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 600, height: 400),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        mainWindow.isReleasedWhenClosed = false
        mainWindow.backgroundColor = .red
        let vc = ViewController(nibName: nil, bundle: nil)

        let parentUCC = WKUserContentController()
        parentUCC.addUserScript(
            WKUserScript(
                source: "window.__PARENT_SCRIPT = true;",
                injectionTime: .atDocumentEnd,
                forMainFrameOnly: true,
                in: .defaultClient
            )
        )
        parentUCC.add(WeakScriptMessageHandler(vc), contentWorld: .defaultClient, name: "goofy")

        let mainConfig = WKWebViewConfiguration()
        mainConfig.websiteDataStore = .nonPersistent()
        mainConfig.userContentController = parentUCC
        let mainWebView = GoofyWebView(
            frame: NSRect(x: 0, y: 0, width: 600, height: 400),
            configuration: mainConfig
        )
        vc.webView = mainWebView
        mainWindow.contentView = mainWebView

        let popupConfig = WKWebViewConfiguration()
        popupConfig.websiteDataStore = .nonPersistent()
        popupConfig.userContentController = parentUCC
        let action = FakeCallNavigationAction(
            url: URL(string: "https://www.facebook.com/groupcall/ROOM:123")!)

        let popupWebView = vc.webView(
            mainWebView,
            createWebViewWith: popupConfig,
            for: action,
            windowFeatures: WKWindowFeatures()
        )
        expectTrue(popupWebView != nil, "createWebViewWith returns popup webView for call URL")
        if let popupWebView {
            expectEqual(
                popupWebView.configuration.mediaTypesRequiringUserActionForPlayback,
                [],
                "call popup allows immediate WebRTC audio/video playback without extra gesture"
            )
            expectTrue(
                popupWebView.configuration.userContentController !== parentUCC,
                "call popup receives isolated WKUserContentController"
            )
            expectEqual(
                popupWebView.configuration.userContentController.userScripts.count,
                0,
                "call popup has zero inherited user scripts"
            )

            // Cross-window script message from popup must be ignored by ViewController
            let crossWindowMsg = FakeScriptMessage(
                name: "goofy",
                body: ["type": "theme", "backgroundColor": "rgb(0, 0, 0)"],
                webView: popupWebView
            )
            vc.userContentController(parentUCC, didReceive: crossWindowMsg)
            expectEqual(
                mainWindow.backgroundColor,
                .red,
                "theme message from foreign WKWebView ignored"
            )

            // Cleanly close the CallWindowController window created by createWebViewWith
            if let callWindow = NSApplication.shared.windows.first(where: {
                $0.delegate is CallWindowController
            }) {
                callWindow.close()
                _ = pumpUntil(timeout: 0.3) { callWindow.delegate == nil }
            }
        }

        parentUCC.removeScriptMessageHandler(forName: "goofy", contentWorld: .defaultClient)
        mainWindow.close()
    }

    static func testPendingThreadNavigationDeliveryAndCleanup() {
        let vc = ViewController(nibName: nil, bundle: nil)
        vc.view = NSView(frame: NSRect(x: 0, y: 0, width: 600, height: 400))

        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        let webView = GoofyWebView(
            frame: NSRect(x: 0, y: 0, width: 600, height: 400),
            configuration: config
        )
        let navWaiter = NavWaiter()
        webView.navigationDelegate = navWaiter
        vc.webView = webView

        // Before URL loads: pending key stored, newer click replaces older key
        vc.navigateToThread(threadKey: "/messages/t/first")
        expectEqual(vc.pendingThreadKey, "/messages/t/first", "pendingThreadKey queued before initial load")
        vc.navigateToThread(threadKey: "/messages/t/second")
        expectEqual(vc.pendingThreadKey, "/messages/t/second", "newer notification click replaces older pendingThreadKey")

        // Loaded page without window.__GOOFY: keepOnFailure=true retains, keepOnFailure=false consumes one-shot
        webView.loadHTMLString(
            "<!doctype html><html><body>No bridge yet</body></html>",
            baseURL: URL(string: "https://www.facebook.com/messages/")!
        )
        expectTrue(pumpUntil(timeout: 10.0) { navWaiter.finished }, "pending thread test page loaded")

        vc.deliverPendingThread(keepOnFailure: true)
        expectTrue(
            pumpUntil(timeout: 3.0) { vc.pendingThreadKey == "/messages/t/second" },
            "keepOnFailure=true retains pendingThreadKey when __GOOFY is absent"
        )

        vc.deliverPendingThread(keepOnFailure: false)
        expectEqual(vc.pendingThreadKey, nil, "pendingThreadKey cleared synchronously on one-shot replay")
        _ = pumpUntil(timeout: 0.3) { false }
        expectEqual(vc.pendingThreadKey, nil, "keepOnFailure=false does not restore pendingThreadKey on failure")

        // Clear while async __GOOFY check is in flight: stale failure cannot restore pendingThreadKey
        vc.navigateToThread(threadKey: "/messages/t/in-flight-cleared")
        vc.clearPendingThreadNavigation()
        _ = pumpUntil(timeout: 0.3) { false }
        expectEqual(vc.pendingThreadKey, nil, "clearPendingThreadNavigation invalidates in-flight restore")

        // Clear helper (shared by logOut and cancelled login) drops restored pending key without touching default data store
        vc.navigateToThread(threadKey: "/messages/t/cleared")
        expectTrue(
            pumpUntil(timeout: 3.0) { vc.pendingThreadKey == "/messages/t/cleared" },
            "pendingThreadKey restored before clear"
        )
        vc.clearPendingThreadNavigation()
        expectEqual(vc.pendingThreadKey, nil, "clearPendingThreadNavigation drops pendingThreadKey")

        // With window.__GOOFY installed: immediate delivery and post-load replay deliver exact threadKey
        let (_, stubErr) = evalJS(
            webView,
            "window.__GOOFY = { navigateToThread(k) { window.__navigatedKey = k; } };",
            in: .defaultClient
        )
        expectTrue(stubErr == nil, "installed __GOOFY stub in defaultClient")

        vc.navigateToThread(threadKey: "/messages/t/delivered")
        expectTrue(
            pumpUntil(timeout: 3.0) {
                (evalJS(webView, "return window.__navigatedKey;", in: .defaultClient).0 as? String)
                    == "/messages/t/delivered"
            },
            "navigateToThread delivers immediately when loaded with __GOOFY"
        )
        expectEqual(vc.pendingThreadKey, nil, "pendingThreadKey nil after immediate delivery")

        let replayConfig = WKWebViewConfiguration()
        replayConfig.websiteDataStore = .nonPersistent()
        let replayUCC = WKUserContentController()
        replayUCC.addUserScript(
            WKUserScript(
                source: "window.__GOOFY = { navigateToThread(k) { window.__navigatedKey = k; } };",
                injectionTime: .atDocumentEnd,
                forMainFrameOnly: true,
                in: .defaultClient
            )
        )
        replayConfig.userContentController = replayUCC
        let replayWebView = GoofyWebView(
            frame: NSRect(x: 0, y: 0, width: 600, height: 400),
            configuration: replayConfig
        )
        let replayWaiter = NavWaiter()
        replayWebView.navigationDelegate = replayWaiter
        vc.webView = replayWebView

        replayWebView.loadHTMLString(
            "<!doctype html><html><body>Reloading</body></html>",
            baseURL: URL(string: "https://www.facebook.com/messages/")!
        )
        vc.navigateToThread(threadKey: "/messages/t/after-load")
        expectTrue(pumpUntil(timeout: 10.0) { replayWaiter.finished }, "replay test page loaded")
        vc.deliverPendingThread(keepOnFailure: false)
        expectTrue(
            pumpUntil(timeout: 3.0) {
                (evalJS(replayWebView, "return window.__navigatedKey;", in: .defaultClient).0 as? String)
                    == "/messages/t/after-load"
            },
            "deliverPendingThread replays queued click after load completes"
        )
        expectEqual(vc.pendingThreadKey, nil, "pendingThreadKey cleared after replay")

        webView.navigationDelegate = nil
        replayWebView.navigationDelegate = nil
    }

    static func testWindowsToRestorePriority() {
        func makeWindow() -> NSWindow {
            let w = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 300, height: 200),
                styleMask: [.titled, .closable],
                backing: .buffered,
                defer: false
            )
            w.isReleasedWhenClosed = false
            return w
        }

        let mainWin = makeWindow()
        let extraWin = makeWindow()
        let loginController = SafariLoginController()
        let loginWin = makeWindow()
        loginWin.delegate = loginController

        let callConfig = WKWebViewConfiguration()
        callConfig.websiteDataStore = .nonPersistent()
        let callController = CallWindowController(configuration: callConfig) { _ in }
        let callWin = NSApplication.shared.windows.first {
            ($0.delegate as AnyObject?) === callController
        }
        expectTrue(callWin != nil, "CallWindowController window exists for restore test")

        if let callWin {
            let withLogin = WebViewHelpers.windowsToRestore(
                allWindows: [mainWin, callWin, loginWin],
                mainWindow: mainWin
            )
            expectEqual(withLogin.count, 1, "login active restores only login window")
            expectTrue(withLogin.first === loginWin, "login window prioritized over main and call")

            let mainAndCall = WebViewHelpers.windowsToRestore(
                allWindows: [callWin, mainWin, extraWin],
                mainWindow: mainWin
            )
            expectEqual(mainAndCall.count, 2, "main and active call restored together")
            expectTrue(mainAndCall.first === mainWin, "mainWindow restored first")
            expectTrue(mainAndCall.last === callWin, "call window restored last so it ends up key")

            let onlyCall = WebViewHelpers.windowsToRestore(
                allWindows: [extraWin, callWin],
                mainWindow: nil
            )
            expectEqual(onlyCall.count, 1, "nil mainWindow with call restores call window")
            expectTrue(onlyCall.first === callWin, "active call window returned when mainWindow nil")

            callController.closeCall()
            let afterCallClosed = WebViewHelpers.windowsToRestore(
                allWindows: [callWin, mainWin],
                mainWindow: mainWin
            )
            expectEqual(afterCallClosed.count, 1, "closed call window excluded from restore")
            expectTrue(afterCallClosed.first === mainWin, "only mainWindow restored after call closes")
        }

        let fallback = WebViewHelpers.windowsToRestore(
            allWindows: [mainWin, extraWin],
            mainWindow: nil
        )
        expectEqual(fallback.count, 2, "fallback returns allWindows when no login/call/main")

        loginWin.delegate = nil
        loginWin.close()
        mainWin.close()
        extraWin.close()
    }

    static func testWebViewRecyclingPreservesChromeZOrderAndReleasesOldWebView() {
        let container = NSView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
        let vc = ViewController(nibName: nil, bundle: nil)
        vc.view = container

        weak var weakOldWebView: GoofyWebView?
        autoreleasepool {
            let initialConfig = WKWebViewConfiguration()
            initialConfig.websiteDataStore = .nonPersistent()
            let initialWebView = GoofyWebView(frame: container.bounds, configuration: initialConfig)
            weakOldWebView = initialWebView
            vc.webView = initialWebView
            container.addSubview(initialWebView)
            vc.recycleWebView(loading: URL(string: "about:blank")!, clearMemoryCache: false)
        }

        expectTrue(weakOldWebView == nil, "recycled old GoofyWebView deallocated cleanly")
        expectTrue(vc.webView != nil, "new GoofyWebView installed after recycle")
        expectTrue(vc.webView.superview === container, "new GoofyWebView added to container")

        let trafficLights = container.subviews.first { $0 is VerticalTrafficLightsView }
        expectTrue(trafficLights != nil, "VerticalTrafficLightsView present after recycle")
        if let trafficLights,
            let webIdx = container.subviews.firstIndex(where: { $0 === vc.webView }),
            let lightsIdx = container.subviews.firstIndex(where: { $0 === trafficLights })
        {
            expectTrue(webIdx < lightsIdx, "VerticalTrafficLightsView stays above recycled GoofyWebView")
        }

        // Second recycle reuses existing trafficLightsView without duplicating it
        weak var weakSecondWebView: GoofyWebView?
        autoreleasepool {
            weakSecondWebView = vc.webView
            vc.recycleWebView(loading: URL(string: "about:blank")!, clearMemoryCache: false)
        }
        expectTrue(weakSecondWebView == nil, "second recycle releases previous GoofyWebView")
        let trafficLightsCount = container.subviews.filter { $0 is VerticalTrafficLightsView }.count
        expectEqual(trafficLightsCount, 1, "exactly one VerticalTrafficLightsView after multiple recycles")
        let webViewCount = container.subviews.filter { $0 is GoofyWebView }.count
        expectEqual(webViewCount, 1, "exactly one GoofyWebView after multiple recycles")
    }

    static func testGitHubUpdaterExtractAndSignatureValidation() {
        let fm = FileManager.default
        let workDir = fm.temporaryDirectory.appendingPathComponent(
            "goofy-updater-test-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: workDir) }

        do {
            try fm.createDirectory(at: workDir, withIntermediateDirectories: true)
            let fakeApp = workDir.appendingPathComponent("Goofy.app", isDirectory: true)
            let contentsDir = fakeApp.appendingPathComponent("Contents", isDirectory: true)
            try fm.createDirectory(at: contentsDir, withIntermediateDirectories: true)
            let plist = """
                <?xml version="1.0" encoding="UTF-8"?>
                <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
                <plist version="1.0"><dict>
                <key>CFBundleIdentifier</key><string>cc.buechele.Goofy</string>
                </dict></plist>
                """
            try plist.write(
                to: contentsDir.appendingPathComponent("Info.plist"),
                atomically: true,
                encoding: .utf8
            )

            let zipURL = workDir.appendingPathComponent("Goofy-4.0.999.zip")
            let zipProc = Process()
            zipProc.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
            zipProc.currentDirectoryURL = workDir
            zipProc.arguments = ["-q", "-r", zipURL.path, "Goofy.app"]
            try zipProc.run()
            zipProc.waitUntilExit()
            expectEqual(zipProc.terminationStatus, 0, "created test update zip")

            let extractDir = workDir.appendingPathComponent("extracted", isDirectory: true)
            try fm.createDirectory(at: extractDir, withIntermediateDirectories: true)
            let locatedApp = try GitHubUpdater.extractZipAndLocateApp(
                zipURL: zipURL, into: extractDir)
            expectEqual(locatedApp.lastPathComponent, "Goofy.app", "extractZipAndLocateApp locates extracted .app")

            // Unsigned/tampered .app must fail code signature verification
            var threwUnsigned = false
            do {
                try GitHubUpdater.verifyDownloadedApp(
                    at: locatedApp,
                    expectedBundleID: "cc.buechele.Goofy",
                    referenceAppURL: locatedApp
                )
            } catch {
                threwUnsigned = true
            }
            expectTrue(threwUnsigned, "verifyDownloadedApp rejects unsigned/tampered app bundle")

            // Mismatched bundle identifier must fail before signature check
            var threwMismatch = false
            do {
                try GitHubUpdater.verifyDownloadedApp(
                    at: locatedApp,
                    expectedBundleID: "com.evil.OtherApp",
                    referenceAppURL: locatedApp
                )
            } catch GitHubUpdater.UpdateError.bundleIdentifierMismatch {
                threwMismatch = true
            } catch {
                threwMismatch = false
            }
            expectTrue(threwMismatch, "verifyDownloadedApp rejects mismatched CFBundleIdentifier")
        } catch {
            failed += 1
            print("FAIL testGitHubUpdaterExtractAndSignatureValidation threw: \(error)")
        }
    }

    static func testDeveloperExtrasPreferenceToggle() {
        let defaults = UserDefaults.standard
        let key = WebViewHelpers.developerExtrasEnabledKey
        let prev = defaults.object(forKey: key)
        defer {
            if let prev {
                defaults.set(prev, forKey: key)
            } else {
                defaults.removeObject(forKey: key)
            }
        }

        defaults.removeObject(forKey: key)
        expectEqual(WebViewHelpers.isDeveloperExtrasEnabled, false, "developerExtrasEnabled defaults to false in non-DEBUG builds")
        defaults.set(true, forKey: key)
        expectEqual(WebViewHelpers.isDeveloperExtrasEnabled, true, "developerExtrasEnabled respects UserDefaults opt-in")
        defaults.set(false, forKey: key)
        expectEqual(WebViewHelpers.isDeveloperExtrasEnabled, false, "developerExtrasEnabled respects UserDefaults opt-out")
    }

    static func testMainWebViewAutoplayPolicyWindowHideSuspensionAndURLKVO() {
        let container = NSView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
        let vc = ViewController(nibName: nil, bundle: nil)
        vc.view = container
        vc.recycleWebView(loading: URL(string: "about:blank")!, clearMemoryCache: false)

        expectEqual(
            vc.webView.configuration.mediaTypesRequiringUserActionForPlayback,
            .all,
            "main WKWebView requires user action for media playback to prevent 375 Hz silent WebAudio idle spin"
        )

        expectEqual(vc.isMediaPlaybackSuspended, false, "media playback starts unsuspended")
        vc.handleWindowHidden()
        expectEqual(vc.isMediaPlaybackSuspended, true, "handleWindowHidden suspends idle media playback")
        vc.handleWindowShown()
        expectEqual(vc.isMediaPlaybackSuspended, false, "handleWindowShown resumes media playback")
    }

    static func testReloadControllerTimerToleranceAndMemoryPressure() {
        var isActive = true
        var inCall = false
        var hasDraft = false
        var currentDate = Date(timeIntervalSince1970: 1_000_000)
        var trimCount = 0
        var reloadReasons: [String] = []

        let controller = ReloadController(
            isLoginActive: { false },
            isAppActive: { isActive },
            isInActiveCall: { inCall },
            hasLoadedURL: { true },
            onReload: { reason in reloadReasons.append(reason) },
            onMemoryPressureTrim: { trimCount += 1 },
            checkHasUnsentDraft: { cb in cb(hasDraft) },
            now: { currentDate }
        )

        controller.start()
        expectEqual(
            controller.reloadTimerTolerance,
            ReloadController.reloadTimerToleranceInterval,
            "reloadTimer configures 5-minute tolerance for App Nap coalescing"
        )

        // While active: trims cache without disrupting active user with recycle
        controller.handleMemoryPressure()
        expectEqual(trimCount, 1, "memory pressure trims cache while active")
        expectEqual(reloadReasons, [], "memory pressure does not recycle while active")

        // While inactive with unsent draft: trims cache and defers recycle
        isActive = false
        hasDraft = true
        controller.handleMemoryPressure()
        expectEqual(trimCount, 2, "memory pressure trims cache when draft exists")
        expectEqual(reloadReasons, [], "memory pressure respects unsent draft guard")
        expectEqual(controller.reloadPending, true, "deferred draft recycle marks reloadPending")

        // Inactive with no draft: triggers memory-pressure recycle and sets cooldown timestamp
        hasDraft = false
        controller.handleMemoryPressure()
        expectEqual(trimCount, 3, "memory pressure trims cache before recycle")
        expectEqual(reloadReasons, ["memory-pressure"], "memory pressure recycles inactive WebView")
        expectTrue(controller.lastRecycleDate != nil, "recycle records lastRecycleDate")

        // Within 30-minute cooldown: trims cache only, no thrash
        currentDate = currentDate.addingTimeInterval(600)
        controller.handleMemoryPressure()
        expectEqual(trimCount, 4, "memory pressure still trims cache during cooldown")
        expectEqual(reloadReasons, ["memory-pressure"], "cooldown prevents repeated recycles")

        // After 30-minute cooldown: recycles again
        currentDate = currentDate.addingTimeInterval(1300)
        inCall = true
        controller.handleMemoryPressure()
        expectEqual(reloadReasons, ["memory-pressure"], "active call blocks memory-pressure recycle")
        inCall = false
        controller.handleMemoryPressure()
        expectEqual(
            reloadReasons,
            ["memory-pressure", "memory-pressure"],
            "memory pressure recycles again after cooldown"
        )

        controller.stop()
        expectTrue(controller.reloadTimerTolerance == nil, "stop invalidates reloadTimer")
    }

    static func main() {
        NSApplication.shared.setActivationPolicy(.prohibited)
        let repoPath = CommandLine.arguments.count > 1
            ? CommandLine.arguments[1]
            : FileManager.default.currentDirectoryPath
        let repoURL = URL(fileURLWithPath: repoPath)

        testSafariUserAgent()
        testWeakScriptMessageHandler()
        testWeakScriptMessageHandlerForwardingAndPostDealloc()
        testVerticalTrafficLightsAndTopDragStrip()
        testVerticalTrafficLightsActionsAndDragGuard()
        testReloadControllerLifecycle()
        testReloadControllerResignGraceAndDraftProtection()
        testReloadControllerAsyncDraftCheckRaceGuards()
        testCurrentMemoryFootprintMB()
        testWindowChromeControllerThemeAndDragGuard()
        testZoomLevelClamping()
        testPermissionDeniedAlertInfo()
        testNotificationPresentationOptions()
        testPushStateUpdatesActiveThreadDetection()
        testNotificationsWhenActiveMenuValidation()
        testPrepareDownloadDestination(repoDir: repoURL)
        testSafariLoginControllerCloseCleanup()
        testCallWindowControllerLifecycle()
        testCallWindowControllerDefersReload()
        testWebViewEndToEnd(repoDir: repoURL)
        testLightboxAndNarrowLayoutGeometry(repoDir: repoURL)
        testBackForwardHistoryAndMenuValidation()
        testFileDropNavigationCancelled()
        testComposerPasteEventWithContentScript(repoDir: repoURL)
        testCreateWebViewPopupIsolationAndMessageFilter()
        testPendingThreadNavigationDeliveryAndCleanup()
        testWindowsToRestorePriority()
        testWebViewRecyclingPreservesChromeZOrderAndReleasesOldWebView()
        testGitHubUpdaterExtractAndSignatureValidation()
        testDeveloperExtrasPreferenceToggle()
        testMainWebViewAutoplayPolicyWindowHideSuspensionAndURLKVO()
        testReloadControllerTimerToleranceAndMemoryPressure()

        print("WebKitIntegrationTests: \(passed) passed, \(failed) failed")
        exit(failed > 0 ? 1 : 0)
    }
}
