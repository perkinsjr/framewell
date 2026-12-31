import XCTest
@testable import Framewell

final class UpdateTests: XCTestCase {
    private var root: URL!
    private var suite = ""

    override func setUpWithError() throws {
        root = URL.temporaryDirectory.appending(path: "Framewell-update-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        suite = "Framewell.Update." + UUID().uuidString
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: root)
        UserDefaults().removePersistentDomain(forName: suite)
    }

    private func json(_ version: String, checksum: String = "00", name: String = "Framewell.zip") -> Data {
        Data("""
        {"tag_name": "v\(version)", "html_url": "https://github.com/perkinsjr/framewell/releases/tag/v\(version)",
         "assets": [{"name": "Framewell.zip.sha256", "browser_download_url": "https://example.com/sum", "digest": null},
                    {"name": "\(name)", "browser_download_url": "https://example.com/zip", "digest": "sha256:\(checksum)"}]}
        """.utf8)
    }

    private func app(_ url: URL, version: String) throws {
        let contents = url.appending(path: "Contents")
        try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
        try PropertyListSerialization.data(fromPropertyList: ["CFBundleShortVersionString": version, "CFBundleIdentifier": "app.framewell.mac"],
                                           format: .xml, options: 0).write(to: contents.appending(path: "Info.plist"))
    }

    private func package() -> UpdatePackage {
        UpdatePackage(installed: root.appending(path: "Installed/Framewell.app"), team: "Q3VBJ7KY57", workspace: root.appending(path: "Updates"))
    }

    func testReleaseFeed() throws {
        let release = try Release(json("1.10.0", checksum: "abc"))
        XCTAssertEqual(release.version, "1.10.0")
        XCTAssertEqual(release.checksum, "abc")
        XCTAssertEqual(release.archive.absoluteString, "https://example.com/zip")
        XCTAssertTrue(release.isNewer(than: "1.9.2"))
        XCTAssertFalse(release.isNewer(than: "1.10.0"))
        XCTAssertFalse(release.isNewer(than: "2.0.0"))
        XCTAssertThrowsError(try Release(json("1.5.0", name: "Other.zip")))
    }

    func testRejectsDamagedAndUnsignedDownloads() throws {
        let package = package()
        let source = root.appending(path: "Framewell.app")
        try app(source, version: "9.0.0")
        let zip = root.appending(path: "Framewell.zip")
        let ditto = try Process.run(URL(filePath: "/usr/bin/ditto"), arguments: ["-c", "-k", "--keepParent", source.path, zip.path])
        ditto.waitUntilExit()
        XCTAssertThrowsError(try package.stage(zip, release: Release(json("9.0.0", checksum: "00")))) {
            XCTAssertTrue($0.localizedDescription.contains("download correctly"))
        }
        let sum = try checksum(zip)
        XCTAssertThrowsError(try package.stage(zip, release: Release(json("9.0.0", checksum: sum)))) {
            XCTAssertTrue($0.localizedDescription.contains("signature"))
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: package.workspace.path))
        XCTAssertNil(UpdatePackage.team(of: source))
    }

    func testFailedSwapKeepsTheInstalledApp() throws {
        let package = package()
        try app(package.installed, version: "1.4.0")
        try FileManager.default.createDirectory(at: package.workspace, withIntermediateDirectories: true)
        XCTAssertThrowsError(try package.swap())
        XCTAssertEqual(UpdatePackage.version(of: package.installed), "1.4.0")
        try app(package.staged, version: "1.5.0")
        try package.swap()
        XCTAssertEqual(UpdatePackage.version(of: package.installed), "1.5.0")
    }

    @MainActor func testManualUpdatesWaitAndFailuresStayQuiet() async throws {
        let store = UserDefaults(suiteName: suite)!
        store.set(false, forKey: "AutomaticUpdates")
        let package = package()
        try app(package.installed, version: "1.4.0")
        let feed = json("1.5.0")
        let updater = Updater(store: store, version: "1.4.0", package: package) { _ in feed }
        await updater.check(quietly: true)
        XCTAssertEqual(updater.phase, .available(try Release(feed)))
        XCTAssertEqual(updater.actionTitle, "Update")

        let offline = Updater(store: store, version: "1.4.0", package: package) { _ in throw UserFailure("Offline") }
        await offline.check(quietly: true)
        XCTAssertEqual(offline.phase, .idle)
        await offline.check()
        XCTAssertEqual(offline.phase, .failed("Offline"))

        let latest = Updater(store: store, version: "1.5.0", package: package) { _ in feed }
        await latest.check()
        XCTAssertEqual(latest.phase, .current)

        let local = Updater(store: store, version: "1.4.0", package: nil) { _ in feed }
        await local.check()
        XCTAssertEqual(local.phase, .idle)

        // A version that couldn't be installed is offered as a download.
        store.set("1.5.0", forKey: "FailedUpdate")
        XCTAssertEqual(updater.actionTitle, "Download")
    }

    /// Set FRAMEWELL_RELEASE_ZIP to a notarized Framewell.zip to run the real
    /// download, signature check and replacement against a scratch copy.
    @MainActor func testInstallsASignedRelease() async throws {
        guard let path = ProcessInfo.processInfo.environment["FRAMEWELL_RELEASE_ZIP"] else { throw XCTSkip("No signed release given") }
        let zip = URL(filePath: path)
        let package = package()
        try app(package.installed, version: "1.0.0")
        let probe = root.appending(path: "Probe")
        try Process.run(URL(filePath: "/usr/bin/ditto"), arguments: ["-x", "-k", path, probe.path]).waitUntilExit()
        let signed = probe.appending(path: "Framewell.app")
        let version = try XCTUnwrap(UpdatePackage.version(of: signed))
        XCTAssertEqual(UpdatePackage.team(of: signed), package.team)
        XCTAssertThrowsError(try UpdatePackage.verify(signed, team: "AAAAAAAAAA"))
        let sum = try checksum(zip)
        XCTAssertThrowsError(try package.stage(zip, release: Release(json("99.0.0", checksum: sum))), "An old build must not pass as a new one")

        let feed = json(version, checksum: sum)
        let updater = Updater(store: UserDefaults(suiteName: suite)!, version: "1.0.0", package: package) { url in
            url == Release.latest ? feed : try Data(contentsOf: zip)
        }
        await updater.check(quietly: true)
        for _ in 0..<200 where !updater.isReady { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertTrue(updater.isReady)
        XCTAssertEqual(UpdatePackage.version(of: package.installed), "1.0.0")
        updater.finish()
        XCTAssertEqual(UpdatePackage.version(of: package.installed), version)
        XCTAssertNoThrow(try UpdatePackage.verify(package.installed, team: package.team))
        XCTAssertFalse(FileManager.default.fileExists(atPath: package.workspace.path))

        let handle = try FileHandle(forWritingTo: package.installed.appending(path: "Contents/Resources/AppIcon.icns"))
        try handle.write(contentsOf: Data("tampered".utf8))
        try handle.close()
        XCTAssertThrowsError(try UpdatePackage.verify(package.installed, team: package.team))
    }

    private func checksum(_ url: URL) throws -> String {
        let output = Pipe()
        let sum = Process()
        sum.executableURL = URL(filePath: "/usr/bin/shasum")
        sum.arguments = ["-a", "256", url.path]
        sum.standardOutput = output
        try sum.run()
        sum.waitUntilExit()
        return String(decoding: output.fileHandleForReading.readDataToEndOfFile().prefix(64), as: UTF8.self)
    }
}
