//
//  WebViewHelpers.swift
//  goofy
//
//  Shared WKWebView helpers for ViewController and SafariLoginController.
//

import Cocoa
import os
import WebKit

enum WebViewHelpers {
    static let logger = Logger(subsystem: "cc.buechele.Goofy", category: "app")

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
