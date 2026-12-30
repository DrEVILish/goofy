//
//  ReloadController.swift
//  goofy
//
//  Owns periodic reload scheduling, wake/network recovery, navigation retry
//  backoff, and WebContent process-termination recovery.
//

import Cocoa
import Network
import os

final class ReloadController {
    private let reloadInterval: TimeInterval = 3 * 60 * 60  // 3 hours
    private let isLoginActive: () -> Bool
    private let isAppActive: () -> Bool
    private let isInActiveCall: () -> Bool
    private let hasLoadedURL: () -> Bool
    private let onReload: (_ reason: String) -> Void
    private let scheduleAfter: (_ delay: TimeInterval, _ work: @escaping () -> Void) -> DispatchWorkItem

    private(set) var reloadPending = false
    private(set) var lastLoadFailed = false
    private(set) var retryAttempts = 0
    private(set) var processRecoveryAttempts = 0
    private(set) var wasNetworkConnected = true

    nonisolated(unsafe) private var reloadTimer: Timer?
    nonisolated(unsafe) private var pendingReloadWorkItem: DispatchWorkItem?
    nonisolated(unsafe) private var networkMonitor: NWPathMonitor?

    init(
        isLoginActive: @escaping () -> Bool,
        isAppActive: @escaping () -> Bool = { NSApplication.shared.isActive },
        isInActiveCall: @escaping () -> Bool,
        hasLoadedURL: @escaping () -> Bool,
        onReload: @escaping (_ reason: String) -> Void,
        scheduleAfter: ((_ delay: TimeInterval, _ work: @escaping () -> Void) -> DispatchWorkItem)? =
            nil
    ) {
        self.isLoginActive = isLoginActive
        self.isAppActive = isAppActive
        self.isInActiveCall = isInActiveCall
        self.hasLoadedURL = hasLoadedURL
        self.onReload = onReload
        self.scheduleAfter =
            scheduleAfter ?? { delay, work in
                let item = DispatchWorkItem(block: work)
                DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
                return item
            }
    }

    deinit {
        reloadTimer?.invalidate()
        pendingReloadWorkItem?.cancel()
        networkMonitor?.cancel()
        NotificationCenter.default.removeObserver(self)
        NSWorkspace.shared.notificationCenter.removeObserver(self)
    }

    func start() {
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(applicationDidResignActiveNotification(_:)),
            name: NSApplication.didResignActiveNotification,
            object: nil
        )
        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(systemDidWakeNotification(_:)),
            name: NSWorkspace.didWakeNotification,
            object: NSWorkspace.shared
        )

        reloadTimer?.invalidate()
        reloadTimer = Timer.scheduledTimer(
            withTimeInterval: reloadInterval,
            repeats: true
        ) { [weak self] _ in
            self?.handleTimerFired()
        }

        networkMonitor?.cancel()
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { [weak self] path in
            let isConnected = path.status == .satisfied
            DispatchQueue.main.async {
                self?.handleNetworkStatus(isConnected: isConnected)
            }
        }
        monitor.start(queue: DispatchQueue(label: "NetworkMonitor"))
        networkMonitor = monitor
    }

    func stop() {
        reloadTimer?.invalidate()
        reloadTimer = nil
        pendingReloadWorkItem?.cancel()
        pendingReloadWorkItem = nil
        networkMonitor?.cancel()
        networkMonitor = nil
        NotificationCenter.default.removeObserver(self)
        NSWorkspace.shared.notificationCenter.removeObserver(self)
    }

    func cancelPending() {
        pendingReloadWorkItem?.cancel()
        pendingReloadWorkItem = nil
        reloadPending = false
    }

    func manualReload() {
        cancelPending()
        retryAttempts = 0
        processRecoveryAttempts = 0
        performReload(reason: "manual", bypassGuards: true)
    }

    func didFinishNavigation() {
        lastLoadFailed = false
        retryAttempts = 0
        processRecoveryAttempts = 0
        pendingReloadWorkItem?.cancel()
        pendingReloadWorkItem = nil
    }

    func didFailNavigation(_ error: Error) {
        let nsError = error as NSError
        guard GoofyPolicy.shouldRetryNavigationError(domain: nsError.domain, code: nsError.code)
        else {
            return
        }
        lastLoadFailed = true
        guard wasNetworkConnected, let delay = GoofyPolicy.reloadRetryDelay(attempt: retryAttempts)
        else {
            return
        }
        let attempt = retryAttempts
        retryAttempts += 1
        WebViewHelpers.logger.error(
            "Scheduling reload retry \(attempt, privacy: .public) in \(delay, privacy: .public)s (domain=\(nsError.domain, privacy: .public), code=\(nsError.code, privacy: .public))"
        )
        scheduleReload(after: delay, reason: "retry-\(attempt)")
    }

    func handleWebContentProcessTerminated() {
        guard let delay = GoofyPolicy.processRecoveryDelay(attempt: processRecoveryAttempts) else {
            WebViewHelpers.logger.error(
                "WebContent process terminated repeatedly; stopping automatic recovery")
            return
        }
        let attempt = processRecoveryAttempts
        processRecoveryAttempts += 1
        WebViewHelpers.logger.error(
            "WebContent process terminated; scheduling recovery \(attempt, privacy: .public) in \(delay, privacy: .public)s"
        )
        scheduleReload(after: delay, reason: "process-terminated-\(attempt)")
    }

    func handleTimerFired() {
        let active = isAppActive()
        let inCall = isInActiveCall()
        if GoofyPolicy.shouldDeferAutomaticReload(isAppActive: active, isInActiveCall: inCall) {
            reloadPending = true
            WebViewHelpers.logger.info(
                "Reload deferred (active=\(active, privacy: .public), call=\(inCall, privacy: .public))"
            )
        } else {
            performReload(reason: "timer", bypassGuards: false)
        }
    }

    func handleSystemDidWake() {
        WebViewHelpers.logger.info("System woke from sleep - scheduling reload in 2.5s")
        scheduleReload(after: 2.5, reason: "wake")
    }

    func handleNetworkStatus(isConnected: Bool) {
        if GoofyPolicy.shouldReloadOnNetworkRestored(
            wasConnected: wasNetworkConnected,
            isConnected: isConnected,
            hasLoadedURL: hasLoadedURL(),
            lastLoadFailed: lastLoadFailed
        ) {
            WebViewHelpers.logger.info("Network connection restored - scheduling reload in 1.0s")
            scheduleReload(after: 1.0, reason: "network-restored")
        }
        wasNetworkConnected = isConnected
    }

    func handleApplicationDidResignActive() {
        if reloadPending && !isInActiveCall() {
            performReload(reason: "deferred-background", bypassGuards: false)
        }
    }

    private func scheduleReload(after delay: TimeInterval, reason: String) {
        pendingReloadWorkItem?.cancel()
        pendingReloadWorkItem = scheduleAfter(delay) { [weak self] in
            self?.performReload(reason: reason, bypassGuards: false)
        }
    }

    private func performReload(reason: String, bypassGuards: Bool) {
        if !bypassGuards {
            guard !isLoginActive() else { return }
            if isInActiveCall() {
                reloadPending = true
                WebViewHelpers.logger.info(
                    "Reload deferred during active call (reason=\(reason, privacy: .public))"
                )
                return
            }
        }
        pendingReloadWorkItem?.cancel()
        pendingReloadWorkItem = nil
        reloadPending = false
        onReload(reason)
        WebViewHelpers.logger.info("Reload performed (\(reason, privacy: .public))")
    }

    @objc private func systemDidWakeNotification(_ notification: Notification) {
        handleSystemDidWake()
    }

    @objc private func applicationDidResignActiveNotification(_ notification: Notification) {
        handleApplicationDidResignActive()
    }
}
