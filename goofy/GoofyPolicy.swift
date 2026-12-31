//
//  GoofyPolicy.swift
//  goofy
//
//  Pure Foundation URL, host, cookie, and navigation policy helpers.
//

import Foundation

enum GoofyPolicy {
    enum MainNavigationDecision: Equatable {
        case allow
        case download
        case openExternally
        case requireLogin
        case cancel
    }

    enum LoginNavigationDecision: Equatable {
        case allow
        case openExternally
        case cancel
    }

    struct CSSColor: Equatable, Sendable {
        let red: Double
        let green: Double
        let blue: Double
        let isDark: Bool

        nonisolated init(red: Double, green: Double, blue: Double) {
            self.red = red
            self.green = green
            self.blue = blue
            self.isDark = (0.2126 * red + 0.7152 * green + 0.0722 * blue) < 0.5
        }
    }

    nonisolated private static func parseCSSNumber(_ token: String) -> Double? {
        guard !token.isEmpty else { return nil }
        var seenDot = false
        var sawDigit = false
        var endsWithDot = false
        for scalar in token.unicodeScalars {
            if scalar.value >= 48 && scalar.value <= 57 {
                sawDigit = true
                endsWithDot = false
            } else if scalar == "." && !seenDot {
                seenDot = true
                endsWithDot = true
            } else {
                return nil
            }
        }
        guard sawDigit, !endsWithDot, let value = Double(token), value.isFinite else {
            return nil
        }
        return value
    }

    nonisolated static func parseCSSColor(_ value: String) -> CSSColor? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let inner: String
        if trimmed.hasPrefix("rgb(") && trimmed.hasSuffix(")") {
            inner = String(trimmed.dropFirst(4).dropLast())
        } else if trimmed.hasPrefix("rgba(") && trimmed.hasSuffix(")") {
            inner = String(trimmed.dropFirst(5).dropLast())
        } else {
            return nil
        }

        let slashParts = inner.split(separator: "/", omittingEmptySubsequences: false)
        guard slashParts.count == 1 || slashParts.count == 2 else {
            return nil
        }

        let rgbTokens: [String]
        let alphaToken: String?

        if slashParts.count == 2 {
            rgbTokens = slashParts[0]
                .split(whereSeparator: { $0.isWhitespace })
                .map(String.init)
            guard rgbTokens.count == 3 else { return nil }
            let alphaTrimmed = slashParts[1].trimmingCharacters(in: .whitespacesAndNewlines)
            guard !alphaTrimmed.isEmpty else { return nil }
            alphaToken = alphaTrimmed
        } else if inner.contains(",") {
            let commaParts = inner
                .split(separator: ",", omittingEmptySubsequences: false)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            guard commaParts.count == 3 || commaParts.count == 4 else { return nil }
            rgbTokens = Array(commaParts.prefix(3))
            alphaToken = commaParts.count == 4 ? commaParts[3] : nil
        } else {
            rgbTokens = inner
                .split(whereSeparator: { $0.isWhitespace })
                .map(String.init)
            guard rgbTokens.count == 3 else { return nil }
            alphaToken = nil
        }

        guard let r = parseCSSNumber(rgbTokens[0]), (0...255).contains(r),
            let g = parseCSSNumber(rgbTokens[1]), (0...255).contains(g),
            let b = parseCSSNumber(rgbTokens[2]), (0...255).contains(b)
        else {
            return nil
        }

        if let alphaToken {
            let alpha: Double?
            if alphaToken.hasSuffix("%") {
                alpha = parseCSSNumber(String(alphaToken.dropLast())).map { $0 / 100.0 }
            } else {
                alpha = parseCSSNumber(alphaToken)
            }
            guard let alpha, alpha.isFinite, alpha >= 0.99, alpha <= 1.0 else {
                return nil
            }
        }

        return CSSColor(red: r / 255.0, green: g / 255.0, blue: b / 255.0)
    }

    nonisolated static let mediaCaptureDomains = ["facebook.com", "messenger.com"]
    nonisolated static let loginDomains = [
        "facebook.com", "messenger.com", "fbcdn.net", "fbsbx.com", "accountkit.com",
    ]
    nonisolated static let loginAuthPaths = [
        "/login", "/checkpoint", "/two_step_verification", "/recover",
        "/cookie/consent", "/dialog", "/v2/dialog", "/auth",
    ]
    nonisolated static let mainAuthRedirectPaths = [
        "/login", "/checkpoint", "/two_step_verification", "/recover",
    ]
    nonisolated static let callDomains = [
        "facebook.com", "messenger.com", "fbcdn.net", "fbsbx.com",
    ]
    nonisolated static let callPaths = [
        "/groupcall", "/messages/call", "/call", "/videochat", "/rtc",
    ]
    nonisolated static let externalSchemes: Set<String> = ["http", "https", "mailto", "tel"]

    nonisolated static func hostMatches(_ host: String?, domains: [String]) -> Bool {
        guard let rawHost = host?.lowercased(), !rawHost.isEmpty, !rawHost.hasPrefix(".") else {
            return false
        }
        return domains.contains { domain in
            rawHost == domain || rawHost.hasSuffix(".\(domain)")
        }
    }

    nonisolated static func isHTTPS(_ url: URL) -> Bool {
        url.scheme?.lowercased() == "https"
    }

    nonisolated static func isAllowedExternalURL(_ url: URL) -> Bool {
        url.scheme.map { externalSchemes.contains($0.lowercased()) } ?? false
    }

    nonisolated static func isFacebookAuthCookie(domain: String, name: String) -> Bool {
        guard name == "c_user" else { return false }
        let normalized = domain.hasPrefix(".") ? String(domain.dropFirst()) : domain
        return hostMatches(normalized, domains: ["facebook.com"])
    }

    nonisolated static func isDataRecordDomainMatch(_ displayName: String) -> Bool {
        hostMatches(displayName, domains: ["facebook.com", "messenger.com"])
    }

    nonisolated static func isAllowedMediaCaptureOrigin(protocol scheme: String, host: String) -> Bool {
        scheme.lowercased() == "https" && hostMatches(host, domains: mediaCaptureDomains)
    }

    nonisolated static func isFacebookAuthPath(_ path: String, paths: [String]) -> Bool {
        let lower = path.lowercased()
        return paths.contains { lower.hasPrefix($0) }
    }

    nonisolated static func isLoginAuthPage(_ url: URL) -> Bool {
        isHTTPS(url)
            && hostMatches(url.host, domains: ["facebook.com"])
            && isFacebookAuthPath(url.path, paths: loginAuthPaths)
    }

    nonisolated static func isLoginCompletionHost(_ url: URL) -> Bool {
        isHTTPS(url) && hostMatches(url.host, domains: ["facebook.com", "messenger.com"])
    }

    nonisolated static func isLoginPopupAllowed(_ url: URL) -> Bool {
        isHTTPS(url) && hostMatches(url.host, domains: loginDomains)
    }

    nonisolated static func isCallPopupURL(_ url: URL) -> Bool {
        guard isHTTPS(url), hostMatches(url.host, domains: ["facebook.com", "messenger.com"]) else {
            return false
        }
        let path = url.path.lowercased()
        return callPaths.contains { callPath in
            path == callPath || path.hasPrefix("\(callPath)/")
        }
    }

    nonisolated static func mainNavigationDecision(
        url: URL,
        isMainFrame: Bool,
        shouldPerformDownload: Bool,
        isAuthenticated: Bool
    ) -> MainNavigationDecision {
        if url.scheme?.lowercased() == "blob" || shouldPerformDownload {
            return .download
        }

        if !isMainFrame {
            return .allow
        }

        if isHTTPS(url) {
            let path = url.path.lowercased()
            let isMessagesPath = path == "/messages" || path.hasPrefix("/messages/")
            if (hostMatches(url.host, domains: ["facebook.com"]) && isMessagesPath)
                || hostMatches(url.host, domains: ["fbsbx.com", "fbcdn.net"])
            {
                return .allow
            }

            if hostMatches(url.host, domains: ["facebook.com"])
                && isFacebookAuthPath(url.path, paths: mainAuthRedirectPaths)
            {
                return .requireLogin
            }
        }

        if !isAuthenticated {
            return .cancel
        }

        if isAllowedExternalURL(url) {
            return .openExternally
        }

        return .cancel
    }

    nonisolated static func loginNavigationDecision(
        url: URL,
        isLinkActivated: Bool
    ) -> LoginNavigationDecision {
        if isHTTPS(url) && hostMatches(url.host, domains: loginDomains) {
            return .allow
        }

        if isLinkActivated {
            return isAllowedExternalURL(url) ? .openExternally : .cancel
        }

        if let scheme = url.scheme?.lowercased(),
            ["https", "about", "blob", "data"].contains(scheme)
        {
            return .allow
        }

        return .cancel
    }

    nonisolated static func callNavigationDecision(
        url: URL,
        isMainFrame: Bool
    ) -> LoginNavigationDecision {
        if !isMainFrame {
            return .allow
        }

        if isHTTPS(url) && hostMatches(url.host, domains: callDomains) {
            return .allow
        }

        if let scheme = url.scheme?.lowercased(),
            ["about", "blob", "data"].contains(scheme)
        {
            return .allow
        }

        if isAllowedExternalURL(url) {
            return .openExternally
        }

        return .cancel
    }

    nonisolated static func shouldRetryNavigationError(domain: String, code: Int) -> Bool {
        if domain == NSURLErrorDomain && code == NSURLErrorCancelled {
            return false
        }
        if domain == "WebKitErrorDomain" && (code == 102 || code == 204) {
            return false
        }
        return true
    }

    nonisolated static func reloadRetryDelay(attempt: Int) -> TimeInterval? {
        let delays: [TimeInterval] = [3, 6, 12]
        guard attempt >= 0 && attempt < delays.count else {
            return nil
        }
        return delays[attempt]
    }

    nonisolated static func processRecoveryDelay(attempt: Int) -> TimeInterval? {
        let delays: [TimeInterval] = [1, 3, 10]
        guard attempt >= 0 && attempt < delays.count else {
            return nil
        }
        return delays[attempt]
    }

    nonisolated static func shouldReloadOnNetworkRestored(
        wasConnected: Bool,
        isConnected: Bool,
        hasLoadedURL: Bool,
        lastLoadFailed: Bool
    ) -> Bool {
        isConnected && (!wasConnected || !hasLoadedURL || lastLoadFailed)
    }

    nonisolated static func shouldDeferAutomaticReload(
        isAppActive: Bool,
        isInActiveCall: Bool
    ) -> Bool {
        isAppActive || isInActiveCall
    }

    nonisolated static let resignActiveReloadGraceDelay: TimeInterval = 60.0
    nonisolated static let memoryPressureRecycleCooldown: TimeInterval = 30 * 60

    nonisolated static func shouldCheckUnsentDraftBeforeReload(reason: String) -> Bool {
        reason == "timer" || reason == "deferred-background" || reason == "memory-pressure"
    }

    nonisolated static func shouldRecycleWebViewOnReload(reason: String) -> Bool {
        reason == "timer" || reason == "deferred-background" || reason == "memory-pressure"
    }

    nonisolated static func shouldRecycleOnMemoryPressure(
        isAppActive: Bool,
        isInActiveCall: Bool,
        isLoginActive: Bool,
        secondsSinceLastRecycle: TimeInterval?
    ) -> Bool {
        guard !isAppActive && !isInActiveCall && !isLoginActive else {
            return false
        }
        if let elapsed = secondsSinceLastRecycle, elapsed < memoryPressureRecycleCooldown {
            return false
        }
        return true
    }

    nonisolated static func shouldSuspendMediaPlaybackOnHide(isInActiveCall: Bool) -> Bool {
        !isInActiveCall
    }

    nonisolated struct SemanticVersion: Equatable, Comparable, Sendable {
        let major: Int
        let minor: Int
        let patch: Int

        init(major: Int, minor: Int, patch: Int) {
            self.major = major
            self.minor = minor
            self.patch = patch
        }

        static func < (lhs: SemanticVersion, rhs: SemanticVersion) -> Bool {
            if lhs.major != rhs.major { return lhs.major < rhs.major }
            if lhs.minor != rhs.minor { return lhs.minor < rhs.minor }
            return lhs.patch < rhs.patch
        }
    }

    nonisolated struct ReleaseAsset: Equatable, Sendable {
        let name: String
        let downloadURL: URL

        init(name: String, downloadURL: URL) {
            self.name = name
            self.downloadURL = downloadURL
        }
    }

    nonisolated struct GitHubRelease: Equatable, Sendable {
        let tagName: String
        let version: SemanticVersion
        let isDraft: Bool
        let isPrerelease: Bool
        let assets: [ReleaseAsset]

        init(
            tagName: String,
            version: SemanticVersion,
            isDraft: Bool,
            isPrerelease: Bool,
            assets: [ReleaseAsset]
        ) {
            self.tagName = tagName
            self.version = version
            self.isDraft = isDraft
            self.isPrerelease = isPrerelease
            self.assets = assets
        }
    }

    nonisolated static func parseSemanticVersion(_ raw: String) -> SemanticVersion? {
        var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("v") || trimmed.hasPrefix("V") {
            trimmed.removeFirst()
        }
        guard !trimmed.isEmpty, !trimmed.contains("-"), !trimmed.contains("+") else {
            return nil
        }
        let parts = trimmed.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 2 || parts.count == 3 else { return nil }
        var nums: [Int] = []
        for part in parts {
            guard !part.isEmpty,
                part.unicodeScalars.allSatisfy({ $0.value >= 48 && $0.value <= 57 }),
                let value = Int(part)
            else {
                return nil
            }
            nums.append(value)
        }
        return SemanticVersion(
            major: nums[0],
            minor: nums[1],
            patch: nums.count == 3 ? nums[2] : 0
        )
    }

    nonisolated static func parseGitHubReleases(from data: Data) throws -> [GitHubRelease] {
        guard let rawList = try JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            return []
        }
        var releases: [GitHubRelease] = []
        for item in rawList {
            guard let tagName = item["tag_name"] as? String,
                let version = parseSemanticVersion(tagName)
            else {
                continue
            }
            let isDraft = item["draft"] as? Bool ?? false
            let isPrerelease = item["prerelease"] as? Bool ?? false
            let rawAssets = item["assets"] as? [[String: Any]] ?? []
            var assets: [ReleaseAsset] = []
            for rawAsset in rawAssets {
                if let name = rawAsset["name"] as? String,
                    let urlString = rawAsset["browser_download_url"] as? String,
                    let url = URL(string: urlString)
                {
                    assets.append(ReleaseAsset(name: name, downloadURL: url))
                }
            }
            releases.append(
                GitHubRelease(
                    tagName: tagName,
                    version: version,
                    isDraft: isDraft,
                    isPrerelease: isPrerelease,
                    assets: assets
                ))
        }
        return releases
    }

    nonisolated static func selectUpdateAsset(
        from releases: [GitHubRelease],
        currentVersion: SemanticVersion,
        releasePrefix: String
    ) -> (release: GitHubRelease, asset: ReleaseAsset)? {
        let lowerPrefix = releasePrefix.lowercased()
        let eligible = releases
            .filter { !$0.isDraft && !$0.isPrerelease && $0.version > currentVersion }
            .sorted { $0.version > $1.version }

        for release in eligible {
            if let asset = release.assets.first(where: { asset in
                let lowerName = asset.name.lowercased()
                return lowerName.hasPrefix(lowerPrefix)
                    && lowerName.hasSuffix(".zip")
                    && isHTTPS(asset.downloadURL)
                    && hostMatches(
                        asset.downloadURL.host, domains: ["github.com", "githubusercontent.com"])
            }) {
                return (release, asset)
            }
        }
        return nil
    }

    nonisolated static func shouldReloadCurrentURLInPlace(_ url: URL?) -> Bool {
        guard let url, isHTTPS(url), hostMatches(url.host, domains: ["facebook.com"]) else {
            return false
        }
        let path = url.path.lowercased()
        return path == "/messages" || path.hasPrefix("/messages/")
    }

    nonisolated static let verticalTrafficLightsWidth: Double = 38.0

    nonisolated static func trafficLightsHeaderInsetCSS(zoomLevel: Double, isFullScreen: Bool)
        -> String?
    {
        guard !isFullScreen else { return nil }
        let clampedZoom = min(max(zoomLevel, 0.5), 3.0)
        let px = max(16.0, ceil(verticalTrafficLightsWidth / clampedZoom))
        return "\(Int(px))px"
    }

    enum NotificationPresentation: Equatable, Sendable {
        case bannerAndSound
        case none
    }

    nonisolated static func normalizedMessagesPath(_ rawPath: String) -> String? {
        let trimmed = rawPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let extractedPath: String
        if let components = URLComponents(string: trimmed) {
            if let scheme = components.scheme {
                guard scheme.lowercased() == "https",
                    hostMatches(components.host, domains: ["facebook.com"])
                else {
                    return nil
                }
            } else if components.host != nil {
                return nil
            }
            extractedPath = components.path
        } else {
            guard trimmed.hasPrefix("/"), !trimmed.hasPrefix("//") else { return nil }
            let withoutFragment = trimmed.split(
                separator: "#", maxSplits: 1, omittingEmptySubsequences: false)[0]
            let withoutQuery = withoutFragment.split(
                separator: "?", maxSplits: 1, omittingEmptySubsequences: false)[0]
            extractedPath = String(withoutQuery)
        }

        var normalized = extractedPath.lowercased()
        while normalized.count > 1 && normalized.hasSuffix("/") {
            normalized.removeLast()
        }

        guard normalized.hasPrefix("/messages/") else {
            return nil
        }

        let segments = normalized.split(separator: "/")
        if segments.contains(".") || segments.contains("..") {
            return nil
        }

        return normalized
    }

    nonisolated static func isSameMessageThread(currentURL: URL?, threadKey: String) -> Bool {
        guard let currentURL,
            isHTTPS(currentURL),
            hostMatches(currentURL.host, domains: ["facebook.com"]),
            let currentPath = normalizedMessagesPath(currentURL.absoluteString),
            let threadPath = normalizedMessagesPath(threadKey)
        else {
            return false
        }
        return currentPath == threadPath
    }

    nonisolated static func foregroundNotificationPresentation(
        isAppActive: Bool,
        isWindowVisible: Bool,
        isWindowMiniaturized: Bool,
        isCurrentThread: Bool,
        showWhenActive: Bool
    ) -> NotificationPresentation {
        if !isAppActive || !isWindowVisible || isWindowMiniaturized {
            return .bannerAndSound
        }
        if isCurrentThread {
            return .none
        }
        return showWhenActive ? .bannerAndSound : .none
    }
}
