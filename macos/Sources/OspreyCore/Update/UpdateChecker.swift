import AppKit
import Darwin
import Foundation

public struct AppUpdateInfo: Sendable {
    public let version: String
    public let releaseTitle: String
    public let releaseNotes: String
    public let htmlUrl: URL
    public let downloadUrl: URL?
    public let publishedAt: String
    public let isNewer: Bool
}

public enum UpdateInstallState: Equatable, Sendable {
    case idle
    case downloading
    case extracting
    case restarting
    case error(message: String)
}

public enum UpdateChecker {
    public static let releasesPageURL = URL(string: "https://github.com/kraloveckey/osprey/releases")!
    public static let repoPageURL = URL(string: "https://github.com/kraloveckey/osprey")!
    public static let issuesPageURL = URL(string: "https://github.com/kraloveckey/osprey/issues")!
    private static let apiLatestReleaseURL = URL(string: "https://api.github.com/repos/kraloveckey/osprey/releases/latest")!

    static let archiveName = "Osprey-macOS-universal.zip"

    public static func checkLatestRelease() async -> (update: AppUpdateInfo?, error: String?) {
        var request = URLRequest(url: apiLatestReleaseURL, cachePolicy: .reloadIgnoringLocalCacheData)
        request.setValue("application/vnd.github.v3+json", forHTTPHeaderField: "Accept")
        request.setValue("Osprey-Update-Checker/\(CoreInfo.version)", forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 10

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let httpResponse = response as? HTTPURLResponse else {
                return (nil, "Invalid server response.")
            }

            if httpResponse.statusCode == 404 {
                let current = AppUpdateInfo(
                    version: CoreInfo.version,
                    releaseTitle: "Osprey v\(CoreInfo.version)",
                    releaseNotes: "You are running the latest version of Osprey.",
                    htmlUrl: releasesPageURL,
                    downloadUrl: nil,
                    publishedAt: "",
                    isNewer: false
                )
                return (current, nil)
            } else if httpResponse.statusCode != 200 {
                return (nil, "GitHub API returned status code \(httpResponse.statusCode).")
            }

            guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                return (nil, "Malformed JSON response.")
            }

            return (try releaseInfo(json), nil)
        } catch {
            return (nil, error.localizedDescription)
        }
    }

    static func releaseInfo(_ json: [String: Any]) throws -> AppUpdateInfo {
        guard let tag = json["tag_name"] as? String, !tag.isEmpty else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let version = tag.first?.lowercased() == "v" ? String(tag.dropFirst()) : tag
        let page = releasesPageURL.appendingPathComponent("tag").appendingPathComponent(tag)
        let filename = archiveName
        let archive = releasesPageURL.appendingPathComponent("download")
            .appendingPathComponent(tag).appendingPathComponent(filename)
        let assets = json["assets"] as? [[String: Any]] ?? []
        let ready = assets.contains { asset in
            asset["name"] as? String == filename && asset["state"] as? String == "uploaded"
                && (asset["size"] as? Int ?? 0) > 0 && asset["browser_download_url"] as? String == archive.absoluteString
        }
        let notes = (json["body"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return AppUpdateInfo(version: version, releaseTitle: json["name"] as? String ?? "Osprey " + tag,
                             releaseNotes: notes.isEmpty ? "No release notes were published for this version." : notes,
                             htmlUrl: page, downloadUrl: ready ? archive : nil,
                             publishedAt: json["published_at"] as? String ?? "",
                             isNewer: isVersion(version, newerThan: CoreInfo.version))
    }

    public static func isVersion(_ v1: String, newerThan v2: String) -> Bool {
        let parts1 = v1.split(separator: ".").compactMap { Int($0) }
        let parts2 = v2.split(separator: ".").compactMap { Int($0) }

        let count = max(parts1.count, parts2.count)
        for i in 0..<count {
            let p1 = i < parts1.count ? parts1[i] : 0
            let p2 = i < parts2.count ? parts2[i] : 0
            if p1 > p2 { return true }
            if p1 < p2 { return false }
        }
        return false
    }

    @MainActor private static var installing = false

    @MainActor
    public static func performAutoUpdate(from downloadUrl: URL, progressHandler: @escaping (UpdateInstallState) -> Void) async {
        guard !installing else {
            progressHandler(.error(message: "An update is already in progress."))
            return
        }
        installing = true
        defer { installing = false }
        let target = Bundle.main.bundleURL
        let fm = FileManager.default
        guard target.pathExtension == "app", fm.isWritableFile(atPath: target.deletingLastPathComponent().path) else {
            progressHandler(.error(message: "Move Osprey to a writable Applications folder and try again."))
            return
        }

        do {
            let tag = downloadUrl.deletingLastPathComponent().lastPathComponent
            let expectedURL = releasesPageURL.appendingPathComponent("download")
                .appendingPathComponent(tag).appendingPathComponent(archiveName)
            guard downloadUrl == expectedURL else { throw URLError(.badURL) }
            progressHandler(.downloading)
            let (archive, response) = try await URLSession.shared.download(from: downloadUrl)
            defer { try? fm.removeItem(at: archive) }
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
                throw UpdateError("Failed to download the Osprey archive from GitHub.")
            }

            let staging = try fm.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: target, create: true)
            var cleanUp = true
            defer { if cleanUp { try? fm.removeItem(at: staging) } }
            progressHandler(.extracting)
            let version = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
            let replacement = try await Task.detached(priority: .utility) {
                try prepareUpdate(archive: archive, in: staging, version: version)
            }.value

            progressHandler(.restarting)
            try swapApplications(target, replacement)
            let previousPolicy = NSApp.activationPolicy()
            NSApp.setActivationPolicy(.accessory)
            do {
                let config = NSWorkspace.OpenConfiguration()
                config.activates = false
                config.createsNewApplicationInstance = true
                config.allowsRunningApplicationSubstitution = false
                _ = try await NSWorkspace.shared.openApplication(at: target, configuration: config)
            } catch {
                NSApp.setActivationPolicy(previousPolicy)
                do {
                    try swapApplications(target, replacement)
                } catch {
                    cleanUp = false
                    throw UpdateError("Osprey could not restart. Your previous app is at \(replacement.path).")
                }
                throw UpdateError("The new Osprey could not start. Your previous app has been restored.")
            }
            try? fm.removeItem(at: staging)
            cleanUp = false
            NSApp.terminate(nil)
        } catch {
            progressHandler(.error(message: error.localizedDescription))
        }
    }

    static func prepareUpdate(archive: URL, in staging: URL, version: String) throws -> URL {
        try runTool("/usr/bin/ditto", ["-xk", archive.path, staging.path], failure: "Failed to unpack the update.")
        let app = staging.appendingPathComponent("Osprey.app", isDirectory: true)
        guard let bundle = Bundle(url: app), bundle.bundleIdentifier == "com.kraloveckey.osprey",
              bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String == version,
              bundle.executableURL?.lastPathComponent == "Osprey" else {
            throw UpdateError("The archive does not contain the expected version of Osprey.app.")
        }
        let architectures = Set(bundle.executableArchitectures?.map { $0.intValue } ?? [])
        guard architectures.isSuperset(of: [Int(CPU_TYPE_ARM64), Int(CPU_TYPE_X86_64)]) else {
            throw UpdateError("The update does not contain a universal macOS app.")
        }
        try runTool("/usr/bin/codesign", ["--verify", "--deep", "--strict", app.path], failure: "Osprey.app failed its code signature check.")
        return app
    }

    static func swapApplications(_ target: URL, _ replacement: URL) throws {
        guard renamex_np(target.path, replacement.path, UInt32(RENAME_SWAP)) == 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
    }

    private static func runTool(_ executable: String, _ arguments: [String], failure: String) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw UpdateError(failure) }
    }

    private struct UpdateError: LocalizedError {
        let errorDescription: String?
        init(_ message: String) { errorDescription = message }
    }
}
