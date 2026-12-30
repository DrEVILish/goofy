//
//  AppDelegate.swift
//  goofy
//
//  Created by Daniel Büchele on 02/01/2026.
//

import AppUpdater
import Cocoa
import Combine
import os
import ServiceManagement
internal import Version

@main
class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {

    static let appUpdater = AppUpdater(
        owner: "DrEVILish", repo: "goofy", releasePrefix: "Goofy")

    private var cancellables = Set<AnyCancellable>()
    private weak var mainWindow: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Set window delegate to intercept close events
        if let window = NSApplication.shared.windows.first {
            mainWindow = window
            window.delegate = self
            window.setFrameAutosaveName("MainWindow")
        }


        // Observe update state changes to show install prompt
        Self.appUpdater.$state
            .receive(on: DispatchQueue.main)
            .sink { [weak self] state in
                WebViewHelpers.logger.info(
                    "[AutoUpdater] State changed: \(String(describing: state), privacy: .public)")
                if case .downloaded(let release, _, let bundle) = state {
                    self?.showUpdateAlert(version: release.tagName.description, bundle: bundle)
                }
            }
            .store(in: &cancellables)

        Self.appUpdater.check()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        // Keep running in dock when window closed
        return false
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        // Hide window instead of closing when close button or CMD+W is pressed
        sender.orderOut(nil)
        return false
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool)
        -> Bool
    {
        // If login is active, focus only the login window so the hidden main
        // window stays out of sight until login finishes.
        let loginWindows = sender.windows.filter { $0.delegate is SafariLoginController }
        let windowsToRestore: [NSWindow]
        if !loginWindows.isEmpty {
            windowsToRestore = loginWindows
        } else if let mainWindow {
            windowsToRestore = [mainWindow]
        } else {
            // Reopen window when dock icon clicked. `flag` is unreliable after a
            // windowShouldClose -> orderOut cycle, so always restore each window.
            windowsToRestore = sender.windows
        }
        for window in windowsToRestore {
            if window.isMiniaturized {
                window.deminiaturize(self)
            }
            window.makeKeyAndOrderFront(self)
        }
        return true
    }

    private func showUpdateAlert(version: String, bundle: Bundle) {
        let alert = NSAlert()
        alert.messageText = "Update Available"
        alert.informativeText =
            "A new version (\(version)) of Goofy is ready to install. The app will restart after updating."
        alert.alertStyle = .informational
        alert.addButton(withTitle: "Install & Restart")
        alert.addButton(withTitle: "Later")

        let response = alert.runModal()
        if response == .alertFirstButtonReturn {
            Self.appUpdater.install(bundle)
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
        let showUpToDateAlert: () -> Void = {
            DispatchQueue.main.async {
                let alert = NSAlert()
                alert.messageText = "No Update Available"
                alert.informativeText = "You're running the latest version of Goofy."
                alert.alertStyle = .informational
                alert.addButton(withTitle: "OK")
                alert.runModal()
            }
        }

        Self.appUpdater.check(
            success: {
                // Success is called when check completes - if no update window appears,
                // it means we're on the latest version
                showUpToDateAlert()
            },
            fail: { error in
                // AUError.cancelled means the app is already up-to-date (not an actual error)
                if case AUError.cancelled = error {
                    showUpToDateAlert()
                    return
                }
                DispatchQueue.main.async {
                    let alert = NSAlert()
                    alert.messageText = "Update Check Failed"
                    alert.informativeText = error.localizedDescription
                    alert.alertStyle = .warning
                    alert.addButton(withTitle: "OK")
                    alert.runModal()
                }
            }
        )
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
