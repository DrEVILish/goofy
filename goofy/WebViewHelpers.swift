//
//  WebViewHelpers.swift
//  goofy
//
//  Shared WKWebView helpers for ViewController, SafariLoginController, and CallWindowController.
//

import AVFoundation
import Cocoa
import Darwin
import os
import WebKit

enum WebViewHelpers {
    static let logger = Logger(subsystem: "cc.buechele.Goofy", category: "app")
    static let developerExtrasEnabledKey = "DeveloperExtrasEnabled"

    static var isDeveloperExtrasEnabled: Bool {
        #if DEBUG
            return true
        #else
            return UserDefaults.standard.bool(forKey: developerExtrasEnabledKey)
        #endif
    }

    static func currentMemoryFootprintMB() -> Double? {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(
            MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) { infoPtr in
            infoPtr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { intPtr in
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), intPtr, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        return Double(info.phys_footprint) / (1024.0 * 1024.0)
    }

    static var safariUserAgent: String {
        let osVersion = ProcessInfo.processInfo.operatingSystemVersion
        let osVersionString =
            "\(osVersion.majorVersion)_\(osVersion.minorVersion)_\(osVersion.patchVersion)"
        return
            "Mozilla/5.0 (Macintosh; Intel Mac OS X \(osVersionString)) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Safari/605.1.15"
    }

    static func openExternalURL(_ url: URL) {
        guard GoofyPolicy.isAllowedExternalURL(url) else { return }
        NSWorkspace.shared.open(url)
    }

    static func windowsToRestore(allWindows: [NSWindow], mainWindow: NSWindow?) -> [NSWindow] {
        // If login is active, focus only the login window so the hidden main
        // window stays out of sight until login finishes.
        let loginWindows = allWindows.filter { $0.delegate is SafariLoginController }
        if !loginWindows.isEmpty {
            return loginWindows
        }
        let callWindows = allWindows.filter { $0.delegate is CallWindowController }
        if let mainWindow {
            return [mainWindow] + callWindows.filter { $0 !== mainWindow }
        }
        if !callWindows.isEmpty {
            return callWindows
        }
        return allWindows
    }

    static func hasFacebookAuthCookie(completion: @escaping (Bool) -> Void) {
        WKWebsiteDataStore.default().httpCookieStore.getAllCookies { cookies in
            let authenticated = cookies.contains { cookie in
                GoofyPolicy.isFacebookAuthCookie(domain: cookie.domain, name: cookie.name)
            }
            DispatchQueue.main.async {
                completion(authenticated)
            }
        }
    }

    static func presentJavaScriptAlert(message: String, completionHandler: @escaping () -> Void) {
        let alert = NSAlert()
        alert.messageText = message
        alert.addButton(withTitle: "OK")
        alert.runModal()
        completionHandler()
    }

    static func presentJavaScriptConfirm(
        message: String, completionHandler: @escaping (Bool) -> Void
    ) {
        let alert = NSAlert()
        alert.messageText = message
        alert.addButton(withTitle: "OK")
        alert.addButton(withTitle: "Cancel")
        completionHandler(alert.runModal() == .alertFirstButtonReturn)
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

    static func requestMediaPermissions(for mediaTypes: [AVMediaType]) async -> [AVMediaType] {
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

    static func showPermissionDeniedAlert(for deniedTypes: [AVMediaType]) {
        let info = permissionDeniedAlertInfo(for: deniedTypes)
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

    static func handleMediaCapturePermission(
        origin: WKSecurityOrigin,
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
            let deniedTypes = await Self.requestMediaPermissions(for: mediaTypes)
            if deniedTypes.isEmpty {
                decisionHandler(.grant)
            } else {
                decisionHandler(.deny)
                Self.showPermissionDeniedAlert(for: deniedTypes)
            }
        }
    }
}

final class WeakScriptMessageHandler: NSObject, WKScriptMessageHandler {
    weak var target: (any WKScriptMessageHandler)?

    init(_ target: any WKScriptMessageHandler) {
        self.target = target
    }

    func userContentController(
        _ userContentController: WKUserContentController, didReceive message: WKScriptMessage
    ) {
        target?.userContentController(userContentController, didReceive: message)
    }
}
