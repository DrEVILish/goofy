//
//  AppDelegate.swift
//  goofy
//
//  Created by Daniel Büchele on 02/01/2026.
//

import Cocoa
import os
import ServiceManagement

@main
class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {

    static let updater = GitHubUpdater(
        owner: "DrEVILish", repo: "goofy", releasePrefix: "Goofy")

    private weak var mainWindow: NSWindow?
    private static let startupUpdateCheckDelay: TimeInterval = 15.0

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Set window delegate to intercept close events
        if let window = NSApplication.shared.windows.first {
            mainWindow = window
            window.delegate = self
            window.setFrameAutosaveName("MainWindow")
        }

        // Defer automatic update check so it doesn't compete with initial Messenger load
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.startupUpdateCheckDelay) {
            [weak self] in
            Self.updater.check { result in
                switch result {
                case .updateReady(let version, let bundleURL):
                    self?.showUpdateAlert(version: version, bundleURL: bundleURL)
                case .upToDate:
                    WebViewHelpers.logger.info("[Updater] App is up to date")
                case .failed(let error):
                    WebViewHelpers.logger.info(
                        "[Updater] Background check failed: \(error.localizedDescription, privacy: .public)"
                    )
                }
            }
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        // Keep running in dock when window closed
        return false
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        // Hide window instead of closing when close button or CMD+W is pressed
        (sender.contentViewController as? ViewController)?.handleWindowHidden()
        sender.orderOut(nil)
        return false
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool)
        -> Bool
    {
        // Reopen window when dock icon clicked. `flag` is unreliable after a
        // windowShouldClose -> orderOut cycle, so always restore each selected window.
        let windowsToRestore = WebViewHelpers.windowsToRestore(
            allWindows: sender.windows, mainWindow: mainWindow)
        for window in windowsToRestore {
            (window.contentViewController as? ViewController)?.handleWindowShown()
            if window.isMiniaturized {
                window.deminiaturize(self)
            }
            window.makeKeyAndOrderFront(self)
        }
        return true
    }

    private func showUpdateAlert(version: String, bundleURL: URL) {
        let alert = NSAlert()
        alert.messageText = "Update Available"
        alert.informativeText =
            "A new version (\(version)) of Goofy is ready to install. The app will restart after updating."
        alert.alertStyle = .informational
        alert.addButton(withTitle: "Install & Restart")
        alert.addButton(withTitle: "Later")

        let response = alert.runModal()
        if response == .alertFirstButtonReturn {
            do {
                try Self.updater.install(downloadedAppURL: bundleURL)
            } catch {
                WebViewHelpers.logger.error(
                    "[Updater] Install failed: \(error.localizedDescription, privacy: .public)")
                let errorAlert = NSAlert()
                errorAlert.messageText = "Update Install Failed"
                errorAlert.informativeText = error.localizedDescription
                errorAlert.alertStyle = .warning
                errorAlert.addButton(withTitle: "OK")
                errorAlert.runModal()
            }
        }
    }

    @IBAction func toggleLaunchAtLogin(_ sender: Any?) {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
                if SMAppService.mainApp.status == .requiresApproval {
                    let alert = NSAlert()
                    alert.messageText = "Approval Required"
                    alert.informativeText =
                        "Goofy needs approval in System Settings > General > Login Items to launch at login."
                    alert.alertStyle = .informational
                    alert.addButton(withTitle: "Open Login Items")
                    alert.addButton(withTitle: "OK")
                    if alert.runModal() == .alertFirstButtonReturn {
                        SMAppService.openSystemSettingsLoginItems()
                    }
                }
            }
        } catch {
            WebViewHelpers.logger.error(
                "Failed to update Launch at Login: \(error.localizedDescription, privacy: .public)"
            )
            let alert = NSAlert()
            alert.messageText = "Could Not Update Launch at Login"
            alert.informativeText = error.localizedDescription
            alert.alertStyle = .warning
            alert.addButton(withTitle: "OK")
            alert.runModal()
        }
    }

    @IBAction func openGitHub(_ sender: Any?) {
        if let url = URL(string: "https://github.com/DrEVILish/goofy") {
            NSWorkspace.shared.open(url)
        }
    }

    @IBAction func checkForUpdates(_ sender: Any?) {
        Self.updater.check { [weak self] result in
            switch result {
            case .updateReady(let version, let bundleURL):
                self?.showUpdateAlert(version: version, bundleURL: bundleURL)
            case .upToDate:
                let alert = NSAlert()
                alert.messageText = "No Update Available"
                alert.informativeText = "You're running the latest version of Goofy."
                alert.alertStyle = .informational
                alert.addButton(withTitle: "OK")
                alert.runModal()
            case .failed(let error):
                let alert = NSAlert()
                alert.messageText = "Update Check Failed"
                alert.informativeText = error.localizedDescription
                alert.alertStyle = .warning
                alert.addButton(withTitle: "OK")
                alert.runModal()
            }
        }
    }

}

// MARK: - NSMenuItemValidation

extension AppDelegate: NSMenuItemValidation {
    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if menuItem.action == #selector(toggleLaunchAtLogin(_:)) {
            switch SMAppService.mainApp.status {
            case .enabled:
                menuItem.state = .on
            case .requiresApproval:
                menuItem.state = .mixed
            default:
                menuItem.state = .off
            }
            return true
        }
        return true
    }
}
