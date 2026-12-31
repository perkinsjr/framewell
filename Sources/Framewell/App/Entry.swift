import AppKit
import SwiftUI
import ScreenCaptureKit

@main
struct Framewell {
    @MainActor static func main() {
        let app = NSApplication.shared
        let delegate = FramewellApp()
        app.setActivationPolicy(.accessory)
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}

@MainActor
final class FramewellApp: NSObject, NSApplicationDelegate {
    let settings: Settings
    let screenshotPasteboard: NSPasteboard
    let permissions = Permissions()
    let shortcuts = Shortcuts()
    let library: Library
    let updater: Updater
    let hub = WindowHub()
    let selector = Selector()
    let previews = PreviewPresenter()
    let pins = Pins()
    let notices = Notices()
    var scroll: ScrollSession?
    var recorder: RecordingSession?
    var pending: Task<Void, Never>?
    var sessionMode: CaptureAction?
    var status: NSStatusItem!
    let statusMenu = NSMenu()
    let capturePopover = NSPopover()
    var captureNavigation: CaptureNavigation?
    var panelDismissedAt: TimeInterval = 0
    var keyMonitor: Any?
    var pruneTimer: Timer?
    var models: [String: ImageModel] = [:]
    var studios: [String: StudioModel] = [:]
    var opening: Set<UUID> = []
    var savingProjects: Set<UUID> = []
    var fileOpened = false

    override convenience init() {
        self.init(settings: Settings(), library: Library(), screenshotPasteboard: .general)
    }

    init(settings: Settings, library: Library, screenshotPasteboard: NSPasteboard) {
        self.settings = settings
        self.library = library
        updater = Updater(store: settings.store)
        self.screenshotPasteboard = screenshotPasteboard
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        #if DEBUG
        if let i = CommandLine.arguments.firstIndex(of: "--inspect"), CommandLine.arguments.indices.contains(i + 1) {
            let folder = URL(fileURLWithPath: CommandLine.arguments[i + 1], isDirectory: true)
            Task { await Inspection.run(folder: folder) }
            return
        }
        #endif
        mainMenu()
        configureStatusItem()
        shortcuts.setup { [weak self] in self?.performAction($0) }
        shortcuts.register(settings.value)
        settings.changed = { [weak self] old, value in
            if old.shortcuts != value.shortcuts { self?.shortcuts.register(value) }
            if old.days != value.days { self?.prune() }
        }
        do { try library.load(days: settings.value.days) } catch { showError(error, title: "Couldn't open capture history") }
        restoreInterruptedRecordings()
        pruneTimer = Timer.scheduledTimer(withTimeInterval: 900, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.prune(); self?.updateIfIdle() }
        }
        updater.changed = { [weak self] in self?.updateChanged() }
        updater.start()
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(prune), name: NSWorkspace.didWakeNotification, object: nil)
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] in self?.key($0) == true ? nil : $0 }
        if !fileOpened && !settings.store.bool(forKey: "WelcomeShown") {
            welcome()
        }
    }

    @objc func prune() {
        do { try library.prune(days: settings.value.days) }
        catch { notices.show("Couldn’t clean up history", icon: "exclamationmark.triangle") }
    }

    private func updateChanged() {
        if recorder == nil { normalStatus() }
        if case .failed(let reason) = updater.phase, hub.window("settings") == nil {
            notices.show(reason, icon: "exclamationmark.triangle", seconds: 5)
        }
    }

    /// Restart into a downloaded update when nobody would notice.
    private func updateIfIdle() {
        updater.checkIfDue()
        guard updater.isReady, updater.automatic, updater.canInstall, hub.isEmpty, pins.count == 0,
              recorder == nil, scroll == nil, pending == nil, previews.capture == nil, !capturePopover.isShown,
              NSApp.modalWindow == nil,
              CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!) > 600 else { return }
        updater.restart()
    }

    func installUpdate() {
        if updater.canInstall, !updater.isReady, let release = updater.waiting {
            notices.show("Downloading Framewell \(release.version). It will restart when ready.", icon: "arrow.down.circle.fill", seconds: 4)
        }
        updater.update()
    }

    func checkForUpdates() {
        openPreferences(page: 0)
        Task { await updater.check() }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { history() }
        else if let current = NSApp.windows.first(where: { $0.isVisible && $0.canBecomeMain }) {
            NSApp.activate(ignoringOtherApps: true)
            current.makeKeyAndOrderFront(nil)
        }
        return true
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        fileOpened = true
        DispatchQueue.main.async { [weak self] in self?.importFiles(urls) }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if let recorder {
            recorder.stop()
            notices.show("Finishing the recording before quitting", icon: "record.circle")
            updater.quitCanceled()
            return .terminateCancel
        }
        if studios.values.contains(where: { $0.isExporting || $0.importing }) || !savingProjects.isEmpty || pending != nil {
            notices.show("Finish or cancel the current operation before quitting", icon: "film")
            updater.quitCanceled()
            return .terminateCancel
        }
        return .terminateNow
    }

    func applicationWillTerminate(_ notification: Notification) {
        dismissCapturePanel()
        pruneTimer?.invalidate()
        shortcuts.clear()
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        studios.values.forEach { $0.close() }
        models.values.forEach { $0.close() }
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        updater.finish()
    }

    @objc func welcome() {
        dismissCapturePanel()
        permissions.refresh()
        hub.show("welcome", title: "Welcome to Framewell", size: Welcome.size,
                 resizable: false, close: { [weak self] in self?.settings.store.set(true, forKey: "WelcomeShown") }) {
            Welcome(permissions: permissions, settings: settings,
                    perform: { [weak self] in self?.hub.close("welcome"); self?.performAction($0) },
                    open: { [weak self] in self?.openFile() },
                    done: { [weak self] in self?.hub.close("welcome") },
                    example: sampleProject == nil ? nil : { [weak self] in self?.trySample() },
                    editSelection: { [weak self] image in
                        Task { @MainActor in
                            guard let self else { return }
                            do {
                                try await self.receive(image, kind: .image, title: "Sample", editImmediately: true)
                                self.hub.close("welcome")
                            } catch { showError(error, title: "Couldn’t open the selection") }
                        }
                    }, pasteboard: screenshotPasteboard)
        }
    }
    @objc func preferences() { openPreferences(page: shortcuts.conflicts.isEmpty ? 0 : 1) }

    func openPreferences(page: Int) {
        dismissCapturePanel()
        permissions.refresh()
        hub.show("settings", title: "Framewell Settings", size: SettingsView.size, minimum: .init(width: 488, height: 460)) {
            SettingsView(settings: settings, hotkeys: shortcuts, permissions: permissions, updater: updater,
                         update: { [weak self] in self?.installUpdate() }, startingPage: page)
        }
    }

    func startSetup() {
        hub.show("record", title: "Framewell", size: RecordSetup.size, resizable: false, floating: true) {
            RecordSetup(settings: settings, choose: { [weak self] in
                self?.hub.close("record")
                self?.run(.recording)
            }, cancel: { [weak self] in self?.hub.close("record") })
        }
    }

    func performAction(_ mode: CaptureAction) {
        dismissCapturePanel()
        if mode == .history { history(); return }
        if let recorder {
            if mode == .recording { recorder.stop() }
            else { notices.show("Stop recording before starting another capture", icon: "record.circle") }
            return
        }
        if let scroll {
            if mode == .scroll { scroll.finish() } else { scroll.cancel() }
            return
        }
        if pending != nil { cancelSelection(); return }
        permissions.refresh()
        guard permissions.canCapture else { welcome(); return }
        previews.close()
        if mode == .recording { startSetup() } else { run(mode) }
    }

    func cancelSelection() {
        if let scroll { scroll.cancel(); return }
        pending?.cancel()
        selector.finish(nil)
        notices.dismiss()
    }

    private func run(_ action: CaptureAction) {
        guard pending == nil else { return }
        sessionMode = action
        let prefs = settings.value
        let activeScreen = NSScreen.underPointer?.displayID
        pending = Task { [self] in
            defer {
                pending = nil
                recorder = nil
                scroll = nil
                sessionMode = nil
                normalStatus()
            }
            do {
                try await Task.sleep(for: .milliseconds(140))
                let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
                let sources = CaptureSource.displays(content, hideIcons: prefs.hideIcons)
                guard let current = sources.first(where: { $0.displayID == activeScreen }) ?? sources.first else {
                    throw UserFailure("No display is available to capture. Make sure your Mac is unlocked and the display is awake.")
                }
                try Task.checkCancellation()
                let selection: Selection
                if action == .display {
                    selection = Selection(source: current, frozen: nil)
                } else if action == .repeatArea {
                    guard let last = settings.lastArea, let source = sources.first(where: { $0.displayID == last.displayID }),
                          source.region.contains(last.rectangle) else {
                        throw UserFailure("Capture an area first. Its display and position must still be available.")
                    }
                    selection = Selection(source: source.region(last.rectangle), frozen: nil)
                } else {
                    let mode: SelectionMode
                    switch action {
                    case .window: mode = .window
                    case .text: mode = .text
                    case .scroll: mode = .scroll
                    case .recording: mode = .record(prefs.record.source)
                    default: mode = .area
                    }
                    guard let chosen = try await selector.present(sources, windows: CaptureSource.windows(content), mode: mode, settings: prefs) else { return }
                    selection = chosen
                }
                try Task.checkCancellation()
                let target = selection.source
                if selection.kind == .area, action != .text {
                    settings.lastArea = LastArea(displayID: target.displayID, rectangle: target.region)
                }
                if action == .recording {
                    try await countdown(prefs.record.countdown, recording: true, screen: target.screen)
                    try await record(target, options: prefs.record)
                    return
                }
                if action == .scroll, let seed = selection.frozen {
                    let session = ScrollSession(source: target, seed: seed)
                    scroll = session
                    if let image = try await session.run() {
                        scroll = nil
                        try await receive(image, kind: .scrolling, screen: target.screen)
                    }
                    return
                }
                if action == .delayed { try await countdown(prefs.timer, recording: false, screen: target.screen) }
                let image: CGImage
                if let frozen = selection.frozen, action != .delayed { image = frozen }
                else { image = try await target.capture(cursor: prefs.showCursor) }
                try Task.checkCancellation()
                if action == .text { recognize(image) }
                else { try await receive(image, kind: selection.kind, screen: target.screen) }
            } catch is CancellationError { notices.dismiss() }
            catch {
                permissions.refresh()
                if permissions.canCapture { showError(error, title: "Capture failed") }
                else { welcome() }
            }
        }
    }

    private func countdown(_ count: Int, recording: Bool, screen: NSScreen) async throws {
        guard count > 0 else { return }
        for n in (1...count).reversed() {
            try Task.checkCancellation()
            notices.show("\(recording ? "Recording" : "Capture") in \(n)…", icon: "timer", seconds: 1.1, screen: screen)
            try await Task.sleep(for: .seconds(1))
        }
        notices.dismiss()
        try Task.checkCancellation()
    }

    private func record(_ source: CaptureSource, options: RecordingOptions) async throws {
        let cache = RecordingCache(files: library.files)
        let tmp = cache.folder
        let writer = RecordingSession(screen: source.screen) {
            try Recorder(target: source, options: options, directory: tmp)
        }
        recorder = writer
        writer.change = { [weak self] in self?.recordStatus($0) }
        recordStatus(0)
        let result = try await writer.run()
        recorder = nil
        normalStatus()
        let item = try await Task.detached(priority: .userInitiated) {
            try cache.stage(result)
            return try await cache.store(result.url)
        }.value
        library.add(item)
        edit(item)
    }

    private func restoreInterruptedRecordings() {
        let cache = RecordingCache(files: library.files)
        let days = settings.value.days
        let existing = Set(library.items.map(\.id))
        Task {
            let result = await cache.recover(days: days, existing: existing)
            for item in result.saved { library.add(item) }
            if !result.saved.isEmpty {
                notices.show("Recovered \(result.saved.count) recording(s) in history", icon: "film")
            }
            if result.unreadable > 0 {
                let alert = NSAlert()
                alert.messageText = "A recording couldn’t be recovered"
                alert.informativeText = "Framewell kept the incomplete file on this Mac. History cleanup will remove it after \(days) days."
                alert.addButton(withTitle: "Show Folder")
                alert.addButton(withTitle: "Dismiss")
                if alert.runModal() == .alertFirstButtonReturn { NSWorkspace.shared.open(cache.folder) }
            }
        }
    }
}
