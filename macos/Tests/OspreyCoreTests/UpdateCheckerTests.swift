import XCTest
@testable import OspreyCore

final class UpdateCheckerTests: XCTestCase {
    private let url = "https://github.com/kraloveckey/osprey/releases/download/v1.1.1/Osprey-macOS-universal.zip"

    func testPublishedAppAndVersionNotes() throws {
        let asset: [String: Any] = ["name": "Osprey-macOS-universal.zip", "state": "uploaded", "size": 123, "browser_download_url": url]
        let info = try UpdateChecker.releaseInfo(["tag_name": "v1.1.1", "assets": [asset], "body": "Thermal charts."])
        XCTAssertEqual(info.downloadUrl?.absoluteString, url)
        XCTAssertEqual(info.releaseNotes, "Thermal charts.")
    }

    func testMissingOrIncompleteAppAndEmptyNotes() throws {
        for (name, state, size, link) in [("CLI.zip", "uploaded", 123, url), ("Osprey-macOS-arm64.zip", "uploaded", 123, url), ("Osprey-macOS-universal.zip", "new", 0, url),
                                          ("Osprey-macOS-universal.zip", "uploaded", 123, "https://example.com/app.zip")] {
            let asset: [String: Any] = ["name": name, "state": state, "size": size, "browser_download_url": link]
            let info = try UpdateChecker.releaseInfo(["tag_name": "v1.1.1", "assets": [asset], "body": "   "])
            XCTAssertNil(info.downloadUrl)
            XCTAssertEqual(info.releaseNotes, "No release notes were published for this version.")
        }
        XCTAssertNil(try UpdateChecker.releaseInfo(["tag_name": "v1.1.1", "assets": []]).downloadUrl)
    }
    func testApplicationExchangeAndRollback() throws {
        let fm = FileManager.default
        let directory = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: directory) }
        let old = directory.appendingPathComponent("Installed Osprey.app")
        let new = directory.appendingPathComponent("New Osprey.app")
        for app in [old, new] {
            try fm.createDirectory(at: app, withIntermediateDirectories: true)
            try app.lastPathComponent.write(to: app.appendingPathComponent("marker"), atomically: true, encoding: .utf8)
        }
        try UpdateChecker.swapApplications(old, new)
        XCTAssertEqual(try String(contentsOf: old.appendingPathComponent("marker"), encoding: .utf8), new.lastPathComponent)
        try UpdateChecker.swapApplications(old, new)
        XCTAssertThrowsError(try UpdateChecker.swapApplications(old, directory.appendingPathComponent("missing")))
        XCTAssertEqual(try String(contentsOf: old.appendingPathComponent("marker"), encoding: .utf8), old.lastPathComponent)
    }
}
