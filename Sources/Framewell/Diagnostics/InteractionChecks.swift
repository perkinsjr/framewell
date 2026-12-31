#if DEBUG
import AppKit
import SwiftUI
import Quartz

extension Inspection {
    /// Send events directly to a generated AppKit window. Nothing is posted
    /// to the global event queue or to a user application.
    private static func click(_ point: CGPoint, in window: NSWindow, dragTo end: CGPoint? = nil) async throws {
        guard let view = window.contentView else { throw UserFailure("Test window has no content.") }
        func event(_ type: NSEvent.EventType, at p: CGPoint) -> NSEvent {
            let local = view.isFlipped ? p : CGPoint(x: p.x, y: view.bounds.height - p.y)
            return NSEvent.mouseEvent(with: type, location: view.convert(local, to: nil), modifierFlags: [],
                                      timestamp: ProcessInfo.processInfo.systemUptime,
                                      windowNumber: window.windowNumber, context: nil,
                                      eventNumber: 1, clickCount: 1, pressure: type == .leftMouseUp ? 0 : 0.5)!
        }
        let down = event(.leftMouseDown, at: point)
        if let end {
            window.sendEvent(down)
            try await Task.sleep(for: .milliseconds(44))
            window.sendEvent(event(.leftMouseDragged, at: end))
            try await Task.sleep(for: .milliseconds(44))
            window.sendEvent(event(.leftMouseUp, at: end))
        } else {
            NSApp.postEvent(event(.leftMouseUp, at: point), atStart: true)
            window.sendEvent(down)
        }
        try await Task.sleep(for: .milliseconds(120))
    }

    private static func checkWindow<V: View>(_ view: V, size: CGSize, as id: String? = nil) async throws -> NSWindow {
        // Editors and history put controls in the title bar, so check those
        // through the same window configuration the app uses.
        let window: NSWindow
        if let id {
            window = WindowHub.makeWindow(id: id, title: "Check", size: size, resizable: true, body: view)
        } else {
            window = NSWindow(contentRect: size.rect, styleMask: [.titled, .closable], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            let host = NSHostingView(rootView: view.tint(.brand))
            host.sizingOptions = []
            window.contentView = host
            window.setContentSize(size)
        }
        window.hidesOnDeactivate = false
        window.setFrameOrigin(CGPoint(x: -25000, y: -25000))
        window.makeKeyAndOrderFront(nil)
        try await Task.sleep(for: .milliseconds(200))
        return window
    }

    private static func key(_ code: UInt16, in window: NSWindow) -> NSEvent {
        NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
                         timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                         context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: code)!
    }

    static func uiCheck() async throws {
        guard let app = NSApp.delegate as? FramewellApp else { throw UserFailure("Missing app delegate") }
        let suite = "app.framewell.ui." + UUID().uuidString
        let swatch = UserDefaults(suiteName: suite)!
        defer { swatch.removePersistentDomain(forName: suite) }
        let settings = Settings(store: swatch)
        app.mainMenu()
        app.configureStatusItem()
        defer { app.dismissCapturePanel(); NSStatusBar.system.removeStatusItem(app.status) }
        guard let button = app.status.button else { throw UserFailure("No menu bar button") }
        try await Task.sleep(for: .milliseconds(600))
        button.performClick(nil)
        try await Task.sleep(for: .milliseconds(200))
        guard app.capturePopover.isShown, let statusWindow = app.capturePopover.contentViewController?.view.window else {
            throw UserFailure("Menu bar button failed to present the capture panel")
        }
        guard app.handlePanelKey(key(125, in: statusWindow)), app.captureNavigation?.selected == .area,
              app.handlePanelKey(key(124, in: statusWindow)), app.captureNavigation?.selected == .window,
              app.handlePanelKey(key(53, in: statusWindow)) else { throw UserFailure("Arrow or escape handling failed") }
        try await Task.sleep(for: .milliseconds(170))
        guard !app.capturePopover.isShown else { throw UserFailure("Menu stayed open after Escape.") }
        log("Status button opened the popover. Down, Right and Escape reached the correct commands.")

        var selectedAction: CaptureAction?
        let panel = CapturePanel(settings: settings, hotkeys: Shortcuts(), navigation: CaptureNavigation(canRepeat: true),
                                 updater: app.updater, banner: false,
                                 hasLast: true, hasSample: true, pinCount: 0, locked: false) {
            if case .capture(let action) = $0 { selectedAction = action }
        }
        let panelWindow = try await checkWindow(panel, size: CapturePanel.size(canRepeat: true))
        defer { panelWindow.close() }
        let order: [CaptureAction] = [.area, .window, .display, .recording, .scroll, .text, .delayed, .repeatArea, .history]
        for (row, action) in order.enumerated() {
            selectedAction = nil
            try await click(CGPoint(x: 140, y: 60 + 32 * CGFloat(row) + (row >= 4 ? 11 : 0) + (row == 8 ? 11 : 0)), in: panelWindow)
            guard action == selectedAction else { throw UserFailure("Expected \(action.rawValue), got \(selectedAction?.rawValue ?? "nothing")") }
        }
        log("All nine capture menu rows received their own click.")
        let setup = RecordSetup(settings: settings, choose: {}, cancel: {})
        let recordingWindow = try await checkWindow(setup, size: RecordSetup.size)
        defer { recordingWindow.close() }
        for (x, kind) in [(373, SourceKind.display), (86, .area), (230, .window)] {
            try await click(CGPoint(x: x, y: 88), in: recordingWindow)
            guard settings.value.record.source == kind else { throw UserFailure("Wrong recording source") }
        }
        try await click(CGPoint(x: 412, y: 168), in: recordingWindow)
        guard settings.value.record.source == .window, settings.value.record.mic, !settings.value.record.macAudio else {
            throw UserFailure("Source or microphone setting did not toggle.")
        }
        try await click(CGPoint(x: 412, y: 168), in: recordingWindow)
        guard !settings.value.record.mic else { throw UserFailure("Microphone toggle did not turn off.") }
        log("Recording source and microphone switch hit tests passed with isolated preferences.")
        let settingsWindow = try await checkWindow(SettingsView(settings: settings, hotkeys: Shortcuts(), permissions: Permissions(), updater: app.updater), size: SettingsView.size)
        defer { settingsWindow.close() }
        try await click(CGPoint(x: 226, y: 389), in: settingsWindow)
        guard settings.value.corner == .topLeft else { throw UserFailure("Corner control failed") }
        try await click(CGPoint(x: 334, y: 447), in: settingsWindow)
        guard settings.value.corner == .bottomRight else { throw UserFailure("Corner reset failed") }
        log("Both preview-corner changes reached the settings model.")
        try await checkWelcome(settings)
        try await checkFloatingPanels()
        try await checkHistory(settings)
        try await checkEditing()
    }

    private static func checkWelcome(_ settings: Settings) async throws {
        let permissions = Permissions()
        permissions.canCapture = true
        var choices: [CaptureAction] = []
        var footer: [String] = []
        var edited: CGImage?
        let board = NSPasteboard(name: .init("Framewell.Welcome." + UUID().uuidString))
        defer { board.releaseGlobally() }
        let welcome = Welcome(permissions: permissions, settings: settings, perform: { choices.append($0) },
                              open: { footer.append("open") }, done: { footer.append("done") }, example: { footer.append("sample") },
                              editSelection: { edited = $0 }, pasteboard: board)
        let window = try await checkWindow(welcome, size: Welcome.size)
        defer { window.close() }
        guard permissions.canCapture else { throw UserFailure("Test access changed during setup.") }
        for x in [95, 235] { try await click(CGPoint(x: x, y: 365), in: window) }
        for x in [78, 193, 320, 805] { try await click(CGPoint(x: x, y: 460), in: window) }
        guard choices == [.area, .recording, .history], footer == ["open", "sample", "done"] else {
            throw UserFailure("Unexpected welcome actions \(choices), \(footer).")
        }
        log("Welcome capture actions, Open file, Try sample and Done fired in order.")
        guard let image = BrandAssets.sample, let start = SampleCrop().crop(image) else {
            throw UserFailure("The bundled sample picture is missing or has the wrong dimensions.")
        }
        try await click(CGPoint(x: 652, y: 160), in: window, dragTo: CGPoint(x: 628, y: 173))
        try await click(CGPoint(x: 627, y: 360), in: window)
        guard let moved = edited, moved.size == start.size, try Bitmap.encode(moved) != Bitmap.encode(start) else {
            throw UserFailure("Dragging the sample did not change the selected pixels.")
        }
        try await click(CGPoint(x: 790, y: 297), in: window, dragTo: CGPoint(x: 737, y: 254))
        try await click(CGPoint(x: 627, y: 360), in: window)
        guard let cropped = edited, cropped.width < moved.width, cropped.height < moved.height else {
            throw UserFailure("The bottom-right sample handle did not resize the selection.")
        }
        try await click(CGPoint(x: 702, y: 360), in: window)
        guard try board.data(forType: .png) == Bitmap.encode(cropped), board.data(forType: .tiff) != nil else {
            throw UserFailure("The copied crop differs from the image passed to the editor.")
        }
        try await click(CGPoint(x: 569, y: 360), in: window)
        try await click(CGPoint(x: 627, y: 360), in: window)
        guard let reset = edited, try Bitmap.encode(reset) == Bitmap.encode(start) else {
            throw UserFailure("Reset did not restore the sample.")
        }
        log("Sample moved and resized. Copy and Edit matched at \(cropped.size.pixels) and Reset restored the original.")
    }

    private static func checkFloatingPanels() async throws {
        let origin = CGPoint(x: -25000, y: -25000)
        let image = Bitmap.draw(CGSize(width: 1440, height: 900)) { interface($0, time: 0.6) }!
        let item = Capture(title: "Temporary preview", kind: .window, size: image.size)
        let destination = CGRect(origin: origin, size: .init(width: CapturePreview.width, height: CapturePreview.height(for: image.size)))
        var actions = noActions
        var opened: Capture?
        var dismissed = false
        actions.edit = { opened = $0 }
        let view = CapturePreview(item: item, thumbnail: image.ns, source: URL.temporaryDirectory.appendingPathComponent(item.fileName),
                                  actions: actions, close: { dismissed = true }, hover: { _ in })
        let preview = floatingPanel(view: view, frame: destination, level: .statusBar, animateEntry: true)
        defer { preview.close() }
        try await Task.sleep(for: .milliseconds(90))
        guard abs(preview.frame.minY - destination.minY) < 1, preview.alphaValue > 0.99 else {
            throw UserFailure("Preview did not settle into its corner.")
        }
        try await click(CGPoint(x: 92, y: 64), in: preview)
        guard opened == item && dismissed else { throw UserFailure("A click on the floating preview failed.") }
        var toggled = false
        var stopped = false
        let bar = RecordingBar(phase: .paused, elapsed: 3745, toggle: { toggled = true }, stop: { stopped = true })
        let controls = floatingPanel(view: bar, frame: CGRect(origin: origin, size: RecordingBar.size), movable: true)
        defer { controls.close() }
        try await Task.sleep(for: .milliseconds(120))
        try await click(CGPoint(x: 132, y: 24), in: controls)
        try await click(CGPoint(x: 191, y: 24), in: controls)
        guard toggled && stopped else { throw UserFailure("Floating recording controls missed a click.") }
        log("The nonactivating preview settled, opened the editor on its first click and dismissed. Resume and Stop received clicks.")
    }

    private static func checkHistory(_ settings: Settings) async throws {
        let tmp = URL.temporaryDirectory.appendingPathComponent("HistoryUITest-" + UUID().uuidString)
        let library = Library(LibraryFiles(root: tmp))
        defer { try? FileManager.default.removeItem(at: tmp) }
        let image = Bitmap.draw(CGSize(width: 1440, height: 900)) { interface($0, time: 0.6) }!
        let (item, _) = try library.files.saveImage(image, kind: .window)
        library.add(item)
        var opened: Capture?
        var actions = noActions
        actions.edit = { opened = $0 }
        let history = HistoryView(library: library, settings: settings, actions: actions, capture: {}, record: {}, open: {}, preferences: {})
        let grid = try await checkWindow(history, size: HistoryView.size, as: "history")
        defer { grid.close() }
        try await click(CGPoint(x: 90, y: 132), in: grid)
        try await click(CGPoint(x: 300, y: 160), in: grid)
        guard opened == nil else { throw UserFailure("Recordings showed a screenshot.") }
        try await click(CGPoint(x: 90, y: 103), in: grid)
        try await click(CGPoint(x: 300, y: 160), in: grid)
        guard opened?.id == item.id else { throw UserFailure("Screenshot filter lost the capture.") }
        log("Recordings hid the screenshot. Screenshots restored the grid and opened the correct item.")
        grid.orderOut(nil)
        opened = nil
        let window = try await checkWindow(history, size: .init(width: 690, height: 430), as: "history")
        defer { window.close() }
        try await click(CGPoint(x: 366, y: 26), in: window)
        guard settings.store.string(forKey: "HistoryLayout") == HistoryLayout.list.rawValue else {
            throw UserFailure("List view was not remembered")
        }
        // The gap between the title and the filter is the window's drag area.
        guard let target = window.contentView?.hitTest(window.contentView!.convert(CGPoint(x: 192, y: 26), to: window.contentView!.superview)),
              target is WindowDragArea.Area else { throw UserFailure("The toolbar's empty space can't move the window.") }
        try await click(CGPoint(x: 70, y: 131), in: window)
        guard opened?.id == item.id else { throw UserFailure("History did not open the correct item.") }
        try await click(CGPoint(x: 527, y: 131), in: window)
        try await Task.sleep(for: .milliseconds(540))
        let panel = QLPreviewPanel.sharedPreviewPanelExists() ? QLPreviewPanel.shared() : nil
        if let panel, panel.isVisible {
            defer { panel.orderOut(nil) }
            guard panel.currentPreviewItem?.previewItemURL == library.files.source(item) else {
                throw UserFailure("Quick Look received the wrong file.")
            }
            log("History remembered the list view, opened the right editor and presented the original in Quick Look.")
        } else {
            throw UserFailure("Quick Look did not present.")
        }
    }

    private static func checkEditing() async throws {
        let tmp = URL.temporaryDirectory.appendingPathComponent("EditorUITest-" + UUID().uuidString)
        let files = LibraryFiles(root: tmp)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let image = Bitmap.draw(CGSize(width: 1440, height: 900)) { interface($0, time: 0.6) }!
        let (item, _) = try files.saveImage(image, kind: .window)
        let model = ImageModel(original: image, item: item, files: files, document: Artwork(), pin: { _ in }, recognize: { _ in }, notice: { _ in })
        let imageWindow = try await checkWindow(ImageEditor(model: model), size: .init(width: 1136, height: 736), as: "edit-image")
        defer { imageWindow.close(); model.close() }
        try await click(CGPoint(x: 405, y: 26), in: imageWindow)
        guard model.tool == .box else { throw UserFailure("Rectangle tool hit test failed.") }
        try await click(CGPoint(x: 205, y: 205), in: imageWindow, dragTo: CGPoint(x: 411, y: 350))
        guard model.mark?.tool == .box else { throw UserFailure("Creating a rectangle in the live editor failed.") }
        let first = model.selected
        try await click(CGPoint(x: 349, y: 26), in: imageWindow)
        guard model.tool == .arrow else { throw UserFailure("Arrow tool hit test failed.") }
        try await click(CGPoint(x: 220, y: 355), in: imageWindow, dragTo: CGPoint(x: 388, y: 340))
        guard model.mark?.tool == .arrow, model.document.marks.count == 2 else { throw UserFailure("Arrow drawing failed.") }
        try await click(CGPoint(x: 941, y: 525), in: imageWindow)
        guard model.selected == first && model.tool == .select else { throw UserFailure("Selecting an earlier layer failed.") }
        try await click(CGPoint(x: 1063, y: 80), in: imageWindow)
        try await click(CGPoint(x: 916, y: 350), in: imageWindow)
        guard model.frameTab, model.document.style.background == .poppy else { throw UserFailure("Photo preset hit test failed.") }
        try await click(CGPoint(x: 1036, y: 350), in: imageWindow)
        guard model.document.style.background == .blueprint else { throw UserFailure("Pattern preset hit test failed.") }
        log("Live image editor drew two marks, reselected the earlier mark and applied a canvas preset.")
        guard let project = Bundle.main.url(forResource: "Walkthrough", withExtension: "framewell") else { throw UserFailure("No movie sample") }
        let video = try await ProjectFiles(library: files).open(project)
        let source = try await VideoAsset.open(files.source(video))
        let pointer = try JSONDecoder().decode(PointerTrack.self, from: Data(contentsOf: files.pointer(video)))
        guard let data = try files.loadEdits(MovieProject.self, for: video) else { throw UserFailure("No sample timeline") }
        let studio = StudioModel(item: video, files: files, source: source, pointer: pointer, project: data, notice: { _ in }, still: { _ in })
        let videoWindow = try await checkWindow(StudioView(model: studio), size: .init(width: 1210, height: 805), as: "edit-movie")
        defer { videoWindow.close(); studio.close() }
        try await click(CGPoint(x: 1016, y: 87), in: videoWindow)
        guard studio.panel == .zoom else { throw UserFailure("Zoom inspector did not open") }
        let firstZoom = studio.zoomID
        try await click(CGPoint(x: 1182, y: 181), in: videoWindow)
        guard studio.zoomID != firstZoom else { throw UserFailure("Next focus button failed.") }
        try await click(CGPoint(x: 1180, y: 385), in: videoWindow)
        guard studio.zoom?.followsPointer == true else { throw UserFailure("Follow cursor did not engage.") }
        try await click(CGPoint(x: 1169, y: 440), in: videoWindow, dragTo: CGPoint(x: 1245, y: 440))
        guard studio.zoom?.factor == 5 else { throw UserFailure("Dragging magnification past the edge did not clamp.") }
        try await click(CGPoint(x: 988, y: 440), in: videoWindow)
        guard let factor = studio.zoom?.factor, factor < 2 && factor > 1.3 else { throw UserFailure("Magnification rail click failed.") }
        try await click(CGPoint(x: 1065, y: 292), in: videoWindow, dragTo: CGPoint(x: 1135, y: 330))
        guard let cue = studio.zoom, !cue.followsPointer, cue.center.x > 0.7, cue.center.y > 0.6 else { throw UserFailure("Zoom overview drag failed.") }
        log("Dragging moved the zoom center to \(cue.center) and turned off pointer following.")
        try await click(CGPoint(x: 1065, y: 292), in: videoWindow, dragTo: CGPoint(x: 1208, y: 420))
        guard studio.zoom?.center == CGPoint(x: 1, y: 1) else { throw UserFailure("Zoom target escaped its bounds.") }
        try await click(CGPoint(x: 1120, y: 268), in: videoWindow)
        guard let center = studio.zoom?.center, center.x > 0.65, center.y < 0.5 else { throw UserFailure("Zoom overview click failed.") }
        let originalEnd = cue.end
        let inX = 963 + 226 * cue.start / data.sourceDuration
        try await click(CGPoint(x: inX, y: 572), in: videoWindow, dragTo: CGPoint(x: 1000, y: 572))
        guard let trimmed = studio.zoom, trimmed.start < cue.start, trimmed.end == originalEnd else {
            throw UserFailure("Moving the In handle changed the wrong endpoint.")
        }
        log("Zoom map, magnification and source range handled clicks and out-of-bounds drags.")
        try await click(CGPoint(x: 322, y: 640), in: videoWindow, dragTo: CGPoint(x: 592, y: 640))
        guard (4.8...5.2).contains(studio.position) else { throw UserFailure("Timeline ruler scrub failed at \(studio.position).") }
        try await click(CGPoint(x: 913, y: 608), in: videoWindow)
        guard studio.timelineZoom > 1 else { throw UserFailure("Increasing timeline zoom failed.") }
        try await click(CGPoint(x: 1055, y: 87), in: videoWindow)
        guard studio.panel == .cursor else { throw UserFailure("Cursor inspector failed to open.") }
        try await click(CGPoint(x: 1168, y: 193), in: videoWindow)
        guard studio.project.cursor.shape == .dot else { throw UserFailure("Cursor shape selection failed.") }
        log("Video inspector changed zoom focus, timeline scale and the rendered cursor shape.")
        try await click(CGPoint(x: 50, y: 608), in: videoWindow)
        guard let field = videoWindow.firstResponder as? NSTextView else { throw UserFailure("The playhead time field did not receive focus.") }
        field.insertText("0:02.75", replacementRange: NSRange(location: 0, length: (field.string as NSString).length))
        field.doCommand(by: #selector(NSResponder.insertNewline(_:)))
        try await Task.sleep(for: .milliseconds(180))
        guard abs(studio.position - 2.75) < 0.001 else { throw UserFailure("Timecode entry failed at \(studio.position)") }
        log("Typing 0:02.75 into the transport moved the playhead to 2.75 s.")
    }
}
#endif
