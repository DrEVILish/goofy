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
    static let reloadTimerToleranceInterval: TimeInterval = 5 * 60  // 5 minutes for App Nap coalescing

    private let reloadInterval: TimeInterval = 3 * 60 * 60  // 3 hours
    private let isLoginActive: () -> Bool
    private let isAppActive: () -> Bool
    private let isInActiveCall: () -> Bool
    private let hasLoadedURL: () -> Bool
    private let onReload: (_ reason: String) -> Void
    private let onMemoryPressureTrim: (() -> Void)?
    private let scheduleAfter: (_ delay: TimeInterval, _ work: @escaping () -> Void) -> DispatchWorkItem
    private let resignActiveGraceDelay: TimeInterval
    private let checkHasUnsentDraft: ((@escaping (Bool) -> Void) -> Void)?
    private let memoryFootprintMB: () -> Double?
    private let now: () -> Date

    private(set) var reloadPending = false
    private(set) var lastLoadFailed = false
    private(set) var retryAttempts = 0
    private(set) var processRecoveryAttempts = 0
    private(set) var wasNetworkConnected = true
    private(set) var lastRecycleDate: Date?
    private var resignGraceGeneration: UInt64 = 0
    private var draftCheckGeneration: UInt64 = 0

    var reloadTimerTolerance: TimeInterval? { reloadTimer?.tolerance }

    nonisolated(unsafe) private var reloadTimer: Timer?
    nonisolated(unsafe) private var pendingReloadWorkItem: DispatchWorkItem?
    nonisolated(unsafe) private var resignGraceWorkItem: DispatchWorkItem?
    nonisolated(unsafe) private var networkMonitor: NWPathMonitor?
    nonisolated(unsafe) private var memoryPressureSource: DispatchSourceMemoryPressure?

    init(
        isLoginActive: @escaping () -> Bool,
        isAppActive: @escaping () -> Bool = { NSApplication.shared.isActive },
        isInActiveCall: @escaping () -> Bool,
        hasLoadedURL: @escaping () -> Bool,
        onReload: @escaping (_ reason: String) -> Void,
        onMemoryPressureTrim: (() -> Void)? = nil,
        scheduleAfter: ((_ delay: TimeInterval, _ work: @escaping () -> Void) -> DispatchWorkItem)? =
            nil,
        resignActiveGraceDelay: TimeInterval = GoofyPolicy.resignActiveReloadGraceDelay,
        checkHasUnsentDraft: ((@escaping (Bool) -> Void) -> Void)? = nil,
        memoryFootprintMB: @escaping () -> Double? = { WebViewHelpers.currentMemoryFootprintMB() },
        now: @escaping () -> Date = { Date() }
    ) {
        self.isLoginActive = isLoginActive
        self.isAppActive = isAppActive
        self.isInActiveCall = isInActiveCall
        self.hasLoadedURL = hasLoadedURL
        self.onReload = onReload
        self.onMemoryPressureTrim = onMemoryPressureTrim
        self.scheduleAfter =
            scheduleAfter ?? { delay, work in
                let item = DispatchWorkItem(block: work)
                DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
                return item
            }
        self.resignActiveGraceDelay = resignActiveGraceDelay
        self.checkHasUnsentDraft = checkHasUnsentDraft
        self.memoryFootprintMB = memoryFootprintMB
        self.now = now
    }

    deinit {
        reloadTimer?.invalidate()
        pendingReloadWorkItem?.cancel()
        resignGraceWorkItem?.cancel()
        networkMonitor?.cancel()
        memoryPressureSource?.cancel()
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
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(applicationDidBecomeActiveNotification(_:)),
            name: NSApplication.didBecomeActiveNotification,
            object: nil
        )
        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(systemDidWakeNotification(_:)),
            name: NSWorkspace.didWakeNotification,
            object: NSWorkspace.shared
        )

        reloadTimer?.invalidate()
        let timer = Timer.scheduledTimer(
            withTimeInterval: reloadInterval,
            repeats: true
        ) { [weak self] _ in
            self?.handleTimerFired()
        }
        timer.tolerance = Self.reloadTimerToleranceInterval
        reloadTimer = timer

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

        memoryPressureSource?.cancel()
        let pressureSource = DispatchSource.makeMemoryPressureSource(
            eventMask: [.warning, .critical], queue: .main)
        pressureSource.setEventHandler { [weak self] in
            self?.handleMemoryPressure()
        }
        pressureSource.resume()
        memoryPressureSource = pressureSource

        let mem = memoryLogSuffix()
        WebViewHelpers.logger.info("ReloadController started\(mem, privacy: .public)")
    }

    func stop() {
        reloadTimer?.invalidate()
        reloadTimer = nil
        pendingReloadWorkItem?.cancel()
        pendingReloadWorkItem = nil
        cancelResignGraceReload()
        draftCheckGeneration &+= 1
        networkMonitor?.cancel()
        networkMonitor = nil
        memoryPressureSource?.cancel()
        memoryPressureSource = nil
        NotificationCenter.default.removeObserver(self)
        NSWorkspace.shared.notificationCenter.removeObserver(self)
    }

    func cancelPending() {
        pendingReloadWorkItem?.cancel()
        pendingReloadWorkItem = nil
        cancelResignGraceReload()
        draftCheckGeneration &+= 1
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
        cancelResignGraceReload()
        draftCheckGeneration &+= 1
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
        let mem = memoryLogSuffix()
        guard let delay = GoofyPolicy.processRecoveryDelay(attempt: processRecoveryAttempts) else {
            WebViewHelpers.logger.error(
                "WebContent process terminated repeatedly; stopping automatic recovery\(mem, privacy: .public)"
            )
            return
        }
        let attempt = processRecoveryAttempts
        processRecoveryAttempts += 1
        WebViewHelpers.logger.error(
            "WebContent process terminated; scheduling recovery \(attempt, privacy: .public) in \(delay, privacy: .public)s\(mem, privacy: .public)"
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
        guard reloadPending && !isInActiveCall() else { return }
        cancelResignGraceReload()
        let generation = resignGraceGeneration
        resignGraceWorkItem = scheduleAfter(resignActiveGraceDelay) { [weak self] in
            guard let self, self.resignGraceGeneration == generation else { return }
            self.resignGraceWorkItem = nil
            guard self.reloadPending && !self.isAppActive() && !self.isInActiveCall() else {
                return
            }
            self.performReload(reason: "deferred-background", bypassGuards: false)
        }
    }

    func handleApplicationDidBecomeActive() {
        cancelResignGraceReload()
    }

    func handleMemoryPressure() {
        onMemoryPressureTrim?()
        let elapsed = lastRecycleDate.map { now().timeIntervalSince($0) }
        let active = isAppActive()
        let inCall = isInActiveCall()
        let loginActive = isLoginActive()
        let mem = memoryLogSuffix()
        if GoofyPolicy.shouldRecycleOnMemoryPressure(
            isAppActive: active,
            isInActiveCall: inCall,
            isLoginActive: loginActive,
            secondsSinceLastRecycle: elapsed
        ) {
            WebViewHelpers.logger.info(
                "Memory pressure detected; scheduling background WebView recycle\(mem, privacy: .public)"
            )
            performReload(reason: "memory-pressure", bypassGuards: false)
        } else {
            WebViewHelpers.logger.info(
                "Memory pressure detected; trimmed cache only (active=\(active, privacy: .public), call=\(inCall, privacy: .public))\(mem, privacy: .public)"
            )
        }
    }

    private func cancelResignGraceReload() {
        resignGraceWorkItem?.cancel()
        resignGraceWorkItem = nil
        resignGraceGeneration &+= 1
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
            if GoofyPolicy.shouldCheckUnsentDraftBeforeReload(reason: reason),
                let checkHasUnsentDraft
            {
                draftCheckGeneration &+= 1
                let generation = draftCheckGeneration
                checkHasUnsentDraft { [weak self] hasDraft in
                    if Thread.isMainThread {
                        self?.finishDraftCheckedReload(
                            reason: reason, hasDraft: hasDraft, generation: generation)
                    } else {
                        DispatchQueue.main.async {
                            self?.finishDraftCheckedReload(
                                reason: reason, hasDraft: hasDraft, generation: generation)
                        }
                    }
                }
                return
            }
        }
        executeReload(reason: reason)
    }

    private func finishDraftCheckedReload(
        reason: String, hasDraft: Bool, generation: UInt64
    ) {
        guard draftCheckGeneration == generation else { return }
        if hasDraft {
            reloadPending = true
            let mem = memoryLogSuffix()
            WebViewHelpers.logger.info(
                "Reload deferred due to unsent draft (reason=\(reason, privacy: .public))\(mem, privacy: .public)"
            )
            return
        }
        guard !isLoginActive() else { return }
        if isInActiveCall() {
            reloadPending = true
            WebViewHelpers.logger.info(
                "Reload deferred during active call (reason=\(reason, privacy: .public))"
            )
            return
        }
        if isAppActive() {
            reloadPending = true
            WebViewHelpers.logger.info(
                "Reload deferred because app became active (reason=\(reason, privacy: .public))"
            )
            return
        }
        executeReload(reason: reason)
    }

    private func executeReload(reason: String) {
        pendingReloadWorkItem?.cancel()
        pendingReloadWorkItem = nil
        cancelResignGraceReload()
        draftCheckGeneration &+= 1
        reloadPending = false
        if GoofyPolicy.shouldRecycleWebViewOnReload(reason: reason) {
            lastRecycleDate = now()
        }
        onReload(reason)
        let mem = memoryLogSuffix()
        WebViewHelpers.logger.info(
            "Reload performed (\(reason, privacy: .public))\(mem, privacy: .public)")
    }

    private func memoryLogSuffix() -> String {
        guard let mb = memoryFootprintMB(), mb.isFinite, mb > 0 else {
            return ""
        }
        return String(format: " mem=%.1fMB", mb)
    }

    @objc private func systemDidWakeNotification(_ notification: Notification) {
        handleSystemDidWake()
    }

    @objc private func applicationDidResignActiveNotification(_ notification: Notification) {
        handleApplicationDidResignActive()
    }

    @objc private func applicationDidBecomeActiveNotification(_ notification: Notification) {
        handleApplicationDidBecomeActive()
    }
}
