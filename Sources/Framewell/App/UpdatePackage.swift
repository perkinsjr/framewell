import CryptoKit
import Foundation
import Security

/// A published version, read from GitHub's latest release.
struct Release: Equatable, Sendable {
    static let latest = URL(string: "https://api.github.com/repos/perkinsjr/framewell/releases/latest")!

    let version: String
    let archive: URL
    let checksum: String
    let page: URL

    init(version: String, archive: URL, checksum: String, page: URL) {
        self.version = version
        self.archive = archive
        self.checksum = checksum
        self.page = page
    }

    init(_ data: Data) throws {
        struct Response: Decodable {
            struct Asset: Decodable {
                let name: String
                let browser_download_url: URL
                let digest: String?
            }
            let tag_name: String
            let html_url: URL
            let assets: [Asset]
        }
        let response = try JSONDecoder().decode(Response.self, from: data)
        guard response.tag_name.hasPrefix("v"),
              let zip = response.assets.first(where: { $0.name == "Framewell.zip" }), zip.browser_download_url.scheme == "https",
              let digest = zip.digest, digest.hasPrefix("sha256:") else {
            throw UserFailure("The latest release doesn’t have a download yet. Try again later.")
        }
        self.init(version: String(response.tag_name.dropFirst()), archive: zip.browser_download_url,
                  checksum: String(digest.dropFirst(7)), page: response.html_url)
    }

    func isNewer(than current: String) -> Bool {
        version.compare(current, options: .numeric) == .orderedDescending
    }
}

/// Unpacks, checks and swaps in a downloaded app. An update must be signed by
/// the same Developer ID team as the running copy, so a tampered release or
/// download can't be installed.
struct UpdatePackage: Sendable {
    let installed: URL
    let team: String
    var workspace = URL.cachesDirectory.appending(path: "app.framewell.mac/Updates", directoryHint: .isDirectory)

    var staged: URL { workspace.appending(path: "Framewell.app", directoryHint: .isDirectory) }

    /// The Developer ID team of an app. Local and ad hoc builds have none, so
    /// a release never replaces a build under development.
    static func team(of app: URL) -> String? {
        var code: SecStaticCode?
        var info: CFDictionary?
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code,
              SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess,
              let team = (info as? [CFString: Any])?[kSecCodeInfoTeamIdentifier] as? String,
              (try? verify(app, team: team)) != nil else { return nil }
        return team
    }

    static func verify(_ app: URL, team: String) throws {
        let rule = """
        anchor apple generic and identifier "app.framewell.mac" \
        and certificate 1[field.1.2.840.113635.100.6.2.6] exists \
        and certificate leaf[field.1.2.840.113635.100.6.1.13] exists \
        and certificate leaf[subject.OU] = "\(team)"
        """
        var code: SecStaticCode?
        var requirement: SecRequirement?
        let flags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSCheckNestedCode | kSecCSStrictValidate)
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code,
              SecRequirementCreateWithString(rule as CFString, [], &requirement) == errSecSuccess, let requirement,
              SecStaticCodeCheckValidity(code, flags, requirement) == errSecSuccess else {
            throw UserFailure("The update’s signature couldn’t be verified, so it wasn’t installed.")
        }
    }

    static func version(of app: URL) -> String? {
        // Bundle caches what it read from a path, and this path is reused.
        guard let data = try? Data(contentsOf: app.appending(path: "Contents/Info.plist")),
              let info = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else { return nil }
        return info["CFBundleShortVersionString"] as? String
    }

    /// macOS runs a quarantined app from a read-only copy until it is moved.
    /// Standard accounts can't change apps an administrator installed.
    var canReplace: Bool {
        !installed.path.contains("/AppTranslocation/") &&
            FileManager.default.isWritableFile(atPath: installed.deletingLastPathComponent().path) &&
            FileManager.default.isWritableFile(atPath: installed.path)
    }

    func clear() { try? FileManager.default.removeItem(at: workspace) }

    func stage(_ zip: URL, release: Release) throws {
        clear()
        do {
            try FileManager.default.createDirectory(at: workspace, withIntermediateDirectories: true)
            let digest = SHA256.hash(data: try Data(contentsOf: zip, options: .mappedIfSafe))
            guard digest.map({ String(format: "%02x", $0) }).joined() == release.checksum else {
                throw UserFailure("The update didn’t download correctly. Try again.")
            }
            let unzip = Process()
            unzip.executableURL = URL(filePath: "/usr/bin/ditto")
            unzip.arguments = ["-x", "-k", zip.path, workspace.path]
            try unzip.run()
            unzip.waitUntilExit()
            guard unzip.terminationStatus == 0 else { throw UserFailure("The update couldn’t be unpacked. Try again.") }
            try check(release)
        } catch {
            clear()
            throw error
        }
    }

    func check(_ release: Release) throws {
        try Self.verify(staged, team: team)
        // The tag isn't signed. Without this an old signed build could pass as new.
        guard Self.version(of: staged) == release.version else {
            throw UserFailure("The update doesn’t match its release, so it wasn’t installed.")
        }
    }

    func install(_ release: Release) throws {
        try check(release)
        try swap()
        clear()
    }

    /// Puts the staged app in place, or leaves the installed one as it was.
    func swap() throws {
        let files = FileManager.default
        let previous = workspace.appending(path: "Previous.app", directoryHint: .isDirectory)
        try files.moveItem(at: installed, to: previous)
        do { try files.moveItem(at: staged, to: installed) }
        catch {
            // A copy between volumes can stop partway.
            try? files.removeItem(at: installed)
            try files.moveItem(at: previous, to: installed)
            throw error
        }
    }
}
