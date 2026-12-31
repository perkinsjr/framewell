#if DEBUG
import AppKit
import SwiftUI
import ScreenCaptureKit
import AVFoundation
import Carbon
import UniformTypeIdentifiers

@MainActor
enum Inspection {
    static func run(folder: URL) async {
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            if CommandLine.arguments.contains("--ui-check") {
                try await uiCheck()
            } else if CommandLine.arguments.contains("--own-window") {
                try await ownWindow(folder)
            } else {
                try await inspect(folder)
            }
            log("All diagnostics complete")
            exit(0)
        } catch {
            log("FAILED \(error.localizedDescription) \(error)")
            exit(1)
        }
    }

    static func log(_ text: String) { FileHandle.standardOutput.write(Data((text + "\n").utf8)) }

    private static var screens: Set<String>? {
        let args = CommandLine.arguments
        guard let index = args.firstIndex(of: "--screens"), index + 1 < args.count else { return nil }
        return Set(args[index + 1].split(separator: ",").map(String.init))
    }

    static func snapshot<V: View>(_ view: V, _ name: String, _ w: CGFloat, _ h: CGFloat, _ folder: URL, dark: Bool = false) async throws {
        if let screens, !screens.contains(name) { return }
        let rect = CGRect(x: 0, y: 0, width: w, height: h)
        let framed = CommandLine.arguments.contains("--with-windows")
        let window: NSWindow
        let host: NSView
        if framed {
            let id: String
            let title: String
            switch name {
            case "Welcome", "Welcome-Dark", "Permission": id = "welcome"; title = "Welcome to Framewell"
            case "Record", "Record-Dark": id = "record"; title = "Framewell"
            case _ where name.hasPrefix("History"): id = "history"; title = "Capture History"
            case "Settings", "Shortcuts", "Privacy", "Recording-Settings", "Settings-Compact": id = "settings"; title = "Framewell Settings"
            case _ where name.hasPrefix("Markup") || name == "Image-Editor": id = "edit-image"; title = "Order 20418"
            default: id = "edit-movie"; title = "Launch week"
            }
            window = WindowHub.makeWindow(id: id, title: title, size: rect.size, resizable: !["welcome", "record"].contains(id), body: view)
            guard let frame = window.contentView?.superview else { throw UserFailure("No native window frame") }
            host = frame
        } else {
            window = NSWindow(contentRect: rect, styleMask: [.borderless], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.backgroundColor = .windowBackgroundColor
            let content = NSHostingView(rootView: view.frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.panel).tint(Color.brand))
            content.sizingOptions = []
            window.contentView = content
            window.setContentSize(rect.size)
            host = content
        }
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        window.setFrameOrigin(CGPoint(x: -25000, y: -25000))
        window.orderBack(nil)
        defer { window.close() }
        try await Task.sleep(for: .milliseconds(360))
        host.layoutSubtreeIfNeeded()
        window.displayIfNeeded()
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { throw UserFailure("No bitmap for \(name)") }
        host.cacheDisplay(in: host.bounds, to: rep)
        guard var cg = rep.cgImage else { throw UserFailure("Couldn't render \(name).") }
        if framed, window.toolbar != nil, CommandLine.arguments.contains("--active") {
            cg = lightButtons(cg, scale: CGFloat(cg.width) / host.bounds.width) ?? cg
        }
        let png = try Bitmap.encode(cg)
        let name = (framed ? "Window-" : "") + name
        if let one = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(host.bounds.width), pixelsHigh: Int(host.bounds.height), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) {
            one.size = host.bounds.size
            host.cacheDisplay(in: host.bounds, to: one)
            if let single = one.cgImage { try Bitmap.encode(single).write(to: folder.appendingPathComponent(name + "-1x.png")) }
        }
        try png.write(to: folder.appendingPathComponent(name + ".png"))
        log("\(name) · \(Int(host.bounds.width))×\(Int(host.bounds.height)) · \(cg.size.pixels)")
    }

    private static func sheet<V: View>(_ content: V, _ name: String, in folder: URL, dark: Bool = false) async throws {
        if let screens, !screens.contains(name) { return }
        let size = NSHostingView(rootView: content).fittingSize
        try await snapshot(content, name, ceil(size.width), ceil(size.height), folder, dark: dark)
    }

    static func inspect(_ folder: URL) async throws {
        let path = URL.temporaryDirectory.appending(path: "Framewell-check-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: path) }
        let library = Library(LibraryFiles(root: path))
        if screens == nil { try await menuSmokeTest() }
        let suite = "Framewell.Verify." + UUID().uuidString
        let swatch = UserDefaults(suiteName: suite)!
        defer { swatch.removePersistentDomain(forName: suite) }
        let settings = Settings(store: swatch)
        let perms = Permissions()
        let shortcuts = Shortcuts()
        let updater = try await sampleUpdater(swatch)
        try await snapshot(HistoryView(library: library, settings: settings, actions: noActions, capture: {}, record: {}, open: {}, preferences: {}),
                           "History-Empty", HistoryView.size.width, HistoryView.size.height, folder)
        let size = CGSize(width: 1440, height: 900)
        let sample = Bitmap.draw(size) { interface($0, time: 0.68) }!
        try await surfaces(sample: sample, folder: folder)
        for canRepeat in [false, true] {
            let size = CapturePanel.size(canRepeat: canRepeat)
            let nav = CaptureNavigation(canRepeat: canRepeat)
            if canRepeat { nav.selected = .area }
            let menu = CapturePanel(settings: settings, hotkeys: shortcuts, navigation: nav, updater: updater, banner: false,
                                    hasLast: canRepeat, hasSample: true, pinCount: 0, locked: false, perform: { _ in })
            try await snapshot(menu, canRepeat ? "Menu" : "Menu-First", size.width, size.height, folder, dark: !canRepeat)
        }
        let updateSize = CapturePanel.size(canRepeat: true, banner: true)
        for dark in [false, true] {
            let menu = CapturePanel(settings: settings, hotkeys: shortcuts, navigation: CaptureNavigation(canRepeat: true), updater: updater, banner: true,
                                    hasLast: true, hasSample: true, pinCount: 0, locked: false, perform: { _ in })
            try await snapshot(menu, dark ? "Menu-Update-Dark" : "Menu-Update", updateSize.width, updateSize.height, folder, dark: dark)
        }
        let page = try SamplePages.order()
        let (item, _) = try library.files.saveImage(page, kind: .window, title: "Order 20418")
        library.add(item)
        let model = ImageModel(original: page, item: item, files: library.files, document: Artwork(), pin: { _ in }, recognize: { _ in }, notice: { _ in })
        if screens == nil { try await gestureSmokeTest(model) }
        try await sheet(RenameSheet(name: item.title, save: { _ in }, cancel: {}), "Rename", in: folder)
        try await sheet(OutputSizeSheet(model: model), "Resize", in: folder)
        let note = Mark(tool: .text, start: .zero, end: .zero, text: "Add the release date here.")
        try await sheet(CaptionEditor(initial: note, save: { _ in }, cancel: {}), "Text-Annotation", in: folder, dark: true)
        let marks = SamplePages.marks()
        let point = marks.last!
        model.defaults = point.style
        model.document.marks = marks
        model.document.style.set(.dawn)
        model.document.style.shadow = 22
        model.frameTab = true
        try await snapshot(ImageEditor(model: model), "Image-Editor", 1136, 736, folder)
        model.frameTab = false
        model.document.style.set(.none)
        model.selected = point.id
        try await snapshot(ImageEditor(model: model), "Markup", 1136, 736, folder)
        try await snapshot(ImageEditor(model: model), "Markup-Compact", 905, 505, folder, dark: true)
        model.selected = nil
        try await snapshot(ImageEditor(model: model), "Markup-Default", 1136, 736, folder, dark: true)
        perms.canCapture = true
        try await snapshot(Welcome(permissions: perms, settings: settings, perform: { _ in }, open: {}, done: {}, example: {}), "Welcome", Welcome.size.width, Welcome.size.height, folder)
        try await snapshot(Welcome(permissions: perms, settings: settings, perform: { _ in }, open: {}, done: {}, example: {}), "Welcome-Dark", Welcome.size.width, Welcome.size.height, folder, dark: true)
        perms.canCapture = false
        perms.requested = true
        try await snapshot(Welcome(permissions: perms, settings: settings, perform: { _ in }, open: {}, done: {}, example: {}), "Permission", Welcome.size.width, Welcome.size.height, folder, dark: true)
        try await snapshot(RecordSetup(settings: settings, choose: {}, cancel: {}), "Record", RecordSetup.size.width, RecordSetup.size.height, folder)
        settings.value.record.source = .window
        settings.value.record.macAudio = true
        try await snapshot(RecordSetup(settings: settings, choose: {}, cancel: {}), "Record-Dark", RecordSetup.size.width, RecordSetup.size.height, folder, dark: true)
        settings.value.record = RecordingOptions()
        try await snapshot(SettingsView(settings: settings, hotkeys: shortcuts, permissions: perms, updater: updater), "Settings", SettingsView.size.width, SettingsView.size.height, folder)
        for (page, name) in [(1, "Shortcuts"), (2, "Recording-Settings"), (3, "Privacy")] {
            try await snapshot(SettingsView(settings: settings, hotkeys: shortcuts, permissions: perms, updater: updater, startingPage: page), name, SettingsView.size.width, SettingsView.size.height, folder, dark: page == 2)
        }
        if screens == nil || screens?.contains("Settings-Compact") == true {
            settings.value.corner = .topLeft
            settings.value.autoSave = true
            try await snapshot(SettingsView(settings: settings, hotkeys: shortcuts, permissions: perms, updater: updater), "Settings-Compact", 488, 460, folder, dark: true)
            settings.value = Preferences()
        }
        try await snapshot(CapturePreview(item: item, thumbnail: page.ns, source: library.files.source(item), actions: noActions, close: {}, hover: { _ in }),
                           "Quick-Preview", CapturePreview.width, CapturePreview.height(for: page.size), folder)
        if screens == nil || screens?.isDisjoint(with: ["History", "History-Dark", "History-Compact", "History-Short"]) == false {
            try await historySamples(at: path, output: folder, settings: settings, annotated: model.document.render(page))
        }
        if let screens, screens.isDisjoint(with: ["Video-Editor", "Video-Editor-Dark", "Clip", "Cursor-Compact", "Layers", "Export", "Export-GIF", "Audio", "Canvas", "Zoom-Compact", "Timeline-Detail"]) { return }
        let videoURL = path.appendingPathComponent("Source.mp4")
        let track = try await SamplePages.movie(to: videoURL)
        let video = try await library.files.saveMovie(videoURL, title: "Launch week", pointerData: JSONEncoder().encode(track), options: settings.value.record)
        library.add(video)
        let source = try await VideoAsset.open(library.files.source(video))
        let project = try SamplePages.timeline(length: source.duration, track: track, options: settings.value.record)
        let studio = StudioModel(item: video, files: library.files, source: source, pointer: track, project: project, notice: { _ in }, still: { _ in })
        let recipe = try await MoviePipeline.make(source: source, project: project, pointer: track, edge: 1800, fps: 30)
        if CommandLine.arguments.contains("--demo") {
            let sampleProject = folder.appendingPathComponent("Walkthrough.framewell", isDirectory: true)
            let files = ProjectFiles(library: library.files)
            try files.save(video, snapshot: .movie(project), at: sampleProject)
            let check = try await files.open(sampleProject)
            guard try library.files.loadEdits(MovieProject.self, for: check) == project else { throw UserFailure("Sample project failed to reopen") }
            try library.files.remove(check)
            try Bitmap.encode(SamplePages.welcome()).write(to: folder.appendingPathComponent("sample.png"))
            let demo = folder.appendingPathComponent("Walkthrough.mp4")
            try await recipe.export(to: demo, options: VideoExportOptions()) { _ in }
            let encoded = try await VideoAsset.open(demo)
            guard encoded.audio.isEmpty, abs(encoded.duration - source.duration) < 0.04 else { throw UserFailure("Sample export mismatch") }
            log("Editable example and \(encoded.duration) s silent export, \(encoded.size.pixels), verified")
        }
        studio.previewImage = try await recipe.still(at: 3.6)
        studio.position = 3.6
        studio.clipID = project.clips[0].id
        studio.panel = .zoom
        studio.zoomID = project.zooms[1].id
        studio.thumbnails = try await source.thumbnails(count: 16).map(\.ns)
        studio.start()
        try await Task.sleep(for: .milliseconds(500))
        if CommandLine.arguments.contains("--site") {
            try await siteAssets(studio: studio, recipe: recipe, folder: folder)
            studio.position = 3.6
            studio.previewImage = try await recipe.still(at: 3.6)
        }
        if screens == nil { try await playerSurface(studio) }
        try await snapshot(StudioView(model: studio), "Video-Editor", 1210, 805, folder)
        try await snapshot(StudioView(model: studio), "Video-Editor-Dark", 1210, 805, folder, dark: true)
        try await snapshot(StudioView(model: studio), "Zoom-Compact", 875, 615, folder)
        studio.panel = .clip
        try await snapshot(StudioView(model: studio), "Clip", 1050, 735, folder, dark: true)
        studio.panel = .cursor
        try await snapshot(StudioView(model: studio), "Cursor-Compact", 875, 615, folder, dark: true)
        studio.panel = .overlay
        studio.clipID = project.clips[1].id
        studio.position = 4.28
        studio.previewImage = try await recipe.still(at: 4.28)
        try await snapshot(StudioView(model: studio), "Layers", 1050, 735, folder)
        studio.clipID = project.clips[0].id
        studio.position = 3.6
        studio.previewImage = try await recipe.still(at: 3.6)
        studio.panel = .canvas
        try await snapshot(StudioView(model: studio), "Canvas", 1210, 805, folder, dark: true)
        if screens == nil || screens?.contains("Timeline-Detail") == true {
            var detailed = project
            detailed.frame.set(.haze)
            detailed.frame.padding = 13
            detailed.frame.corner = 2
            let editor = StudioModel(item: video, files: library.files, source: source, pointer: track, project: detailed, notice: { _ in }, still: { _ in })
            let render = try await MoviePipeline.make(source: source, project: detailed, pointer: track, edge: 1800, fps: 30)
            editor.position = 4.28
            editor.clipID = detailed.clips[1].id
            editor.previewImage = try await render.still(at: editor.position)
            editor.thumbnails = studio.thumbnails
            editor.timelineZoom = 2
            editor.panel = .cursor
            try await snapshot(StudioView(model: editor), "Timeline-Detail", 1210, 805, folder, dark: true)
            editor.close()
        }
        try await snapshot(ExportPanel(model: studio), "Export", ExportPanel.size.width, ExportPanel.size.height, folder)
        studio.exportOptions.format = .gif
        try await snapshot(ExportPanel(model: studio), "Export-GIF", ExportPanel.size.width, ExportPanel.size.height, folder, dark: true)
        studio.exportOptions.format = .mp4
        if let screens, screens.isDisjoint(with: ["Audio"]) { studio.close(); return }
        if let error = studio.error { throw UserFailure(error) }
        guard studio.previewReady else { throw UserFailure("No player item ready") }
        studio.seek(3.3)
        studio.play()
        try await Task.sleep(for: .milliseconds(820))
        log("Player at \(studio.position) of \(studio.duration)")
        guard studio.position > 3.5 else { throw UserFailure("Playback did not advance.") }
        studio.pause()
        studio.player.isMuted = true
        let tone = path.appendingPathComponent("Sample audio.wav")
        try Fixture.testSignal(tone, duration: 5.6, varyingAmplitude: true)
        studio.seek(1.24)
        await studio.importAudio(tone)
        guard let sound = studio.sound else { throw UserFailure("Sample audio import failed") }
        studio.soundBinding(\.fades.fadeIn).wrappedValue = 0.4
        studio.soundBinding(\.fades.fadeOut).wrappedValue = 0.7
        studio.seek(4.28)
        try await Task.sleep(for: .milliseconds(550))
        guard let bins = studio.waveforms[sound.file.id], bins.count > 0 else { throw UserFailure("No waveform generated") }
        try await snapshot(StudioView(model: studio), "Audio", 1210, 805, folder, dark: true)
        guard studio.error == nil else { throw UserFailure(studio.error!) }
        log("Local audio import and waveform verified")
        studio.close()
        let name = NSPasteboard.Name("Framewell.Tests." + UUID().uuidString)
        let pasteboard = NSPasteboard(name: name)
        defer { pasteboard.releaseGlobally() }
        let isolated = Library(LibraryFiles(root: path.appendingPathComponent("TestHistory")))
        let receiver = FramewellApp(settings: settings, library: isolated, screenshotPasteboard: pasteboard)
        try await receiver.receive(sample, kind: .area)
        defer { receiver.previews.close() }
        guard let active = receiver.previews.capture, isolated.items == [active], settings.value.days == 7,
              let png = pasteboard.data(forType: .png), pasteboard.data(forType: .tiff) != nil else {
            throw UserFailure("Missing preview, history entry or clipboard representation")
        }
        let url = isolated.files.source(active)
        let provider = dragProvider(url)
        let dragged: Data = try await withCheckedThrowingContinuation { continuation in
            provider.loadFileRepresentation(forTypeIdentifier: UTType.png.identifier) { file, error in
                do {
                    guard let file else { throw error ?? UserFailure("No file on drag") }
                    continuation.resume(returning: try Data(contentsOf: file))
                } catch { continuation.resume(throwing: error) }
            }
        }
        receiver.previews.close()
        guard png == dragged, try Data(contentsOf: url) == dragged else { throw UserFailure("Dragged PNG changed") }
        log("Default capture workflow verified. Preview and seven-day history agree with the clipboard and drag payload.")
        let recognized = try await Task.detached { try Bitmap.text(in: sample) }.value
        guard recognized.localizedCaseInsensitiveContains("Project") else { throw UserFailure("OCR didn't find project heading.") }
        log("Private pasteboard includes PNG and TIFF. Vision read \(recognized.count) characters.")
    }

    /// An updater that has found a release, without a network request.
    private static func sampleUpdater(_ store: UserDefaults) async throws -> Updater {
        let release = Data("""
        {"tag_name": "v9.0.0", "html_url": "https://example.com", "assets": [
          {"name": "Framewell.zip", "browser_download_url": "https://example.com/Framewell.zip", "digest": "sha256:0"}]}
        """.utf8)
        store.set(false, forKey: "AutomaticUpdates")
        let package = UpdatePackage(installed: Bundle.main.bundleURL, team: "", workspace: URL.temporaryDirectory.appending(path: "Framewell-no-update"))
        let updater = Updater(store: store, package: package) { _ in release }
        await updater.check()
        return updater
    }

    static let noActions = CaptureActions(edit: { _ in }, copy: { _ in }, save: { _ in }, pin: { _ in }, text: { _ in }, remove: { _ in })

    static func playerSurface(_ studio: StudioModel) async throws {
        let still = studio.previewImage
        studio.previewImage = nil
        let frame = CGRect(x: -25_000, y: -25_000, width: 720, height: 460)
        let window = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let host = NSHostingView(rootView: MovieStage(model: studio))
        host.sizingOptions = []
        window.contentView = host
        window.setFrame(frame, display: true)
        window.orderBack(nil)
        defer { window.close(); studio.previewImage = still }
        func surface(_ view: NSView) -> AVPlayerLayer? {
            if let movie = view.layer as? AVPlayerLayer { return movie }
            for child in view.subviews { if let found = surface(child) { return found } }
            return nil
        }
        for _ in 0..<40 {
            try await Task.sleep(for: .milliseconds(75))
            if let player = surface(host), player.isReadyForDisplay && player.videoRect.width > 100 {
                log("Native AVPlayerLayer is ready for display at \(player.videoRect.size.pixels)")
                return
            }
        }
        let layer = surface(host)
        throw UserFailure("Player surface unavailable. Layer \(layer != nil), bounds \(layer?.bounds ?? .zero), ready \(layer?.isReadyForDisplay ?? false)")
    }

    nonisolated static func interface(_ c: CGContext, time: CGFloat) {
        func fill(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ hex: Int, r: CGFloat = 0) {
            c.setFillColor(Ink(hex).cg)
            c.rounded(CGRect(x: x, y: y, width: w, height: h), r)
            c.fillPath()
        }
        func label(_ str: String, _ x: CGFloat, _ y: CGFloat, _ sz: CGFloat = 24, _ color: Int = 0x222832, _ weight: Bool = false) {
            c.label(str, at: .init(x: x, y: y), size: sz, color: Ink(color).cg, bold: weight)
        }
        fill(0, 0, 1440, 900, 0xFFFFFF)
        fill(0, 0, 310, 900, 0xF6F5F2)
        for (i, color) in [0xF16D60, 0xF5C358, 0x64C479].enumerated() { fill(27 + CGFloat(i) * 31, 26, 19, 19, color, r: 10) }
        fill(30, 105, 47, 47, 0x161613, r: 9)
        label("N", 43, 112, 28, 0xFFFFFF, true)
        label("Northstar", 96, 111, 29, 0x161613, true)
        for (i, name) in ["Inbox", "My tasks", "Projects", "Calendar", "Reports"].enumerated() {
            let y = 229 + CGFloat(i) * 68
            if i == 2 { fill(15, y - 16, 280, 58, 0xE1E7FF, r: 9) }
            let color = i == 2 ? 0x173FEA : 0x595953
            fill(38, y + 2, 22, 22, color, r: i == 1 ? 11 : 5)
            fill(43, y + 7, 12, 12, i == 2 ? 0xE1E7FF : 0xF6F5F2, r: i == 1 ? 8 : 2)
            label(name, 82, y - 3, 24, color, i == 2)
        }
        label("Projects   /   Launch", 370, 54, 23, 0x6F6F69)
        label("Launch checklist", 370, 167, 49, 0x161613, true)
        fill(1186, 176, 175, 52, 0x173FEA, r: 9)
        label("+  Add task", 1208, 188, 24, 0xFFFFFF, true)
        label("Progress", 371, 287, 22, 0x666662, true)
        fill(370, 332, 990, 14, 0xEDEDE9, r: 7)
        let fraction = 0.36 + time * 0.5
        fill(370, 332, 990 * fraction, 14, 0x2447E7, r: 7)
        label("\(Int(fraction * 100))%", 1308, 287, 22, 0x2447E7, true)
        for (i, task) in ["Review onboarding flow", "Update release notes", "Record a product demo", "Check the help center", "Publish release"].enumerated() {
            let y = 414 + CGFloat(i) * 91
            fill(370, y, 990, 1, 0xDEDED8)
            let done = CGFloat(i + 1) / 5 <= fraction
            fill(380, y + 30, 31, 31, done ? 0x2447E7 : 0xCBD1DC, r: 16)
            if done {
                c.setStrokeColor(Ink.white.cg)
                c.setLineCap(.round)
                c.setLineWidth(3)
                c.move(to: CGPoint(x: 388, y: y + 46)); c.addLine(to: CGPoint(x: 393, y: y + 51))
                c.addLine(to: CGPoint(x: 403, y: y + 40)); c.strokePath()
            } else { fill(383, y + 33, 25, 25, 0xFFFFFF, r: 14) }
            label(task, 438, y + 30, 26, 0x292925)
            let color = [0xE7E0FF, 0xFFE1CD, 0xD6F0FA, 0xF3EDCD, 0xFFE0E5][i]
            fill(1190, y + 21, 48, 48, color, r: 24)
            label(["LA", "ER", "JP", "KT", "SC"][i], 1201, y + 34, 18, 0x333E56, true)
            label("Jul \(10 + i)", 1271, y + 32, 23, 0x73736F)
        }
    }

    static func menuSmokeTest() async throws {
        guard let app = NSApp.delegate as? FramewellApp else { throw UserFailure("No app delegate") }
        app.mainMenu()
        app.configureStatusItem()
        defer { app.shortcuts.clear(); NSStatusBar.system.removeStatusItem(app.status) }
        let menu = app.statusMenu
        guard app.status.button?.image != nil, app.status.button?.action == #selector(FramewellApp.showCapturePanel(_:)) else { throw UserFailure("Missing status item") }
        app.menuNeedsUpdate(menu)
        guard menu.items.contains(where: { $0.title == "Capture Area" }), menu.items.contains(where: { $0.title == "Record Screen…" }) else { throw UserFailure("Missing menu actions") }
        guard let project = app.sampleProject, menu.items.contains(where: { $0.title == "Try Sample Video" }) else { throw UserFailure("Missing bundled project") }
        let temp = URL.temporaryDirectory.appending(path: "Framewell-Example-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: temp) }
        let files = LibraryFiles(root: temp)
        let demo = try await ProjectFiles(library: files).open(project)
        guard let edits = try files.loadEdits(MovieProject.self, for: demo), edits.zooms.count == 3, edits.clips.count == 2 else {
            throw UserFailure("The bundled project did not restore")
        }
        log("Bundled sample restored with \(edits.zooms.count) zooms and \(edits.clips.count) clips")
        var fired: CaptureAction?
        app.shortcuts.setup { fired = $0 }
        app.shortcuts.register(Preferences())
        log("Menu bar item and \(menu.items.count) commands, shortcut conflicts \(app.shortcuts.conflicts.map(\.rawValue))")
        // Route an event inside this test process only. No input reaches other apps.
        var event: EventRef?
        var key = EventHotKeyID(signature: 0x46574C4C, id: UInt32(CaptureAction.allCases.firstIndex(of: .history)!))
        guard CreateEvent(nil, OSType(kEventClassKeyboard), UInt32(kEventHotKeyPressed), 0, 0, &event) == noErr,
              let event else { throw UserFailure("Couldn't create test event") }
        defer { ReleaseEvent(event) }
        guard SetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), MemoryLayout<EventHotKeyID>.size, &key) == noErr,
              SendEventToEventTarget(event, GetApplicationEventTarget()) == noErr else { throw UserFailure("Shortcut dispatch failed") }
        try await Task.sleep(for: .milliseconds(40))
        guard fired == .history else { throw UserFailure("The event reached the wrong action") }
        log("History shortcut event routed correctly")
    }

    static func gestureSmokeTest(_ model: ImageModel) async throws {
        let size = CGSize(width: 824, height: 550)
        let win = NSWindow(contentRect: size.rect, styleMask: .borderless, backing: .buffered, defer: false)
        win.isReleasedWhenClosed = false
        defer { win.close() }
        let canvas = ImageCanvas(model: model)
        win.contentView = canvas
        win.setContentSize(size)
        win.setFrameOrigin(CGPoint(x: -25000, y: -25000))
        win.orderBack(nil)
        func gesture(_ a: CGPoint, _ b: CGPoint) {
            func event(_ type: NSEvent.EventType, _ point: CGPoint) -> NSEvent {
                NSEvent.mouseEvent(with: type, location: canvas.convert(point, to: nil), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                   windowNumber: win.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
            }
            canvas.mouseDown(with: event(.leftMouseDown, a))
            canvas.mouseDragged(with: event(.leftMouseDragged, b))
            canvas.mouseUp(with: event(.leftMouseUp, b))
        }
        model.choose(.box)
        gesture(CGPoint(x: 144, y: 156), CGPoint(x: 391, y: 262))
        guard let first = model.mark, first.rect.width > 400 && first.rect.height > 100 else { throw UserFailure("Canvas drawing failed") }
        model.choose(.select)
        gesture(CGPoint(x: 200, y: 190), CGPoint(x: 248, y: 226))
        guard let moved = model.mark, moved.rect.minX > first.rect.minX + 60 else { throw UserFailure("Moving a selection failed") }
        model.choose(.crop)
        gesture(CGPoint(x: 66, y: 90), CGPoint(x: 585, y: 390))
        model.applyCrop()
        guard model.document.crop != nil, model.size.width < model.original.size.width else { throw UserFailure("Crop failed") }
        model.undo(); model.undo(); model.undo()
        guard model.document.marks.isEmpty && model.document.crop == nil else { throw UserFailure("Undo failed") }
        model.choose(.arrow)
        log("Canvas draw, selection, move, crop and undo verified")
    }

    static func ownWindow(_ folder: URL) async throws {
        let frame = CGRect(x: 45, y: 100, width: 480, height: 300)
        let testWindow = NSWindow(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
        testWindow.isReleasedWhenClosed = false
        let view = NSImageView()
        view.imageScaling = .scaleProportionallyUpOrDown
        view.image = Bitmap.draw(.init(width: 1440, height: 900)) { interface($0, time: 0.25) }?.ns
        testWindow.contentView = view
        testWindow.setFrame(frame, display: true)
        testWindow.orderBack(nil)
        defer { testWindow.close() }
        try await Task.sleep(for: .milliseconds(350))
        log("Screen permission at preflight: \(CGPreflightScreenCaptureAccess())")
        let shareable = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        log("NS screens \(NSScreen.screens.map { $0.displayID }), test screen \(testWindow.screen?.displayID ?? 0), SC displays \(shareable.displays.map { $0.displayID }), matched own window \(shareable.windows.contains { $0.windowID == CGWindowID(testWindow.windowNumber) })")
        guard let window = shareable.windows.first(where: { $0.windowID == CGWindowID(testWindow.windowNumber) }),
              let screen = testWindow.screen else {
            throw UserFailure("Could not identify our test window. Found \(shareable.windows.count) windows and \(shareable.displays.count) displays.")
        }
        let source = CaptureSource(screen: screen, filter: SCContentFilter(desktopIndependentWindow: window), region: frame.size.rect, window: window)
        let capture = try await source.capture()
        try Bitmap.encode(capture).write(to: folder.appendingPathComponent("Window-Capture.png"))
        let result = try await Task.detached { try Bitmap.text(in: capture) }.value
        guard result.contains("Launch") else { throw UserFailure("Fixture not readable in captured window") }
        log("Captured own window \(capture.size.pixels). OCR matched.")
        // Restrict the display stream to this one generated window. Never
        // include the user's other apps, menu bar, wallpaper or desktop.
        if let display = shareable.displays.first(where: { $0.displayID == screen.displayID }) {
            let onlyThisWindow = SCContentFilter(display: display, including: [window])
            onlyThisWindow.includeMenuBar = false
            let local = window.frame.offsetBy(dx: -source.displayFrame.minX, dy: -source.displayFrame.minY)
            let area = CGRect(x: local.minX + 85, y: local.minY + 28, width: 260, height: 85)
            let target = CaptureSource(screen: screen, filter: onlyThisWindow, region: area, window: nil)
            let region = try await target.capture()
            let text = try await Task.detached { try Bitmap.text(in: region) }.value
            guard region.size == target.size, text.contains("Launch") else { throw UserFailure("Area capture failed the crop or OCR check.") }
            log("Area capture limited to the test window \(region.size.pixels), OCR matched")
            try Bitmap.encode(region).write(to: folder.appendingPathComponent("Area-Capture.png"))
        }
        var options = RecordingOptions()
        options.trackPointer = false
        options.cursor = false
        options.source = .window
        let recorder = try Recorder(target: source, options: options, directory: folder)
        let simulation = Task {
            for i in 0...40 {
                try await Task.sleep(for: .milliseconds(75))
                view.image = Bitmap.draw(.init(width: 1440, height: 900)) { interface($0, time: CGFloat(i) / 40) }?.ns
            }
            recorder.stop()
        }
        defer { simulation.cancel() }
        let video = try await recorder.run()
        let asset = try await VideoAsset.open(video.url)
        guard asset.duration > 1, asset.audio.isEmpty else { throw UserFailure("Unexpected screen recording output.") }
        log("Window recording verified: \(asset.size.pixels), \(asset.duration) s, no audio")
        let dest = folder.appendingPathComponent("Window-Recording.mp4")
        try? FileManager.default.removeItem(at: dest)
        try FileManager.default.moveItem(at: video.url, to: dest)
        try await exercisePause(source: source, options: options, view: view, folder: folder)
        try await exerciseScroll(source: source, size: capture.size, view: view)
    }

    static func exercisePause(source: CaptureSource, options: RecordingOptions, view: NSImageView, folder: URL) async throws {
        let session = RecordingSession(screen: nil) { try Recorder(target: source, options: options, directory: folder) }
        let writer = Task { try await session.run() }
        defer { session.stop() }
        func wait(for phase: RecordingSession.Phase) async throws {
            for _ in 0..<320 {
                if session.phase == phase { return }
                if session.phase == .finished { _ = try await writer.value; break }
                try await Task.sleep(for: .milliseconds(50))
            }
            throw UserFailure("Could not reach \(phase) during recording, stopped at \(session.phase)")
        }
        for section in 0...1 {
            try await wait(for: .running)
            for i in 0..<16 {
                view.image = Bitmap.draw(.init(width: 1440, height: 900)) { interface($0, time: CGFloat(i + section * 16) / 32) }?.ns
                try await Task.sleep(for: .milliseconds(80))
            }
            if section == 0 {
                session.pause()
                try await wait(for: .paused)
                try await Task.sleep(for: .milliseconds(950))
                session.resume()
            }
        }
        session.stop()
        let movie = try await writer.value
        let video = try await VideoAsset.open(movie.url)
        guard video.duration > 1.6, video.duration < 3.6, video.audio.isEmpty else {
            throw UserFailure("Unexpected joined duration \(video.duration) or unexpected sound")
        }
        let gen = AVAssetImageGenerator(asset: video.asset)
        let a = try await gen.image(at: .framewell(0.2)).image
        let b = try await gen.image(at: .framewell(video.duration - 0.2)).image
        guard try Bitmap.encode(a) != Bitmap.encode(b) else { throw UserFailure("Recording did not advance") }
        let output = folder.appendingPathComponent("Resumed.mp4")
        try? FileManager.default.removeItem(at: output)
        try FileManager.default.moveItem(at: movie.url, to: output)
        log("Two live recording sections joined, \(video.duration) s. Playback verified on both sides of the pause.")
    }

    static func exerciseScroll(source: CaptureSource, size: CGSize, view: NSImageView) async throws {
        let step = 113
        let count = 4
        let full = CGSize(width: size.width, height: size.height + CGFloat(step * count))
        guard let page = Bitmap.draw(full, body: { c in
            c.setFillColor(Ink.white.cg)
            c.fill(full.rect)
            for i in 0..<Int(full.height / 38) {
                let y = CGFloat(i * 38) + 7
                c.setFillColor(Ink(0x00A97C + 41431 * i).cg)
                c.fill(CGRect(x: 25, y: y, width: 25, height: 25))
                c.label("Generated example · \(i + 1) · review item \(i * 319 + 22)", at: CGPoint(x: 70, y: y),
                        size: 19, color: Ink.black.cg)
            }
        }) else { throw UserFailure("Couldn't draw the scrolling sample.") }
        func read(_ i: Int) async throws -> CGImage {
            view.image = page.cropping(to: size.rect.offsetBy(dx: 0, dy: CGFloat(i * step)))?.ns
            view.window?.displayIfNeeded()
            try await Task.sleep(for: .milliseconds(260))
            return try await source.capture()
        }
        var join = try await ScrollJoiner(read(0), axis: .down)
        for i in 1...count {
            let change = join.append(try await read(i))
            guard change == .added(step) else { throw UserFailure("Expected \(step) pixels in window sample \(i), got \(change).") }
        }
        let output = try join.finish()
        guard output.size == full else { throw UserFailure("Incorrect stitched size") }
        log("Live scroll sample \(output.size.pixels) from five frames of our own window")
    }
}
#endif
