//
//  GitHubUpdater.swift
//  goofy
//
//  Lightweight native GitHub Releases updater using URLSession, /usr/bin/unzip,
//  and Security.framework code-signature validation (zero third-party packages).
//

import Cocoa
import Foundation
import os
import Security

final class GitHubUpdater {
    enum CheckResult {
        case updateReady(version: String, bundleURL: URL)
        case upToDate
        case failed(Error)
    }

    enum UpdateError: LocalizedError {
        case invalidURL
        case httpError(Int)
        case missingAppBundle
        case bundleIdentifierMismatch
        case signatureVerificationFailed(OSStatus)
        case unzipFailed(Int32)

        var errorDescription: String? {
            switch self {
            case .invalidURL:
                return "Invalid update URL."
            case .httpError(let code):
                return "GitHub Releases returned HTTP \(code)."
            case .missingAppBundle:
                return "Downloaded archive did not contain a valid Goofy.app bundle."
            case .bundleIdentifierMismatch:
                return "Downloaded update bundle identifier does not match Goofy."
            case .signatureVerificationFailed(let status):
                return "Update failed code signature verification (status \(status))."
            case .unzipFailed(let status):
                return "Failed to extract update archive (unzip exited \(status))."
            }
        }
    }

    private let owner: String
    private let repo: String
    private let releasePrefix: String
    private var isChecking = false
    nonisolated(unsafe) private var stagedTempDirectory: URL?

    init(owner: String, repo: String, releasePrefix: String) {
        self.owner = owner
        self.repo = repo
        self.releasePrefix = releasePrefix
    }

    deinit {
        if let dir = stagedTempDirectory {
            try? FileManager.default.removeItem(at: dir)
        }
    }

    func check(onResult: @escaping (CheckResult) -> Void) {
        guard !isChecking else { return }
        guard
            let currentVersionString = Bundle.main.infoDictionary?["CFBundleShortVersionString"]
                as? String,
            let currentVersion = GoofyPolicy.parseSemanticVersion(currentVersionString),
            let apiURL = URL(
                string: "https://api.github.com/repos/\(owner)/\(repo)/releases?per_page=10")
        else {
            onResult(.failed(UpdateError.invalidURL))
            return
        }

        isChecking = true
        let expectedBundleID = Bundle.main.bundleIdentifier
        let referenceAppURL = Bundle.main.bundleURL
        let prefix = releasePrefix

        var request = URLRequest(url: apiURL)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.timeoutInterval = 20
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("Goofy/\(currentVersionString)", forHTTPHeaderField: "User-Agent")

        WebViewHelpers.logger.info("[Updater] Checking GitHub releases for updates")

        URLSession.shared.dataTask(with: request) { [weak self] data, response, error in
            if let error {
                DispatchQueue.main.async {
                    self?.isChecking = false
                    onResult(.failed(error))
                }
                return
            }

            if let http = response as? HTTPURLResponse {
                if http.statusCode == 404 {
                    DispatchQueue.main.async {
                        self?.isChecking = false
                        onResult(.upToDate)
                    }
                    return
                }
                guard (200...299).contains(http.statusCode) else {
                    DispatchQueue.main.async {
                        self?.isChecking = false
                        onResult(.failed(UpdateError.httpError(http.statusCode)))
                    }
                    return
                }
            }

            guard let data else {
                DispatchQueue.main.async {
                    self?.isChecking = false
                    onResult(.upToDate)
                }
                return
            }

            do {
                let releases = try GoofyPolicy.parseGitHubReleases(from: data)
                guard
                    let match = GoofyPolicy.selectUpdateAsset(
                        from: releases,
                        currentVersion: currentVersion,
                        releasePrefix: prefix
                    )
                else {
                    DispatchQueue.main.async {
                        self?.isChecking = false
                        onResult(.upToDate)
                    }
                    return
                }

                WebViewHelpers.logger.info(
                    "[Updater] Downloading update \(match.release.tagName, privacy: .public)")

                Self.downloadAndStage(
                    assetURL: match.asset.downloadURL,
                    expectedBundleID: expectedBundleID,
                    referenceAppURL: referenceAppURL
                ) { stageResult in
                    DispatchQueue.main.async {
                        guard let self else {
                            if case .success(let staged) = stageResult {
                                try? FileManager.default.removeItem(at: staged.tempDir)
                            }
                            return
                        }
                        self.isChecking = false
                        switch stageResult {
                        case .success(let staged):
                            if let oldDir = self.stagedTempDirectory {
                                try? FileManager.default.removeItem(at: oldDir)
                            }
                            self.stagedTempDirectory = staged.tempDir
                            onResult(
                                .updateReady(
                                    version: match.release.tagName, bundleURL: staged.appURL))
                        case .failure(let stageError):
                            onResult(.failed(stageError))
                        }
                    }
                }
            } catch {
                DispatchQueue.main.async {
                    self?.isChecking = false
                    onResult(.failed(error))
                }
            }
        }.resume()
    }

    func install(downloadedAppURL: URL) throws {
        let destinationURL = Bundle.main.bundleURL
        try Self.verifyDownloadedApp(
            at: downloadedAppURL,
            expectedBundleID: Bundle.main.bundleIdentifier,
            referenceAppURL: destinationURL
        )

        _ = try FileManager.default.replaceItemAt(
            destinationURL,
            withItemAt: downloadedAppURL,
            backupItemName: nil,
            options: []
        )

        if let dir = stagedTempDirectory {
            stagedTempDirectory = nil
            try? FileManager.default.removeItem(at: dir)
        }

        // Launch the updated bundle right after this process exits so macOS
        // opens the new binary rather than focusing the terminating instance.
        let relaunch = Process()
        relaunch.executableURL = URL(fileURLWithPath: "/bin/sh")
        relaunch.arguments = ["-c", "sleep 0.5; /usr/bin/open \"$1\"", "_", destinationURL.path]
        try relaunch.run()

        NSApp.terminate(nil)
    }

    nonisolated private static func downloadAndStage(
        assetURL: URL,
        expectedBundleID: String?,
        referenceAppURL: URL,
        completion: @escaping (Result<(tempDir: URL, appURL: URL), Error>) -> Void
    ) {
        var request = URLRequest(url: assetURL)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.timeoutInterval = 120

        URLSession.shared.downloadTask(with: request) { tempZipURL, response, error in
            if let error {
                completion(.failure(error))
                return
            }
            if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                completion(.failure(UpdateError.httpError(http.statusCode)))
                return
            }
            guard let tempZipURL else {
                completion(.failure(UpdateError.missingAppBundle))
                return
            }

            let fm = FileManager.default
            let stagingDir = fm.temporaryDirectory.appendingPathComponent(
                "goofy-update-\(UUID().uuidString)", isDirectory: true)
            do {
                try fm.createDirectory(at: stagingDir, withIntermediateDirectories: true)
                let appURL = try extractZipAndLocateApp(zipURL: tempZipURL, into: stagingDir)
                try verifyDownloadedApp(
                    at: appURL,
                    expectedBundleID: expectedBundleID,
                    referenceAppURL: referenceAppURL
                )
                completion(.success((tempDir: stagingDir, appURL: appURL)))
            } catch {
                try? fm.removeItem(at: stagingDir)
                completion(.failure(error))
            }
        }.resume()
    }

    nonisolated static func extractZipAndLocateApp(zipURL: URL, into destinationDir: URL) throws
        -> URL
    {
        let unzip = Process()
        unzip.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        unzip.arguments = ["-q", "-o", zipURL.path, "-d", destinationDir.path]
        unzip.standardOutput = Pipe()
        unzip.standardError = Pipe()
        try unzip.run()
        unzip.waitUntilExit()
        guard unzip.terminationStatus == 0 else {
            throw UpdateError.unzipFailed(unzip.terminationStatus)
        }

        let contents = try FileManager.default.contentsOfDirectory(
            at: destinationDir,
            includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
            options: [.skipsHiddenFiles]
        )
        for item in contents {
            let values = try item.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
            if values.isDirectory == true,
                values.isSymbolicLink != true,
                item.pathExtension.lowercased() == "app"
            {
                return item
            }
        }
        throw UpdateError.missingAppBundle
    }

    nonisolated static func verifyDownloadedApp(
        at appURL: URL,
        expectedBundleID: String?,
        referenceAppURL: URL
    ) throws {
        if let expectedBundleID {
            guard let bundle = Bundle(url: appURL), bundle.bundleIdentifier == expectedBundleID
            else {
                throw UpdateError.bundleIdentifierMismatch
            }
        }

        var referenceStaticCode: SecStaticCode?
        let refStatus = SecStaticCodeCreateWithPath(
            referenceAppURL as CFURL, SecCSFlags(), &referenceStaticCode)
        guard refStatus == errSecSuccess, let referenceStaticCode else {
            throw UpdateError.signatureVerificationFailed(refStatus)
        }

        var requirement: SecRequirement?
        let reqStatus = SecCodeCopyDesignatedRequirement(
            referenceStaticCode, SecCSFlags(), &requirement)
        guard reqStatus == errSecSuccess, let requirement else {
            throw UpdateError.signatureVerificationFailed(reqStatus)
        }

        var candidateStaticCode: SecStaticCode?
        let candStatus = SecStaticCodeCreateWithPath(
            appURL as CFURL, SecCSFlags(), &candidateStaticCode)
        guard candStatus == errSecSuccess, let candidateStaticCode else {
            throw UpdateError.signatureVerificationFailed(candStatus)
        }

        let checkFlags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSCheckNestedCode)
        let validStatus = SecStaticCodeCheckValidity(candidateStaticCode, checkFlags, requirement)
        guard validStatus == errSecSuccess else {
            throw UpdateError.signatureVerificationFailed(validStatus)
        }
    }
}
