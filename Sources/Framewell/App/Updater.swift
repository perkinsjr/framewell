import AppKit
import SwiftUI

/// Finds new releases once a day. With automatic updates on, a release is
/// downloaded in the background and installed when Framewell quits, when the
/// Mac has been idle, or as soon as someone chooses Restart.
@MainActor
final class Updater: ObservableObject {
    enum Phase: Equatable {
        case idle, checking, current
        case available(Release)
        case downloading(Release)
        case ready(Release)
        case failed(String)
    }

    @Published private(set) var phase = Phase.idle { didSet { if phase != oldValue { changed?() } } }
    /// Set for the first run of a new version, until it has been seen.
    @Published private(set) var justUpdated: String?
    @Published var automatic: Bool { didSet { store.set(automatic, forKey: "AutomaticUpdates"); if automatic { startDownload() } } }

    let version: String
    /// Nil for local builds, which never update themselves.
    let package: UpdatePackage?
    var changed: (() -> Void)?
    var quit: () -> Void = { NSApp.terminate(nil) }
    private let store: UserDefaults
    private let fetch: @Sendable (URL) async throws -> Data
    private var lastCheck: Date?
    private var restartWhenReady = false
    private var relaunch = false

    init(store: UserDefaults, version: String = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "",
         package: UpdatePackage? = UpdatePackage.team(of: Bundle.main.bundleURL).map { UpdatePackage(installed: Bundle.main.bundleURL, team: $0) },
         fetch: @escaping @Sendable (URL) async throws -> Data = { try await Updater.request($0) }) {
        self.store = store
        self.version = version
        self.package = package
        self.fetch = fetch
        automatic = store.object(forKey: "AutomaticUpdates") as? Bool ?? true
    }

    nonisolated static func request(_ url: URL) async throws -> Data {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 60)
        request.setValue("Framewell", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            throw UserFailure("The update server didn’t respond as expected. Try again later.")
        }
        return data
    }

    var enabled: Bool { package != nil }
    /// The release waiting for someone, for the menu bar badge and panel.
    var waiting: Release? {
        switch phase {
        case .available(let release), .downloading(let release), .ready(let release): return release
        default: return nil
        }
    }
    var isReady: Bool { if case .ready = phase { true } else { false } }
    /// Whether Framewell can replace itself, or the person needs the ZIP.
    var canInstall: Bool {
        guard let package, package.canReplace else { return false }
        return waiting == nil || waiting?.version != store.string(forKey: "FailedUpdate")
    }

    var actionTitle: String {
        if !canInstall { return "Download" }
        switch phase {
        case .downloading: return "Downloading…"
        case .ready: return "Restart"
        default: return "Update"
        }
    }

    func start() {
        guard enabled else { return }
        package?.clear()
        let last = store.string(forKey: "LastVersion")
        if let last, last != version { justUpdated = version }
        store.set(version, forKey: "LastVersion")
        checkIfDue()
    }

    func acknowledge() { justUpdated = nil }

    func checkIfDue(now: Date = .now) {
        if let lastCheck, abs(now.timeIntervalSince(lastCheck)) < 86_400 { return }
        Task { await check(quietly: true) }
    }

    func check(quietly: Bool = false) async {
        guard enabled else { return }
        switch phase {
        case .checking, .downloading: return
        default: break
        }
        let before = phase
        // Keep the badge and Restart in place during a background check.
        if !quietly { phase = .checking }
        do {
            let release = try Release(await fetch(Release.latest))
            lastCheck = .now
            // Someone may have pressed Update while this was in flight.
            guard phase == (quietly ? before : .checking) else { return }
            if case .ready(let staged) = before, staged == release { phase = before; return }
            guard release.isNewer(than: version) else { phase = .current; return }
            phase = .available(release)
            if automatic { startDownload() }
        } catch {
            guard phase == (quietly ? before : .checking) else { return }
            switch before {
            case .available, .ready: phase = before
            default: phase = quietly ? before : .failed(error.localizedDescription)
            }
        }
    }

    /// The one button people see. It does whatever is left to do.
    func update() {
        guard let release = waiting else { return }
        guard canInstall else { NSWorkspace.shared.open(release.page); return }
        if isReady { restart() }
        else { restartWhenReady = true; startDownload() }
    }

    func showNotes() {
        let tag = waiting?.version ?? version
        NSWorkspace.shared.open(URL(string: "https://github.com/perkinsjr/framewell/releases/tag/v" + tag)!)
    }

    private func startDownload() {
        guard case .available(let release) = phase, canInstall else { return }
        Task { await download(release) }
    }

    func download(_ release: Release) async {
        guard let package, phase == .available(release) else { return }
        phase = .downloading(release)
        do {
            let data = try await fetch(release.archive)
            try await Task.detached(priority: .utility) {
                let zip = URL.temporaryDirectory.appending(path: "Framewell-\(UUID().uuidString).zip")
                defer { try? FileManager.default.removeItem(at: zip) }
                try data.write(to: zip)
                try package.stage(zip, release: release)
            }.value
            phase = .ready(release)
            if restartWhenReady { restart() }
        } catch {
            // Stay quiet unless someone asked. The next daily check retries.
            phase = restartWhenReady ? .failed(error.localizedDescription) : .available(release)
        }
        restartWhenReady = false
    }

    func restart() {
        guard isReady else { return }
        relaunch = true
        quit()
    }

    /// Quitting can be refused while a recording or export finishes.
    func quitCanceled() { relaunch = false }

    /// Called as the app terminates, after open work has been saved.
    func finish() {
        guard let package, case .ready(let release) = phase, automatic || relaunch else { return }
        do { try package.install(release) }
        catch {
            // Offer the ZIP for this version instead of trying it again.
            store.set(release.version, forKey: "FailedUpdate")
            NSLog("Framewell update failed: %@", error.localizedDescription)
        }
        // Reopen even if the swap failed. The previous version is still there.
        guard relaunch else { return }
        let opener = Process()
        opener.executableURL = URL(filePath: "/bin/sh")
        opener.arguments = ["-c", "while kill -0 \"$1\" 2>/dev/null; do sleep 0.1; done; exec /usr/bin/open -g \"$2\"", "sh",
                            String(ProcessInfo.processInfo.processIdentifier), package.installed.path]
        try? opener.run()
    }
}

/// One line at the top of the menu bar panel.
struct UpdateBanner: View {
    @ObservedObject var updater: Updater
    let perform: (QuickCommand) -> Void
    static let height: CGFloat = 52

    static func isVisible(_ updater: Updater) -> Bool { updater.waiting != nil || updater.justUpdated != nil }

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: updater.waiting == nil ? "checkmark.circle.fill" : "arrow.down.circle.fill")
                .font(.system(size: 16)).foregroundStyle(Color.brand).frame(width: 19)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 12.5, weight: .semibold)).lineLimit(1)
                Button("What’s new") { perform(.releaseNotes) }.buttonStyle(.plain)
                    .font(.system(size: 11)).foregroundStyle(Color.brand)
            }
            Spacer(minLength: 2)
            if updater.waiting != nil {
                Button(updater.actionTitle) { perform(.update) }.buttonStyle(PrimaryStyle(height: 26))
                    .disabled(updater.actionTitle == "Downloading…")
            }
        }.padding(.horizontal, 8).frame(height: Self.height - 6)
            .background(Color.selection, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .padding(.bottom, 6)
    }

    private var title: String {
        guard let release = updater.waiting else { return "Updated to \(updater.justUpdated ?? updater.version)" }
        return "Version \(release.version) is \(updater.isReady ? "ready" : "out")"
    }
}
