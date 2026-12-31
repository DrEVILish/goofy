import Foundation

@main
enum GoofyPolicyTests {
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

    static func url(_ string: String) -> URL {
        URL(string: string)!
    }

    static func main() {
        // hostMatches
        expectEqual(GoofyPolicy.hostMatches("facebook.com", domains: ["facebook.com"]), true, "exact domain")
        expectEqual(GoofyPolicy.hostMatches("www.facebook.com", domains: ["facebook.com"]), true, "subdomain")
        expectEqual(GoofyPolicy.hostMatches("WWW.FACEBOOK.COM", domains: ["facebook.com"]), true, "uppercase subdomain")
        expectEqual(GoofyPolicy.hostMatches("facebook.com.evil.com", domains: ["facebook.com"]), false, "suffix spoof")
        expectEqual(GoofyPolicy.hostMatches("evilfacebook.com", domains: ["facebook.com"]), false, "prefix spoof")
        expectEqual(GoofyPolicy.hostMatches(".facebook.com", domains: ["facebook.com"]), false, "leading dot rejected")
        expectEqual(GoofyPolicy.hostMatches("", domains: ["facebook.com"]), false, "empty host")
        expectEqual(GoofyPolicy.hostMatches(nil, domains: ["facebook.com"]), false, "nil host")
        expectEqual(GoofyPolicy.hostMatches("facebook.com", domains: []), false, "empty domains list")
        expectEqual(GoofyPolicy.hostMatches("a.b.c.facebook.com", domains: ["facebook.com"]), true, "deep subdomain")
        expectEqual(GoofyPolicy.hostMatches("facebook.com.", domains: ["facebook.com"]), false, "trailing dot rejected")

        // isFacebookAuthCookie
        expectEqual(GoofyPolicy.isFacebookAuthCookie(domain: ".facebook.com", name: "c_user"), true, "leading dot cookie")
        expectEqual(GoofyPolicy.isFacebookAuthCookie(domain: "www.facebook.com", name: "c_user"), true, "subdomain cookie")
        expectEqual(GoofyPolicy.isFacebookAuthCookie(domain: "facebook.com", name: "c_user"), true, "exact facebook cookie")
        expectEqual(GoofyPolicy.isFacebookAuthCookie(domain: "facebook.com", name: "xs"), false, "wrong cookie name")
        expectEqual(GoofyPolicy.isFacebookAuthCookie(domain: ".facebook.com.evil.com", name: "c_user"), false, "spoofed cookie domain")
        expectEqual(GoofyPolicy.isFacebookAuthCookie(domain: "", name: "c_user"), false, "empty cookie domain")
        expectEqual(GoofyPolicy.isFacebookAuthCookie(domain: "..facebook.com", name: "c_user"), false, "double dot cookie domain")
        expectEqual(GoofyPolicy.isFacebookAuthCookie(domain: ".evilfacebook.com", name: "c_user"), false, "prefix spoof cookie domain")
        expectEqual(GoofyPolicy.isFacebookAuthCookie(domain: ".FACEBOOK.COM", name: "c_user"), true, "uppercase cookie domain")
        expectEqual(GoofyPolicy.isFacebookAuthCookie(domain: "facebook.com", name: "C_USER"), false, "case-sensitive cookie name")
        expectEqual(GoofyPolicy.isFacebookAuthCookie(domain: ".", name: "c_user"), false, "single dot cookie domain rejected")

        // isDataRecordDomainMatch
        expectEqual(GoofyPolicy.isDataRecordDomainMatch("facebook.com"), true, "data record facebook")
        expectEqual(GoofyPolicy.isDataRecordDomainMatch("www.messenger.com"), true, "data record messenger")
        expectEqual(GoofyPolicy.isDataRecordDomainMatch("m.facebook.com"), true, "data record m.facebook.com")
        expectEqual(GoofyPolicy.isDataRecordDomainMatch("evilfacebook.com"), false, "data record spoof")
        expectEqual(GoofyPolicy.isDataRecordDomainMatch(".facebook.com"), false, "data record leading dot rejected")
        expectEqual(GoofyPolicy.isDataRecordDomainMatch(""), false, "data record empty rejected")
        expectEqual(GoofyPolicy.isDataRecordDomainMatch("facebook.com.evil.com"), false, "data record suffix spoof rejected")

        // isAllowedExternalURL
        expectEqual(GoofyPolicy.isAllowedExternalURL(url("https://example.com")), true, "https allowed")
        expectEqual(GoofyPolicy.isAllowedExternalURL(url("HTTPS://example.com")), true, "uppercase HTTPS allowed")
        expectEqual(GoofyPolicy.isAllowedExternalURL(url("http://example.com")), true, "http allowed")
        expectEqual(GoofyPolicy.isAllowedExternalURL(url("mailto:test@example.com")), true, "mailto allowed")
        expectEqual(GoofyPolicy.isAllowedExternalURL(url("MAILTO:test@example.com")), true, "uppercase MAILTO allowed")
        expectEqual(GoofyPolicy.isAllowedExternalURL(url("tel:+15551234567")), true, "tel allowed")
        expectEqual(GoofyPolicy.isAllowedExternalURL(url("TEL:+15551234567")), true, "uppercase TEL allowed")
        expectEqual(GoofyPolicy.isAllowedExternalURL(url("file:///etc/passwd")), false, "file blocked")
        expectEqual(GoofyPolicy.isAllowedExternalURL(url("smb://server/share")), false, "smb blocked")
        expectEqual(GoofyPolicy.isAllowedExternalURL(url("shortcuts://run-shortcut?name=foo")), false, "shortcuts blocked")
        expectEqual(GoofyPolicy.isAllowedExternalURL(url("javascript:alert(1)")), false, "javascript blocked")

        // isAllowedMediaCaptureOrigin
        expectEqual(GoofyPolicy.isAllowedMediaCaptureOrigin(protocol: "https", host: "www.facebook.com"), true, "https facebook allowed")
        expectEqual(GoofyPolicy.isAllowedMediaCaptureOrigin(protocol: "HTTPS", host: "messenger.com"), true, "uppercase https messenger allowed")
        expectEqual(GoofyPolicy.isAllowedMediaCaptureOrigin(protocol: "http", host: "www.facebook.com"), false, "http denied")
        expectEqual(GoofyPolicy.isAllowedMediaCaptureOrigin(protocol: "https", host: "facebook.com.evil.com"), false, "lookalike denied")
        expectEqual(GoofyPolicy.isAllowedMediaCaptureOrigin(protocol: "https", host: "scontent.fbcdn.net"), false, "fbcdn denied for media")
        expectEqual(GoofyPolicy.isAllowedMediaCaptureOrigin(protocol: "https", host: "accountkit.com"), false, "accountkit denied for media")
        expectEqual(GoofyPolicy.isAllowedMediaCaptureOrigin(protocol: "https", host: ""), false, "empty host denied for media")
        expectEqual(GoofyPolicy.isAllowedMediaCaptureOrigin(protocol: "https", host: "m.messenger.com"), true, "messenger subdomain allowed for media")
        expectEqual(GoofyPolicy.isAllowedMediaCaptureOrigin(protocol: "blob", host: "www.facebook.com"), false, "blob denied for media")
        expectEqual(GoofyPolicy.isAllowedMediaCaptureOrigin(protocol: "file", host: ""), false, "file empty host denied for media")
        expectEqual(GoofyPolicy.isAllowedMediaCaptureOrigin(protocol: "https", host: "evilfacebook.com"), false, "prefix spoof denied for media")

        // isLoginAuthPage & isLoginCompletionHost
        expectEqual(GoofyPolicy.isLoginAuthPage(url("https://www.facebook.com/login.php")), true, "login.php is auth page")
        expectEqual(GoofyPolicy.isLoginAuthPage(url("https://www.facebook.com/login/")), true, "login/ is auth page")
        expectEqual(GoofyPolicy.isLoginAuthPage(url("https://www.facebook.com/checkpoint/123")), true, "checkpoint is auth page")
        expectEqual(GoofyPolicy.isLoginAuthPage(url("https://www.facebook.com/two_step_verification")), true, "two_step_verification is auth page")
        expectEqual(GoofyPolicy.isLoginAuthPage(url("https://www.facebook.com/recover")), true, "recover is auth page")
        expectEqual(GoofyPolicy.isLoginAuthPage(url("https://www.facebook.com/cookie/consent")), true, "cookie consent is auth page")
        expectEqual(GoofyPolicy.isLoginAuthPage(url("https://www.facebook.com/dialog/oauth")), true, "dialog oauth is auth page")
        expectEqual(GoofyPolicy.isLoginAuthPage(url("https://www.facebook.com/v2/dialog/oauth")), true, "v2 dialog oauth is auth page")
        expectEqual(GoofyPolicy.isLoginAuthPage(url("https://www.facebook.com/auth/step")), true, "auth step is auth page")
        expectEqual(GoofyPolicy.isLoginAuthPage(url("https://www.facebook.com/messages/")), false, "messages not auth page")
        expectEqual(GoofyPolicy.isLoginAuthPage(url("https://www.messenger.com/login")), false, "messenger login not facebook auth page")
        expectEqual(GoofyPolicy.isLoginAuthPage(url("http://www.facebook.com/login")), false, "http login not auth page")
        expectEqual(GoofyPolicy.isLoginCompletionHost(url("https://www.messenger.com/")), true, "messenger completion host")
        expectEqual(GoofyPolicy.isLoginCompletionHost(url("http://www.facebook.com/")), false, "http facebook not completion host")
        expectEqual(GoofyPolicy.isLoginCompletionHost(url("https://facebook.com.evil.com/")), false, "spoofed completion host")

        // isLoginPopupAllowed
        expectEqual(GoofyPolicy.isLoginPopupAllowed(url("https://www.facebook.com/checkpoint")), true, "facebook checkpoint popup allowed")
        expectEqual(GoofyPolicy.isLoginPopupAllowed(url("https://accountkit.com/v1")), true, "accountkit popup allowed")
        expectEqual(GoofyPolicy.isLoginPopupAllowed(url("https://www.messenger.com/t/1")), true, "messenger popup allowed")
        expectEqual(GoofyPolicy.isLoginPopupAllowed(url("https://www.meta.com/help")), false, "meta help popup opens externally")
        expectEqual(GoofyPolicy.isLoginPopupAllowed(url("https://example.com")), false, "external https popup opens externally")
        expectEqual(GoofyPolicy.isLoginPopupAllowed(url("http://www.facebook.com/login")), false, "http facebook popup blocked")
        expectEqual(GoofyPolicy.isLoginPopupAllowed(url("file:///etc/passwd")), false, "file popup blocked")

        // mainNavigationDecision
        expectEqual(
            GoofyPolicy.mainNavigationDecision(
                url: url("blob:https://www.facebook.com/abc"),
                isMainFrame: true,
                shouldPerformDownload: false,
                isAuthenticated: true
            ),
            .download,
            "blob downloads"
        )
        expectEqual(
            GoofyPolicy.mainNavigationDecision(
                url: url("https://scontent.fbcdn.net/file.png"),
                isMainFrame: true,
                shouldPerformDownload: true,
                isAuthenticated: true
            ),
            .download,
            "shouldPerformDownload takes priority over allow"
        )
        expectEqual(
            GoofyPolicy.mainNavigationDecision(
                url: url("https://www.youtube.com/embed/123"),
                isMainFrame: false,
                shouldPerformDownload: false,
                isAuthenticated: true
            ),
            .allow,
            "subframe allowed without launching browser"
        )
        expectEqual(
            GoofyPolicy.mainNavigationDecision(
                url: url("https://www.facebook.com/messages/t/42"),
                isMainFrame: true,
                shouldPerformDownload: false,
                isAuthenticated: false
            ),
            .allow,
            "facebook messages allowed"
        )
        expectEqual(
            GoofyPolicy.mainNavigationDecision(
                url: url("https://www.facebook.com/login.php?next=/messages/"),
                isMainFrame: true,
                shouldPerformDownload: false,
                isAuthenticated: false
            ),
            .requireLogin,
            "unauthenticated login redirect requires login"
        )
        expectEqual(
            GoofyPolicy.mainNavigationDecision(
                url: url("https://www.facebook.com/login/"),
                isMainFrame: true,
                shouldPerformDownload: false,
                isAuthenticated: true
            ),
            .requireLogin,
            "expired session login redirect requires login"
        )
        expectEqual(
            GoofyPolicy.mainNavigationDecision(
                url: url("https://www.facebook.com/checkpoint/99"),
                isMainFrame: true,
                shouldPerformDownload: false,
                isAuthenticated: true
            ),
            .requireLogin,
            "checkpoint redirect requires login"
        )
        expectEqual(
            GoofyPolicy.mainNavigationDecision(
                url: url("https://www.facebook.com.evil.com/messages/"),
                isMainFrame: true,
                shouldPerformDownload: false,
                isAuthenticated: true
            ),
            .openExternally,
            "lookalike messages URL sent externally instead of allowed"
        )
        expectEqual(
            GoofyPolicy.mainNavigationDecision(
                url: url("https://www.facebook.com.evil.com/messages/"),
                isMainFrame: true,
                shouldPerformDownload: false,
                isAuthenticated: false
            ),
            .cancel,
            "unauthenticated lookalike cancelled"
        )
        expectEqual(
            GoofyPolicy.mainNavigationDecision(
                url: url("file:///etc/passwd"),
                isMainFrame: true,
                shouldPerformDownload: false,
                isAuthenticated: true
            ),
            .cancel,
            "file URL blocked in main frame"
        )
        expectEqual(
            GoofyPolicy.mainNavigationDecision(
                url: url("https://example.com/article"),
                isMainFrame: true,
                shouldPerformDownload: false,
                isAuthenticated: true
            ),
            .openExternally,
            "external https link opens externally"
        )

        expectEqual(
            GoofyPolicy.mainNavigationDecision(
                url: url("BLOB:https://www.facebook.com/abc"),
                isMainFrame: true,
                shouldPerformDownload: false,
                isAuthenticated: true
            ),
            .download,
            "uppercase BLOB downloads"
        )
        expectEqual(
            GoofyPolicy.mainNavigationDecision(
                url: url("HTTPS://www.facebook.com/messages"),
                isMainFrame: true,
                shouldPerformDownload: false,
                isAuthenticated: true
            ),
            .allow,
            "uppercase HTTPS /messages without trailing slash allowed"
        )
        expectEqual(
            GoofyPolicy.mainNavigationDecision(
                url: url("https://www.facebook.com/messages/e2ee/t/123"),
                isMainFrame: true,
                shouldPerformDownload: false,
                isAuthenticated: true
            ),
            .allow,
            "e2ee messages thread allowed"
        )
        expectEqual(
            GoofyPolicy.mainNavigationDecision(
                url: url("https://cdn.fbsbx.com/attachment"),
                isMainFrame: true,
                shouldPerformDownload: false,
                isAuthenticated: true
            ),
            .allow,
            "https fbsbx allowed"
        )
        expectEqual(
            GoofyPolicy.mainNavigationDecision(
                url: url("https://scontent.fbcdn.net/photo.jpg"),
                isMainFrame: true,
                shouldPerformDownload: false,
                isAuthenticated: true
            ),
            .allow,
            "https fbcdn allowed"
        )
        expectEqual(
            GoofyPolicy.mainNavigationDecision(
                url: url("http://cdn.fbsbx.com/attachment"),
                isMainFrame: true,
                shouldPerformDownload: false,
                isAuthenticated: false
            ),
            .cancel,
            "http fbsbx cancelled when unauthenticated"
        )
        expectEqual(
            GoofyPolicy.mainNavigationDecision(
                url: url("http://scontent.fbcdn.net/photo.jpg"),
                isMainFrame: true,
                shouldPerformDownload: false,
                isAuthenticated: false
            ),
            .cancel,
            "http fbcdn cancelled when unauthenticated"
        )
        expectEqual(
            GoofyPolicy.mainNavigationDecision(
                url: url("https://evilfbcdn.net/photo.jpg"),
                isMainFrame: true,
                shouldPerformDownload: false,
                isAuthenticated: false
            ),
            .cancel,
            "evilfbcdn lookalike cancelled"
        )
        expectEqual(
            GoofyPolicy.mainNavigationDecision(
                url: url("https://fbcdn.net.evil.com/photo.jpg"),
                isMainFrame: true,
                shouldPerformDownload: false,
                isAuthenticated: false
            ),
            .cancel,
            "fbcdn suffix spoof cancelled"
        )
        expectEqual(
            GoofyPolicy.mainNavigationDecision(
                url: url("https://fbsbx.com.evil.com/attachment"),
                isMainFrame: true,
                shouldPerformDownload: false,
                isAuthenticated: false
            ),
            .cancel,
            "fbsbx suffix spoof cancelled"
        )
        expectEqual(
            GoofyPolicy.mainNavigationDecision(
                url: url("https://www.facebook.com/MESSAGES/t/123"),
                isMainFrame: true,
                shouldPerformDownload: false,
                isAuthenticated: true
            ),
            .allow,
            "uppercase /MESSAGES allowed"
        )
        expectEqual(
            GoofyPolicy.mainNavigationDecision(
                url: url("https://www.facebook.com/LOGIN/"),
                isMainFrame: true,
                shouldPerformDownload: false,
                isAuthenticated: false
            ),
            .requireLogin,
            "uppercase /LOGIN/ unauthenticated requires login"
        )
        expectEqual(
            GoofyPolicy.mainNavigationDecision(
                url: url("https://www.facebook.com/LOGIN/"),
                isMainFrame: true,
                shouldPerformDownload: false,
                isAuthenticated: true
            ),
            .requireLogin,
            "uppercase /LOGIN/ authenticated requires login"
        )
        expectEqual(
            GoofyPolicy.mainNavigationDecision(
                url: url("https://www.facebook.com/two_step_verification"),
                isMainFrame: true,
                shouldPerformDownload: false,
                isAuthenticated: false
            ),
            .requireLogin,
            "two_step_verification unauthenticated requires login"
        )
        expectEqual(
            GoofyPolicy.mainNavigationDecision(
                url: url("https://www.facebook.com/two_step_verification"),
                isMainFrame: true,
                shouldPerformDownload: false,
                isAuthenticated: true
            ),
            .requireLogin,
            "two_step_verification authenticated requires login"
        )
        expectEqual(
            GoofyPolicy.mainNavigationDecision(
                url: url("https://www.facebook.com/recover/initiate"),
                isMainFrame: true,
                shouldPerformDownload: false,
                isAuthenticated: false
            ),
            .requireLogin,
            "recover/initiate unauthenticated requires login"
        )
        expectEqual(
            GoofyPolicy.mainNavigationDecision(
                url: url("https://www.facebook.com/recover/initiate"),
                isMainFrame: true,
                shouldPerformDownload: false,
                isAuthenticated: true
            ),
            .requireLogin,
            "recover/initiate authenticated requires login"
        )
        expectEqual(
            GoofyPolicy.mainNavigationDecision(
                url: url("http://www.facebook.com/login"),
                isMainFrame: true,
                shouldPerformDownload: false,
                isAuthenticated: false
            ),
            .cancel,
            "http facebook login cancelled when unauthenticated"
        )
        expectEqual(
            GoofyPolicy.mainNavigationDecision(
                url: url("http://www.facebook.com/login"),
                isMainFrame: true,
                shouldPerformDownload: false,
                isAuthenticated: true
            ),
            .openExternally,
            "http facebook login opens externally when authenticated"
        )
        expectEqual(
            GoofyPolicy.mainNavigationDecision(
                url: url("blob:https://www.facebook.com/sub"),
                isMainFrame: false,
                shouldPerformDownload: false,
                isAuthenticated: true
            ),
            .download,
            "subframe blob still downloads"
        )
        expectEqual(
            GoofyPolicy.mainNavigationDecision(
                url: url("https://scontent.fbcdn.net/x"),
                isMainFrame: false,
                shouldPerformDownload: true,
                isAuthenticated: true
            ),
            .download,
            "subframe shouldPerformDownload still downloads"
        )
        expectEqual(
            GoofyPolicy.mainNavigationDecision(
                url: url("https://example.com/article"),
                isMainFrame: true,
                shouldPerformDownload: false,
                isAuthenticated: false
            ),
            .cancel,
            "unauthenticated external https cancelled"
        )
        expectEqual(
            GoofyPolicy.mainNavigationDecision(
                url: url("https://www.facebook.com/profile.php?id=1"),
                isMainFrame: true,
                shouldPerformDownload: false,
                isAuthenticated: true
            ),
            .openExternally,
            "non-messages facebook profile opens externally when authenticated"
        )
        expectEqual(
            GoofyPolicy.mainNavigationDecision(
                url: url("https://www.facebook.com/profile.php?id=1"),
                isMainFrame: true,
                shouldPerformDownload: false,
                isAuthenticated: false
            ),
            .cancel,
            "non-messages facebook profile cancelled when unauthenticated"
        )
        expectEqual(
            GoofyPolicy.mainNavigationDecision(
                url: url("https://l.facebook.com/l.php?u=https://example.com"),
                isMainFrame: true,
                shouldPerformDownload: false,
                isAuthenticated: true
            ),
            .openExternally,
            "l.facebook.com redirect opens externally when authenticated"
        )
        expectEqual(
            GoofyPolicy.mainNavigationDecision(
                url: url("https://l.facebook.com/l.php?u=https://example.com"),
                isMainFrame: true,
                shouldPerformDownload: false,
                isAuthenticated: false
            ),
            .cancel,
            "l.facebook.com redirect cancelled when unauthenticated"
        )
        expectEqual(
            GoofyPolicy.mainNavigationDecision(
                url: url("mailto:a@b.com"),
                isMainFrame: true,
                shouldPerformDownload: false,
                isAuthenticated: true
            ),
            .openExternally,
            "mailto opens externally when authenticated"
        )
        expectEqual(
            GoofyPolicy.mainNavigationDecision(
                url: url("mailto:a@b.com"),
                isMainFrame: true,
                shouldPerformDownload: false,
                isAuthenticated: false
            ),
            .cancel,
            "mailto cancelled when unauthenticated"
        )
        expectEqual(
            GoofyPolicy.mainNavigationDecision(
                url: url("tel:+15551234567"),
                isMainFrame: true,
                shouldPerformDownload: false,
                isAuthenticated: true
            ),
            .openExternally,
            "tel opens externally when authenticated"
        )
        expectEqual(
            GoofyPolicy.mainNavigationDecision(
                url: url("tel:+15551234567"),
                isMainFrame: true,
                shouldPerformDownload: false,
                isAuthenticated: false
            ),
            .cancel,
            "tel cancelled when unauthenticated"
        )
        expectEqual(
            GoofyPolicy.mainNavigationDecision(
                url: url("about:blank"),
                isMainFrame: true,
                shouldPerformDownload: false,
                isAuthenticated: true
            ),
            .cancel,
            "about:blank cancelled in main frame"
        )
        expectEqual(
            GoofyPolicy.mainNavigationDecision(
                url: url("javascript:alert(1)"),
                isMainFrame: true,
                shouldPerformDownload: false,
                isAuthenticated: true
            ),
            .cancel,
            "javascript cancelled in main frame"
        )
        expectEqual(
            GoofyPolicy.mainNavigationDecision(
                url: url("https://www.facebook.com/"),
                isMainFrame: true,
                shouldPerformDownload: false,
                isAuthenticated: true
            ),
            .openExternally,
            "facebook root opens externally when authenticated"
        )
        expectEqual(
            GoofyPolicy.mainNavigationDecision(
                url: url("https://www.facebook.com/"),
                isMainFrame: true,
                shouldPerformDownload: false,
                isAuthenticated: false
            ),
            .cancel,
            "facebook root cancelled when unauthenticated"
        )
        expectEqual(
            GoofyPolicy.mainNavigationDecision(
                url: url("https://www.facebook.com/messages?ref=bookmarks"),
                isMainFrame: true,
                shouldPerformDownload: false,
                isAuthenticated: true
            ),
            .allow,
            "messages with query string allowed"
        )
        expectEqual(
            GoofyPolicy.mainNavigationDecision(
                url: url("http://www.facebook.com/messages/"),
                isMainFrame: true,
                shouldPerformDownload: false,
                isAuthenticated: true
            ),
            .openExternally,
            "http messages opens externally when authenticated"
        )
        expectEqual(
            GoofyPolicy.mainNavigationDecision(
                url: url("http://www.facebook.com/messages/"),
                isMainFrame: true,
                shouldPerformDownload: false,
                isAuthenticated: false
            ),
            .cancel,
            "http messages cancelled when unauthenticated"
        )
        expectEqual(
            GoofyPolicy.mainNavigationDecision(
                url: url("https://www.facebook.com/messagesettings"),
                isMainFrame: true,
                shouldPerformDownload: false,
                isAuthenticated: true
            ),
            .openExternally,
            "/messagesettings opens externally when authenticated"
        )
        expectEqual(
            GoofyPolicy.mainNavigationDecision(
                url: url("https://www.facebook.com/messagesettings"),
                isMainFrame: true,
                shouldPerformDownload: false,
                isAuthenticated: false
            ),
            .cancel,
            "/messagesettings cancelled when unauthenticated"
        )
        expectEqual(
            GoofyPolicy.mainNavigationDecision(
                url: url("https://www.facebook.com/messages_help"),
                isMainFrame: true,
                shouldPerformDownload: false,
                isAuthenticated: true
            ),
            .openExternally,
            "/messages_help opens externally when authenticated"
        )
        expectEqual(
            GoofyPolicy.mainNavigationDecision(
                url: url("https://www.facebook.com/messages_help"),
                isMainFrame: true,
                shouldPerformDownload: false,
                isAuthenticated: false
            ),
            .cancel,
            "/messages_help cancelled when unauthenticated"
        )

        // loginNavigationDecision
        expectEqual(
            GoofyPolicy.loginNavigationDecision(url: url("https://www.facebook.com/login"), isLinkActivated: false),
            .allow,
            "login facebook https allowed"
        )
        expectEqual(
            GoofyPolicy.loginNavigationDecision(url: url("https://www.messenger.com/login"), isLinkActivated: false),
            .allow,
            "login messenger https allowed"
        )
        expectEqual(
            GoofyPolicy.loginNavigationDecision(url: url("https://accountkit.com/v1.0/basic"), isLinkActivated: false),
            .allow,
            "login accountkit https allowed"
        )
        expectEqual(
            GoofyPolicy.loginNavigationDecision(url: url("https://cdn.fbsbx.com/x"), isLinkActivated: false),
            .allow,
            "login fbsbx https allowed"
        )
        expectEqual(
            GoofyPolicy.loginNavigationDecision(url: url("https://scontent.fbcdn.net/x"), isLinkActivated: false),
            .allow,
            "login fbcdn https allowed"
        )
        expectEqual(
            GoofyPolicy.loginNavigationDecision(url: url("mailto:help@example.com"), isLinkActivated: true),
            .openExternally,
            "login mailto link opens externally"
        )
        expectEqual(
            GoofyPolicy.loginNavigationDecision(url: url("tel:+15551234567"), isLinkActivated: true),
            .openExternally,
            "login tel link opens externally"
        )
        expectEqual(
            GoofyPolicy.loginNavigationDecision(url: url("shortcuts://run-shortcut?name=x"), isLinkActivated: true),
            .cancel,
            "login shortcuts link blocked"
        )
        expectEqual(
            GoofyPolicy.loginNavigationDecision(url: url("blob:https://www.facebook.com/123"), isLinkActivated: false),
            .allow,
            "login blob non-link allowed"
        )
        expectEqual(
            GoofyPolicy.loginNavigationDecision(url: url("data:text/plain,hi"), isLinkActivated: false),
            .allow,
            "login data non-link allowed"
        )
        expectEqual(
            GoofyPolicy.loginNavigationDecision(url: url("javascript:alert(1)"), isLinkActivated: false),
            .cancel,
            "login javascript non-link cancelled"
        )
        expectEqual(
            GoofyPolicy.loginNavigationDecision(url: url("https://www.facebook.com.evil.com/login"), isLinkActivated: true),
            .openExternally,
            "login lookalike link opens externally"
        )
        expectEqual(
            GoofyPolicy.loginNavigationDecision(url: url("file:///etc/passwd"), isLinkActivated: true),
            .cancel,
            "login file link blocked"
        )
        expectEqual(
            GoofyPolicy.loginNavigationDecision(url: url("about:blank"), isLinkActivated: false),
            .allow,
            "login about:blank allowed"
        )
        expectEqual(
            GoofyPolicy.loginNavigationDecision(url: url("http://evil.com"), isLinkActivated: false),
            .cancel,
            "login non-https non-link cancelled"
        )
        expectEqual(
            GoofyPolicy.loginNavigationDecision(url: url("http://www.facebook.com/login"), isLinkActivated: true),
            .openExternally,
            "login http facebook link opens externally"
        )
        expectEqual(
            GoofyPolicy.loginNavigationDecision(url: url("http://www.facebook.com/login"), isLinkActivated: false),
            .cancel,
            "login http facebook non-link cancelled"
        )
        expectEqual(
            GoofyPolicy.loginNavigationDecision(url: url("https://example.com"), isLinkActivated: true),
            .openExternally,
            "login external https link opens externally"
        )
        expectEqual(
            GoofyPolicy.loginNavigationDecision(url: url("smb://evil/share"), isLinkActivated: false),
            .cancel,
            "login smb non-link cancelled"
        )

        // shouldRetryNavigationError
        expectEqual(GoofyPolicy.shouldRetryNavigationError(domain: NSURLErrorDomain, code: NSURLErrorCancelled), false, "cancelled navigation not retried")
        expectEqual(GoofyPolicy.shouldRetryNavigationError(domain: "WebKitErrorDomain", code: 102), false, "policy interruption not retried")
        expectEqual(GoofyPolicy.shouldRetryNavigationError(domain: "WebKitErrorDomain", code: 204), false, "download handoff not retried")
        expectEqual(GoofyPolicy.shouldRetryNavigationError(domain: NSURLErrorDomain, code: NSURLErrorNotConnectedToInternet), true, "offline error retried")
        expectEqual(GoofyPolicy.shouldRetryNavigationError(domain: NSURLErrorDomain, code: NSURLErrorTimedOut), true, "timeout error retried")

        // reloadRetryDelay
        expectEqual(GoofyPolicy.reloadRetryDelay(attempt: -1), nil, "negative retry attempt has no delay")
        expectEqual(GoofyPolicy.reloadRetryDelay(attempt: 0), 3, "retry attempt 0 delay is 3s")
        expectEqual(GoofyPolicy.reloadRetryDelay(attempt: 1), 6, "retry attempt 1 delay is 6s")
        expectEqual(GoofyPolicy.reloadRetryDelay(attempt: 2), 12, "retry attempt 2 delay is 12s")
        expectEqual(GoofyPolicy.reloadRetryDelay(attempt: 3), nil, "retry attempt 3 stops retrying")

        // processRecoveryDelay
        expectEqual(GoofyPolicy.processRecoveryDelay(attempt: -1), nil, "negative process recovery attempt has no delay")
        expectEqual(GoofyPolicy.processRecoveryDelay(attempt: 0), 1, "process recovery attempt 0 delay is 1s")
        expectEqual(GoofyPolicy.processRecoveryDelay(attempt: 1), 3, "process recovery attempt 1 delay is 3s")
        expectEqual(GoofyPolicy.processRecoveryDelay(attempt: 2), 10, "process recovery attempt 2 delay is 10s")
        expectEqual(GoofyPolicy.processRecoveryDelay(attempt: 3), nil, "process recovery attempt 3 stops recovering")

        // shouldReloadOnNetworkRestored
        expectEqual(GoofyPolicy.shouldReloadOnNetworkRestored(wasConnected: false, isConnected: true, hasLoadedURL: true, lastLoadFailed: false), true, "offline->online reloads")
        expectEqual(GoofyPolicy.shouldReloadOnNetworkRestored(wasConnected: true, isConnected: true, hasLoadedURL: false, lastLoadFailed: false), true, "connected with nil url reloads")
        expectEqual(GoofyPolicy.shouldReloadOnNetworkRestored(wasConnected: true, isConnected: true, hasLoadedURL: true, lastLoadFailed: true), true, "connected after failed load reloads")
        expectEqual(GoofyPolicy.shouldReloadOnNetworkRestored(wasConnected: true, isConnected: true, hasLoadedURL: true, lastLoadFailed: false), false, "steady healthy connection does not reload")
        expectEqual(GoofyPolicy.shouldReloadOnNetworkRestored(wasConnected: false, isConnected: false, hasLoadedURL: false, lastLoadFailed: true), false, "still offline does not reload")

        // shouldDeferAutomaticReload
        expectEqual(GoofyPolicy.shouldDeferAutomaticReload(isAppActive: true, isInActiveCall: false), true, "active app defers reload")
        expectEqual(GoofyPolicy.shouldDeferAutomaticReload(isAppActive: false, isInActiveCall: true), true, "background call defers reload")
        expectEqual(GoofyPolicy.shouldDeferAutomaticReload(isAppActive: true, isInActiveCall: true), true, "active call defers reload")
        expectEqual(GoofyPolicy.shouldDeferAutomaticReload(isAppActive: false, isInActiveCall: false), false, "background idle allows reload")

        // shouldReloadCurrentURLInPlace
        expectEqual(GoofyPolicy.shouldReloadCurrentURLInPlace(nil), false, "nil url loads messenger instead")
        expectEqual(GoofyPolicy.shouldReloadCurrentURLInPlace(url("https://www.facebook.com/messages")), true, "/messages reloads in place")
        expectEqual(GoofyPolicy.shouldReloadCurrentURLInPlace(url("https://www.facebook.com/messages/t/42")), true, "/messages/t/42 reloads in place")
        expectEqual(GoofyPolicy.shouldReloadCurrentURLInPlace(url("https://www.facebook.com/messagesettings")), false, "/messagesettings does not reload in place")
        expectEqual(GoofyPolicy.shouldReloadCurrentURLInPlace(url("http://www.facebook.com/messages/")), false, "http messages does not reload in place")
        expectEqual(GoofyPolicy.shouldReloadCurrentURLInPlace(url("https://example.com/messages/")), false, "external host does not reload in place")

        // parseCSSColor
        let darkRGB = GoofyPolicy.parseCSSColor("rgb(28, 28, 29)")
        expectEqual(darkRGB?.isDark, true, "dark rgb classified as dark")
        expectEqual(darkRGB?.red, 28.0 / 255.0, "dark rgb red channel")
        expectEqual(darkRGB?.green, 28.0 / 255.0, "dark rgb green channel")
        expectEqual(darkRGB?.blue, 29.0 / 255.0, "dark rgb blue channel")

        let lightRGB = GoofyPolicy.parseCSSColor("rgba(255, 255, 255, 1)")
        expectEqual(lightRGB?.isDark, false, "white rgba(..., 1) classified as light")
        expectEqual(GoofyPolicy.parseCSSColor("rgba(28, 28, 29, 0.995)")?.isDark, true, "rgba 0.995 accepted as opaque")
        expectEqual(GoofyPolicy.parseCSSColor("rgb(28 28 29)")?.isDark, true, "CSS Color 4 space-separated rgb accepted")
        expectEqual(GoofyPolicy.parseCSSColor("rgb(28 28 29 / 1)")?.isDark, true, "CSS Color 4 slash alpha 1 accepted")
        expectEqual(GoofyPolicy.parseCSSColor("rgb(255 255 255 / 100%)")?.isDark, false, "CSS Color 4 slash 100% accepted")
        expectEqual(GoofyPolicy.parseCSSColor("transparent"), nil, "transparent rejected")
        expectEqual(GoofyPolicy.parseCSSColor("rgba(0, 0, 0, 0)"), nil, "zero-alpha rgba rejected")
        expectEqual(GoofyPolicy.parseCSSColor("rgba(28, 28, 29, 0.5)"), nil, "semi-transparent rgba rejected")
        expectEqual(GoofyPolicy.parseCSSColor("rgb(28 28 29 / 50%)"), nil, "semi-transparent slash percent rejected")
        expectEqual(GoofyPolicy.parseCSSColor("rgb(256, 0, 0)"), nil, "out-of-range >255 rejected")
        expectEqual(GoofyPolicy.parseCSSColor("rgb(-1, 0, 0)"), nil, "negative rgb rejected")
        expectEqual(GoofyPolicy.parseCSSColor("rgb(28, 28)"), nil, "too few components rejected")
        expectEqual(GoofyPolicy.parseCSSColor("rgb(28, 28, 29, 1, 1)"), nil, "too many components rejected")
        expectEqual(GoofyPolicy.parseCSSColor("rgb(28, 28, 29 / 1)"), nil, "mixed comma and slash rejected")
        expectEqual(GoofyPolicy.parseCSSColor("rgb(0x1c, 28, 29)"), nil, "hex component inside rgb rejected")
        expectEqual(GoofyPolicy.parseCSSColor("#1c1c1d"), nil, "hex color rejected")
        expectEqual(GoofyPolicy.parseCSSColor(""), nil, "empty string rejected")
        expectEqual(GoofyPolicy.parseCSSColor("rgb(NaN, 0, 0)"), nil, "NaN component rejected")
        expectEqual(GoofyPolicy.parseCSSColor("rgb(28., 28, 29)"), nil, "trailing dot rejected")

        // trafficLightsHeaderInsetCSS
        expectEqual(GoofyPolicy.trafficLightsHeaderInsetCSS(zoomLevel: 1.0, isFullScreen: false), "38px", "1.0x zoom inset is 38px")
        expectEqual(GoofyPolicy.trafficLightsHeaderInsetCSS(zoomLevel: 0.5, isFullScreen: false), "76px", "0.5x zoom inset is 76px")
        expectEqual(GoofyPolicy.trafficLightsHeaderInsetCSS(zoomLevel: 0.2, isFullScreen: false), "76px", "0.2x zoom clamped to 0.5x -> 76px")
        expectEqual(GoofyPolicy.trafficLightsHeaderInsetCSS(zoomLevel: 1.5, isFullScreen: false), "26px", "1.5x zoom inset rounds up to 26px")
        expectEqual(GoofyPolicy.trafficLightsHeaderInsetCSS(zoomLevel: 2.0, isFullScreen: false), "19px", "2.0x zoom inset is 19px")
        expectEqual(GoofyPolicy.trafficLightsHeaderInsetCSS(zoomLevel: 3.0, isFullScreen: false), "16px", "3.0x zoom inset floors at 16px")
        expectEqual(GoofyPolicy.trafficLightsHeaderInsetCSS(zoomLevel: 5.0, isFullScreen: false), "16px", "5.0x zoom clamped to 3.0x -> 16px")
        expectEqual(GoofyPolicy.trafficLightsHeaderInsetCSS(zoomLevel: 1.0, isFullScreen: true), nil, "fullscreen returns nil inset")

        // normalizedMessagesPath
        expectEqual(GoofyPolicy.normalizedMessagesPath("/messages/t/123"), "/messages/t/123", "thread path unchanged")
        expectEqual(GoofyPolicy.normalizedMessagesPath("/messages/t/123/"), "/messages/t/123", "single trailing slash stripped")
        expectEqual(GoofyPolicy.normalizedMessagesPath("/messages/t/123///"), "/messages/t/123", "multiple trailing slashes stripped")
        expectEqual(GoofyPolicy.normalizedMessagesPath("/messages/e2ee/t/456/?foo=bar#baz"), "/messages/e2ee/t/456", "e2ee path strips slash query fragment")
        expectEqual(GoofyPolicy.normalizedMessagesPath("/messages/e2ee/t/456?foo=bar"), "/messages/e2ee/t/456", "e2ee path strips query")
        expectEqual(GoofyPolicy.normalizedMessagesPath("/messages/t/789#section"), "/messages/t/789", "thread path strips fragment")
        expectEqual(GoofyPolicy.normalizedMessagesPath("https://www.facebook.com/messages/t/123"), "/messages/t/123", "absolute facebook URL normalized")
        expectEqual(GoofyPolicy.normalizedMessagesPath("https://www.facebook.com/messages/t/123/?ref=notif#top"), "/messages/t/123", "absolute facebook URL strips query fragment slash")
        expectEqual(GoofyPolicy.normalizedMessagesPath("HTTPS://WWW.FACEBOOK.COM/MESSAGES/T/AbC123/"), "/messages/t/abc123", "absolute uppercase URL lowercased")
        expectEqual(GoofyPolicy.normalizedMessagesPath("https://m.facebook.com/messages/e2ee/t/999/"), "/messages/e2ee/t/999", "m.facebook.com e2ee URL normalized")
        expectEqual(GoofyPolicy.normalizedMessagesPath("  /messages/t/123/  "), "/messages/t/123", "surrounding whitespace trimmed")
        expectEqual(GoofyPolicy.normalizedMessagesPath(""), nil, "empty path rejected")
        expectEqual(GoofyPolicy.normalizedMessagesPath("   "), nil, "whitespace-only path rejected")
        expectEqual(GoofyPolicy.normalizedMessagesPath("/"), nil, "root path rejected")
        expectEqual(GoofyPolicy.normalizedMessagesPath("/messages"), nil, "/messages without subpath rejected")
        expectEqual(GoofyPolicy.normalizedMessagesPath("/messages/"), nil, "/messages/ with trailing slash rejected")
        expectEqual(GoofyPolicy.normalizedMessagesPath("/messages///"), nil, "/messages/// rejected")
        expectEqual(GoofyPolicy.normalizedMessagesPath("/messages/?foo=bar"), nil, "/messages/?foo=bar rejected")
        expectEqual(GoofyPolicy.normalizedMessagesPath("/marketplace"), nil, "/marketplace rejected")
        expectEqual(GoofyPolicy.normalizedMessagesPath("/messagesettings/123"), nil, "/messagesettings/123 rejected")
        expectEqual(GoofyPolicy.normalizedMessagesPath("messages/t/123"), nil, "relative path without leading slash rejected")
        expectEqual(GoofyPolicy.normalizedMessagesPath("/messages/../settings"), nil, "parent traversal rejected")
        expectEqual(GoofyPolicy.normalizedMessagesPath("/messages/t/.."), nil, "trailing parent traversal rejected")
        expectEqual(GoofyPolicy.normalizedMessagesPath("/messages/./t/123"), nil, "dot segment rejected")
        expectEqual(GoofyPolicy.normalizedMessagesPath("https://example.com/messages/t/123"), nil, "non-facebook https URL rejected")
        expectEqual(GoofyPolicy.normalizedMessagesPath("https://facebook.com.evil.com/messages/t/123"), nil, "lookalike facebook host rejected")
        expectEqual(GoofyPolicy.normalizedMessagesPath("http://www.facebook.com/messages/t/123"), nil, "http facebook URL rejected")
        expectEqual(GoofyPolicy.normalizedMessagesPath("//www.facebook.com/messages/t/123"), nil, "protocol-relative URL rejected")
        expectEqual(GoofyPolicy.normalizedMessagesPath("javascript:/messages/t/123"), nil, "javascript scheme rejected")

        // isSameMessageThread
        expectEqual(
            GoofyPolicy.isSameMessageThread(
                currentURL: url("https://www.facebook.com/messages/t/123"),
                threadKey: "/messages/t/123"
            ),
            true,
            "exact same thread matches"
        )
        expectEqual(
            GoofyPolicy.isSameMessageThread(
                currentURL: url("https://www.facebook.com/messages/t/123/"),
                threadKey: "/messages/t/123"
            ),
            true,
            "currentURL trailing slash matches threadKey without slash"
        )
        expectEqual(
            GoofyPolicy.isSameMessageThread(
                currentURL: url("https://www.facebook.com/messages/t/123"),
                threadKey: "/messages/t/123/"
            ),
            true,
            "currentURL without slash matches threadKey trailing slash"
        )
        expectEqual(
            GoofyPolicy.isSameMessageThread(
                currentURL: url("https://www.facebook.com/messages/t/123/?ref=inbox#bottom"),
                threadKey: "/messages/t/123/?foo=bar#top"
            ),
            true,
            "query params and fragments ignored on both sides"
        )
        expectEqual(
            GoofyPolicy.isSameMessageThread(
                currentURL: url("https://www.facebook.com/messages/e2ee/t/456/?a=1"),
                threadKey: "/messages/e2ee/t/456/"
            ),
            true,
            "e2ee thread matches"
        )
        expectEqual(
            GoofyPolicy.isSameMessageThread(
                currentURL: url("https://www.facebook.com/messages/e2ee/t/456/"),
                threadKey: "/messages/t/456/"
            ),
            false,
            "e2ee thread does not match standard thread"
        )
        expectEqual(
            GoofyPolicy.isSameMessageThread(
                currentURL: url("https://www.facebook.com/messages/t/123/"),
                threadKey: "https://m.facebook.com/messages/t/123?ref=notif"
            ),
            true,
            "absolute facebook threadKey matches"
        )
        expectEqual(
            GoofyPolicy.isSameMessageThread(
                currentURL: url("HTTPS://WWW.FACEBOOK.COM/MESSAGES/T/AbC/"),
                threadKey: "/messages/t/abc"
            ),
            true,
            "case-insensitive URL and threadKey match"
        )
        expectEqual(
            GoofyPolicy.isSameMessageThread(
                currentURL: url("https://www.facebook.com/messages/t/123/"),
                threadKey: "/MESSAGES/T/123/"
            ),
            true,
            "uppercase threadKey matches lowercase URL"
        )
        expectEqual(
            GoofyPolicy.isSameMessageThread(
                currentURL: url("https://www.facebook.com/messages/t/123/"),
                threadKey: "/messages/t/999/"
            ),
            false,
            "different thread IDs do not match"
        )
        expectEqual(
            GoofyPolicy.isSameMessageThread(
                currentURL: url("https://www.facebook.com/messages/"),
                threadKey: "/messages/"
            ),
            false,
            "inbox root /messages/ does not match as a thread"
        )
        expectEqual(
            GoofyPolicy.isSameMessageThread(
                currentURL: url("https://www.facebook.com/messages/t/123/"),
                threadKey: ""
            ),
            false,
            "empty threadKey does not match"
        )
        expectEqual(
            GoofyPolicy.isSameMessageThread(
                currentURL: url("https://www.facebook.com/marketplace"),
                threadKey: "/marketplace"
            ),
            false,
            "non-messages path does not match"
        )
        expectEqual(
            GoofyPolicy.isSameMessageThread(
                currentURL: url("https://example.com/messages/t/123/"),
                threadKey: "/messages/t/123"
            ),
            false,
            "non-facebook currentURL does not match"
        )
        expectEqual(
            GoofyPolicy.isSameMessageThread(
                currentURL: url("https://facebook.com.evil.com/messages/t/123/"),
                threadKey: "/messages/t/123"
            ),
            false,
            "lookalike currentURL does not match"
        )
        expectEqual(
            GoofyPolicy.isSameMessageThread(
                currentURL: url("http://www.facebook.com/messages/t/123/"),
                threadKey: "/messages/t/123"
            ),
            false,
            "http facebook currentURL does not match"
        )
        expectEqual(
            GoofyPolicy.isSameMessageThread(
                currentURL: url("https://www.facebook.com/messages/t/123/"),
                threadKey: "https://example.com/messages/t/123"
            ),
            false,
            "non-facebook absolute threadKey does not match"
        )
        expectEqual(
            GoofyPolicy.isSameMessageThread(currentURL: nil, threadKey: "/messages/t/123"),
            false,
            "nil currentURL does not match"
        )

        // foregroundNotificationPresentation
        expectEqual(
            GoofyPolicy.foregroundNotificationPresentation(
                isAppActive: false, isWindowVisible: true, isWindowMiniaturized: false,
                isCurrentThread: true, showWhenActive: false
            ),
            .bannerAndSound,
            "inactive app always shows notification even for current thread"
        )
        expectEqual(
            GoofyPolicy.foregroundNotificationPresentation(
                isAppActive: false, isWindowVisible: true, isWindowMiniaturized: false,
                isCurrentThread: false, showWhenActive: true
            ),
            .bannerAndSound,
            "inactive app shows notification when showWhenActive is true"
        )
        expectEqual(
            GoofyPolicy.foregroundNotificationPresentation(
                isAppActive: false, isWindowVisible: false, isWindowMiniaturized: true,
                isCurrentThread: false, showWhenActive: false
            ),
            .bannerAndSound,
            "inactive hidden miniaturized window shows notification"
        )
        expectEqual(
            GoofyPolicy.foregroundNotificationPresentation(
                isAppActive: true, isWindowVisible: false, isWindowMiniaturized: false,
                isCurrentThread: true, showWhenActive: false
            ),
            .bannerAndSound,
            "hidden window shows notification even when app active and current thread"
        )
        expectEqual(
            GoofyPolicy.foregroundNotificationPresentation(
                isAppActive: true, isWindowVisible: true, isWindowMiniaturized: true,
                isCurrentThread: true, showWhenActive: false
            ),
            .bannerAndSound,
            "miniaturized window shows notification even when app active and current thread"
        )
        expectEqual(
            GoofyPolicy.foregroundNotificationPresentation(
                isAppActive: true, isWindowVisible: true, isWindowMiniaturized: false,
                isCurrentThread: true, showWhenActive: false
            ),
            .none,
            "active visible current thread suppressed when showWhenActive is false"
        )
        expectEqual(
            GoofyPolicy.foregroundNotificationPresentation(
                isAppActive: true, isWindowVisible: true, isWindowMiniaturized: false,
                isCurrentThread: true, showWhenActive: true
            ),
            .none,
            "active visible current thread suppressed even when showWhenActive is true"
        )
        expectEqual(
            GoofyPolicy.foregroundNotificationPresentation(
                isAppActive: true, isWindowVisible: true, isWindowMiniaturized: false,
                isCurrentThread: false, showWhenActive: false
            ),
            .none,
            "active visible other thread suppressed when showWhenActive is false"
        )
        expectEqual(
            GoofyPolicy.foregroundNotificationPresentation(
                isAppActive: true, isWindowVisible: true, isWindowMiniaturized: false,
                isCurrentThread: false, showWhenActive: true
            ),
            .bannerAndSound,
            "active visible other thread shown when showWhenActive is true"
        )

        // isCallPopupURL
        expectEqual(GoofyPolicy.isCallPopupURL(url("https://www.facebook.com/groupcall")), true, "facebook /groupcall allowed")
        expectEqual(GoofyPolicy.isCallPopupURL(url("https://www.facebook.com/groupcall/")), true, "facebook /groupcall/ allowed")
        expectEqual(GoofyPolicy.isCallPopupURL(url("https://www.facebook.com/groupcall/ROOM:123/?has_video=true")), true, "facebook /groupcall room allowed")
        expectEqual(GoofyPolicy.isCallPopupURL(url("https://www.messenger.com/groupcall/ROOM:456")), true, "messenger /groupcall allowed")
        expectEqual(GoofyPolicy.isCallPopupURL(url("https://www.facebook.com/messages/call")), true, "facebook /messages/call allowed")
        expectEqual(GoofyPolicy.isCallPopupURL(url("https://www.facebook.com/messages/call/123")), true, "facebook /messages/call/123 allowed")
        expectEqual(GoofyPolicy.isCallPopupURL(url("https://www.messenger.com/messages/call/123")), true, "messenger /messages/call/123 allowed")
        expectEqual(GoofyPolicy.isCallPopupURL(url("https://www.facebook.com/call/123")), true, "facebook /call/123 allowed")
        expectEqual(GoofyPolicy.isCallPopupURL(url("https://www.messenger.com/call/123")), true, "messenger /call/123 allowed")
        expectEqual(GoofyPolicy.isCallPopupURL(url("https://www.facebook.com/videochat")), true, "facebook /videochat allowed")
        expectEqual(GoofyPolicy.isCallPopupURL(url("https://www.messenger.com/videochat/room1")), true, "messenger /videochat/room1 allowed")
        expectEqual(GoofyPolicy.isCallPopupURL(url("https://www.facebook.com/rtc")), true, "facebook /rtc allowed")
        expectEqual(GoofyPolicy.isCallPopupURL(url("https://www.messenger.com/rtc/session")), true, "messenger /rtc/session allowed")
        expectEqual(GoofyPolicy.isCallPopupURL(url("HTTPS://WWW.FACEBOOK.COM/GROUPCALL/room")), true, "uppercase facebook /GROUPCALL allowed")
        expectEqual(GoofyPolicy.isCallPopupURL(url("https://www.messenger.com/VideoChat/room")), true, "mixed-case messenger /VideoChat allowed")
        expectEqual(GoofyPolicy.isCallPopupURL(url("https://www.facebook.com/Messages/Call/42")), true, "mixed-case facebook /Messages/Call allowed")
        expectEqual(GoofyPolicy.isCallPopupURL(url("https://www.facebook.com/RTC/123")), true, "uppercase /RTC allowed")
        expectEqual(GoofyPolicy.isCallPopupURL(url("http://www.facebook.com/groupcall/123")), false, "http facebook call rejected")
        expectEqual(GoofyPolicy.isCallPopupURL(url("http://www.messenger.com/call/123")), false, "http messenger call rejected")
        expectEqual(GoofyPolicy.isCallPopupURL(url("https://www.facebook.com/calling-page")), false, "/calling-page rejected")
        expectEqual(GoofyPolicy.isCallPopupURL(url("https://www.facebook.com/calling-help")), false, "/calling-help rejected")
        expectEqual(GoofyPolicy.isCallPopupURL(url("https://www.facebook.com/groupcalls/123")), false, "/groupcalls rejected")
        expectEqual(GoofyPolicy.isCallPopupURL(url("https://www.facebook.com/messages/calling")), false, "/messages/calling rejected")
        expectEqual(GoofyPolicy.isCallPopupURL(url("https://www.messenger.com/videochatting")), false, "/videochatting rejected")
        expectEqual(GoofyPolicy.isCallPopupURL(url("https://www.facebook.com/rtcsession")), false, "/rtcsession rejected")
        expectEqual(GoofyPolicy.isCallPopupURL(url("https://www.facebook.com/messages/")), false, "/messages/ not call popup")
        expectEqual(GoofyPolicy.isCallPopupURL(url("https://www.facebook.com/messages/t/123")), false, "/messages/t/123 not call popup")
        expectEqual(GoofyPolicy.isCallPopupURL(url("https://www.facebook.com/")), false, "facebook root not call popup")
        expectEqual(GoofyPolicy.isCallPopupURL(url("https://example.com/groupcall/123")), false, "external domain call rejected")
        expectEqual(GoofyPolicy.isCallPopupURL(url("https://facebook.com.evil.com/groupcall/123")), false, "facebook suffix spoof rejected")
        expectEqual(GoofyPolicy.isCallPopupURL(url("https://evilfacebook.com/call/123")), false, "facebook prefix spoof rejected")
        expectEqual(GoofyPolicy.isCallPopupURL(url("https://messenger.com.evil.com/videochat/123")), false, "messenger suffix spoof rejected")
        expectEqual(GoofyPolicy.isCallPopupURL(url("https://scontent.fbcdn.net/call/123")), false, "fbcdn not call popup host")
        expectEqual(GoofyPolicy.isCallPopupURL(url("file:///groupcall/123")), false, "file scheme rejected")
        expectEqual(GoofyPolicy.isCallPopupURL(url("about:blank")), false, "about:blank not call popup")

        // callNavigationDecision
        expectEqual(
            GoofyPolicy.callNavigationDecision(url: url("https://example.com/embed"), isMainFrame: false),
            .allow,
            "call subframe external https allowed"
        )
        expectEqual(
            GoofyPolicy.callNavigationDecision(url: url("about:blank"), isMainFrame: false),
            .allow,
            "call subframe about:blank allowed"
        )
        expectEqual(
            GoofyPolicy.callNavigationDecision(url: url("file:///etc/passwd"), isMainFrame: false),
            .allow,
            "call subframe non-main-frame allowed"
        )
        expectEqual(
            GoofyPolicy.callNavigationDecision(url: url("https://www.facebook.com/groupcall/123"), isMainFrame: true),
            .allow,
            "call main frame facebook https allowed"
        )
        expectEqual(
            GoofyPolicy.callNavigationDecision(url: url("https://www.messenger.com/call/123"), isMainFrame: true),
            .allow,
            "call main frame messenger https allowed"
        )
        expectEqual(
            GoofyPolicy.callNavigationDecision(url: url("https://scontent.fbcdn.net/asset.js"), isMainFrame: true),
            .allow,
            "call main frame fbcdn https allowed"
        )
        expectEqual(
            GoofyPolicy.callNavigationDecision(url: url("https://cdn.fbsbx.com/asset"), isMainFrame: true),
            .allow,
            "call main frame fbsbx https allowed"
        )
        expectEqual(
            GoofyPolicy.callNavigationDecision(url: url("about:blank"), isMainFrame: true),
            .allow,
            "call main frame about:blank allowed"
        )
        expectEqual(
            GoofyPolicy.callNavigationDecision(url: url("ABOUT:blank"), isMainFrame: true),
            .allow,
            "call main frame uppercase ABOUT:blank allowed"
        )
        expectEqual(
            GoofyPolicy.callNavigationDecision(url: url("blob:https://www.facebook.com/123"), isMainFrame: true),
            .allow,
            "call main frame blob allowed"
        )
        expectEqual(
            GoofyPolicy.callNavigationDecision(url: url("data:text/plain,hi"), isMainFrame: true),
            .allow,
            "call main frame data allowed"
        )
        expectEqual(
            GoofyPolicy.callNavigationDecision(url: url("https://example.com/article"), isMainFrame: true),
            .openExternally,
            "call main frame external https opens externally"
        )
        expectEqual(
            GoofyPolicy.callNavigationDecision(url: url("https://accountkit.com/v1"), isMainFrame: true),
            .openExternally,
            "call main frame accountkit opens externally"
        )
        expectEqual(
            GoofyPolicy.callNavigationDecision(url: url("https://facebook.com.evil.com/groupcall/1"), isMainFrame: true),
            .openExternally,
            "call main frame spoofed domain opens externally"
        )
        expectEqual(
            GoofyPolicy.callNavigationDecision(url: url("http://www.facebook.com/groupcall/1"), isMainFrame: true),
            .openExternally,
            "call main frame http facebook opens externally"
        )
        expectEqual(
            GoofyPolicy.callNavigationDecision(url: url("mailto:support@example.com"), isMainFrame: true),
            .openExternally,
            "call main frame mailto opens externally"
        )
        expectEqual(
            GoofyPolicy.callNavigationDecision(url: url("tel:+15551234567"), isMainFrame: true),
            .openExternally,
            "call main frame tel opens externally"
        )
        expectEqual(
            GoofyPolicy.callNavigationDecision(url: url("file:///etc/passwd"), isMainFrame: true),
            .cancel,
            "call main frame file cancelled"
        )
        expectEqual(
            GoofyPolicy.callNavigationDecision(url: url("javascript:alert(1)"), isMainFrame: true),
            .cancel,
            "call main frame javascript cancelled"
        )
        expectEqual(
            GoofyPolicy.callNavigationDecision(url: url("smb://server/share"), isMainFrame: true),
            .cancel,
            "call main frame smb cancelled"
        )
        expectEqual(
            GoofyPolicy.callNavigationDecision(url: url("shortcuts://run-shortcut?name=x"), isMainFrame: true),
            .cancel,
            "call main frame shortcuts cancelled"
        )

        // resignActiveReloadGraceDelay & shouldCheckUnsentDraftBeforeReload
        expectEqual(GoofyPolicy.resignActiveReloadGraceDelay, 60.0, "resignActiveReloadGraceDelay is 60s")
        expectEqual(GoofyPolicy.shouldCheckUnsentDraftBeforeReload(reason: "timer"), true, "timer checks unsent draft")
        expectEqual(GoofyPolicy.shouldCheckUnsentDraftBeforeReload(reason: "deferred-background"), true, "deferred-background checks unsent draft")
        expectEqual(GoofyPolicy.shouldCheckUnsentDraftBeforeReload(reason: "manual"), false, "manual bypasses draft check")
        expectEqual(GoofyPolicy.shouldCheckUnsentDraftBeforeReload(reason: "wake"), false, "wake bypasses draft check")
        expectEqual(GoofyPolicy.shouldCheckUnsentDraftBeforeReload(reason: "network-restored"), false, "network-restored bypasses draft check")
        expectEqual(GoofyPolicy.shouldCheckUnsentDraftBeforeReload(reason: "retry-0"), false, "retry-0 bypasses draft check")
        expectEqual(GoofyPolicy.shouldCheckUnsentDraftBeforeReload(reason: "process-terminated-0"), false, "process-terminated-0 bypasses draft check")
        expectEqual(GoofyPolicy.shouldCheckUnsentDraftBeforeReload(reason: ""), false, "empty reason bypasses draft check")

        // shouldRecycleWebViewOnReload
        expectEqual(GoofyPolicy.shouldRecycleWebViewOnReload(reason: "timer"), true, "timer recycles WKWebView")
        expectEqual(GoofyPolicy.shouldRecycleWebViewOnReload(reason: "deferred-background"), true, "deferred-background recycles WKWebView")
        expectEqual(GoofyPolicy.shouldRecycleWebViewOnReload(reason: "memory-pressure"), true, "memory-pressure recycles WKWebView")
        expectEqual(GoofyPolicy.shouldCheckUnsentDraftBeforeReload(reason: "memory-pressure"), true, "memory-pressure checks unsent draft")
        expectEqual(GoofyPolicy.shouldRecycleWebViewOnReload(reason: "manual"), false, "manual reload stays in place")
        expectEqual(GoofyPolicy.shouldRecycleWebViewOnReload(reason: "wake"), false, "wake reload stays in place")
        expectEqual(GoofyPolicy.shouldRecycleWebViewOnReload(reason: "network-restored"), false, "network-restored stays in place")
        expectEqual(GoofyPolicy.shouldRecycleWebViewOnReload(reason: "retry-0"), false, "retry stays in place")
        expectEqual(GoofyPolicy.shouldRecycleWebViewOnReload(reason: "process-terminated-0"), false, "process recovery stays in place")

        // shouldRecycleOnMemoryPressure
        expectEqual(
            GoofyPolicy.shouldRecycleOnMemoryPressure(
                isAppActive: false, isInActiveCall: false, isLoginActive: false, secondsSinceLastRecycle: nil),
            true,
            "inactive idle app with no prior recycle recycles on memory pressure"
        )
        expectEqual(
            GoofyPolicy.shouldRecycleOnMemoryPressure(
                isAppActive: false, isInActiveCall: false, isLoginActive: false, secondsSinceLastRecycle: 1799),
            false,
            "memory pressure recycle respects 30-minute cooldown"
        )
        expectEqual(
            GoofyPolicy.shouldRecycleOnMemoryPressure(
                isAppActive: false, isInActiveCall: false, isLoginActive: false, secondsSinceLastRecycle: 1800),
            true,
            "memory pressure recycle allowed once 30-minute cooldown elapses"
        )
        expectEqual(
            GoofyPolicy.shouldRecycleOnMemoryPressure(
                isAppActive: true, isInActiveCall: false, isLoginActive: false, secondsSinceLastRecycle: nil),
            false,
            "active app does not recycle on memory pressure"
        )
        expectEqual(
            GoofyPolicy.shouldRecycleOnMemoryPressure(
                isAppActive: false, isInActiveCall: true, isLoginActive: false, secondsSinceLastRecycle: nil),
            false,
            "active call does not recycle on memory pressure"
        )
        expectEqual(
            GoofyPolicy.shouldRecycleOnMemoryPressure(
                isAppActive: false, isInActiveCall: false, isLoginActive: true, secondsSinceLastRecycle: nil),
            false,
            "active login does not recycle on memory pressure"
        )

        // shouldSuspendMediaPlaybackOnHide
        expectEqual(GoofyPolicy.shouldSuspendMediaPlaybackOnHide(isInActiveCall: false), true, "hiding window suspends idle media playback")
        expectEqual(GoofyPolicy.shouldSuspendMediaPlaybackOnHide(isInActiveCall: true), false, "hiding window keeps active call media running")

        // parseSemanticVersion & SemanticVersion ordering
        expectEqual(
            GoofyPolicy.parseSemanticVersion("4.0.156"),
            GoofyPolicy.SemanticVersion(major: 4, minor: 0, patch: 156),
            "parse 3-part version"
        )
        expectEqual(
            GoofyPolicy.parseSemanticVersion("v4.0.157"),
            GoofyPolicy.SemanticVersion(major: 4, minor: 0, patch: 157),
            "parse leading lowercase v"
        )
        expectEqual(
            GoofyPolicy.parseSemanticVersion("V4.1"),
            GoofyPolicy.SemanticVersion(major: 4, minor: 1, patch: 0),
            "parse 2-part version with leading V"
        )
        expectEqual(GoofyPolicy.parseSemanticVersion("4.0.157-beta.1"), nil, "prerelease suffix rejected")
        expectEqual(GoofyPolicy.parseSemanticVersion("4.0.157+build1"), nil, "build metadata rejected")
        expectEqual(GoofyPolicy.parseSemanticVersion("4"), nil, "single number rejected")
        expectEqual(GoofyPolicy.parseSemanticVersion("4.0.1.2"), nil, "4-part version rejected")
        expectEqual(GoofyPolicy.parseSemanticVersion("4.0.abc"), nil, "non-numeric patch rejected")
        expectEqual(GoofyPolicy.parseSemanticVersion(""), nil, "empty version rejected")
        expectEqual(
            GoofyPolicy.SemanticVersion(major: 4, minor: 0, patch: 99)
                < GoofyPolicy.SemanticVersion(major: 4, minor: 0, patch: 100),
            true,
            "numeric patch ordering 99 < 100"
        )
        expectEqual(
            GoofyPolicy.SemanticVersion(major: 4, minor: 0, patch: 999)
                < GoofyPolicy.SemanticVersion(major: 4, minor: 1, patch: 0),
            true,
            "minor bump beats higher patch"
        )
        expectEqual(
            GoofyPolicy.SemanticVersion(major: 4, minor: 9, patch: 9)
                < GoofyPolicy.SemanticVersion(major: 5, minor: 0, patch: 0),
            true,
            "major bump beats higher minor"
        )

        // parseGitHubReleases & selectUpdateAsset
        let sampleJSON = Data(
            """
            [
              {
                "tag_name": "4.0.159",
                "draft": true,
                "prerelease": false,
                "assets": [
                  {"name": "Goofy-4.0.159.zip", "browser_download_url": "https://github.com/DrEVILish/goofy/releases/download/4.0.159/Goofy-4.0.159.zip"}
                ]
              },
              {
                "tag_name": "4.0.158",
                "draft": false,
                "prerelease": true,
                "assets": [
                  {"name": "Goofy-4.0.158.zip", "browser_download_url": "https://github.com/DrEVILish/goofy/releases/download/4.0.158/Goofy-4.0.158.zip"}
                ]
              },
              {
                "tag_name": "4.0.157",
                "draft": false,
                "prerelease": false,
                "assets": [
                  {"name": "Goofy-4.0.157.dmg", "browser_download_url": "https://github.com/DrEVILish/goofy/releases/download/4.0.157/Goofy-4.0.157.dmg"},
                  {"name": "Goofy-4.0.157.zip", "browser_download_url": "https://evil.example.com/Goofy-4.0.157.zip"},
                  {"name": "Goofy-4.0.157.zip", "browser_download_url": "https://objects.githubusercontent.com/Goofy-4.0.157.zip"}
                ]
              },
              {
                "tag_name": "v4.0.156",
                "draft": false,
                "prerelease": false,
                "assets": [
                  {"name": "Goofy-4.0.156.zip", "browser_download_url": "https://github.com/DrEVILish/goofy/releases/download/4.0.156/Goofy-4.0.156.zip"}
                ]
              }
            ]
            """.utf8
        )
        let parsedReleases = (try? GoofyPolicy.parseGitHubReleases(from: sampleJSON)) ?? []
        expectEqual(parsedReleases.count, 4, "parsed 4 releases from GitHub JSON")

        let current156 = GoofyPolicy.SemanticVersion(major: 4, minor: 0, patch: 156)
        let selected = GoofyPolicy.selectUpdateAsset(
            from: parsedReleases, currentVersion: current156, releasePrefix: "Goofy")
        expectEqual(selected?.release.tagName, "4.0.157", "selects newest non-draft non-prerelease version")
        expectEqual(
            selected?.asset.downloadURL.absoluteString,
            "https://objects.githubusercontent.com/Goofy-4.0.157.zip",
            "skips dmg and non-GitHub spoofed asset URLs"
        )

        let current157 = GoofyPolicy.SemanticVersion(major: 4, minor: 0, patch: 157)
        let alreadyUpToDate = GoofyPolicy.selectUpdateAsset(
            from: parsedReleases, currentVersion: current157, releasePrefix: "Goofy")
        expectEqual(alreadyUpToDate == nil, true, "returns nil when already on latest stable version")

        let wrongPrefix = GoofyPolicy.selectUpdateAsset(
            from: parsedReleases, currentVersion: current156, releasePrefix: "OtherApp")
        expectEqual(wrongPrefix == nil, true, "returns nil when no asset matches releasePrefix")

        let httpRelease = GoofyPolicy.GitHubRelease(
            tagName: "4.0.200",
            version: GoofyPolicy.SemanticVersion(major: 4, minor: 0, patch: 200),
            isDraft: false,
            isPrerelease: false,
            assets: [
                GoofyPolicy.ReleaseAsset(
                    name: "Goofy-4.0.200.zip",
                    downloadURL: url("http://github.com/DrEVILish/goofy/releases/download/4.0.200/Goofy-4.0.200.zip")
                )
            ]
        )
        expectEqual(
            GoofyPolicy.selectUpdateAsset(
                from: [httpRelease], currentVersion: current156, releasePrefix: "Goofy") == nil,
            true,
            "rejects non-HTTPS download URLs"
        )

        print("GoofyPolicyTests: \(passed) passed, \(failed) failed")
        if failed > 0 {
            exit(1)
        }
    }
}
