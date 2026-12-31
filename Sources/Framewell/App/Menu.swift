import SwiftUI
import Carbon

private final class CommandItem: NSMenuItem {
    let execute: () -> Void
    init(title: String, icon: String?, key: String = "", execute: @escaping () -> Void) {
        self.execute = execute
        super.init(title: title, action: #selector(run), keyEquivalent: key)
        target = self
        if let icon { image = NSImage(systemSymbolName: icon, accessibilityDescription: nil) }
    }
    @objc private func run() { execute() }
    required init(coder: NSCoder) { fatalError() }
}

extension FramewellApp: NSMenuDelegate {
    func configureStatusItem() {
        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        status.button?.imagePosition = .imageLeading
        statusMenu.delegate = self
        capturePopover.behavior = .transient
        capturePopover.animates = false
        capturePopover.delegate = self
        status.button?.target = self
        status.button?.action = #selector(showCapturePanel(_:))
        status.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        normalStatus()
    }

    func normalStatus() {
        status.button?.image = FrameFan.statusIcon(badge: updater.waiting != nil)
        status.button?.title = ""
        status.button?.toolTip = updater.waiting.map { "Framewell \($0.version) is available" } ?? "Framewell"
    }

    func recordStatus(_ seconds: TimeInterval) {
        let paused = recorder?.phase == .paused
        status.button?.image = NSImage(systemSymbolName: paused ? "pause.circle.fill" : "record.circle.fill", accessibilityDescription: paused ? "Paused" : "Recording")?
            .withSymbolConfiguration(.init(paletteColors: [paused ? .systemOrange : .systemRed]))
        status.button?.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        status.button?.title = " " + seconds.clock()
        status.button?.toolTip = paused ? "Framewell is paused" : "Framewell is recording"
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        guard menu === statusMenu else { return }
        menu.removeAllItems()
        func item(_ title: String, _ icon: String?, _ key: String = "", _ handler: @escaping () -> Void) {
            menu.addItem(CommandItem(title: title, icon: icon, key: key, execute: handler))
        }
        func add(_ mode: CaptureAction, title: String? = nil, icon: String? = nil) {
            let key = settings.value.shortcut(mode)
            let command = CommandItem(title: title ?? mode.title, icon: icon ?? mode.icon) { [weak self] in self?.performAction(mode) }
            if key.enabled && !shortcuts.conflicts.contains(mode) {
                command.keyEquivalent = key.key == "Space" ? " " : key.key.lowercased()
                var flags = NSEvent.ModifierFlags()
                if key.modifiers & UInt32(controlKey) != 0 { flags.insert(.control) }
                if key.modifiers & UInt32(optionKey) != 0 { flags.insert(.option) }
                if key.modifiers & UInt32(shiftKey) != 0 { flags.insert(.shift) }
                if key.modifiers & UInt32(cmdKey) != 0 { flags.insert(.command) }
                command.keyEquivalentModifierMask = flags
            }
            menu.addItem(command)
        }
        if let release = updater.waiting, recorder == nil, scroll == nil, pending == nil {
            let title = !updater.canInstall ? "Download Framewell \(release.version)…"
                : updater.isReady ? "Restart to Update to \(release.version)" : "Update to Framewell \(release.version)"
            item(title, "arrow.down.circle") { [weak self] in self?.installUpdate() }
            menu.addItem(.separator())
        }
        if let recorder {
            add(.recording, title: "Stop Recording", icon: "stop.fill")
            if recorder.phase == .paused { item("Resume Recording", "play.fill") { recorder.resume() } }
            if recorder.phase == .running { item("Pause Recording", "pause.fill") { recorder.pause() } }
        } else if scroll != nil {
            add(.scroll, title: "Finish Scrolling Capture", icon: "checkmark")
            item("Cancel Capture", "xmark") { [weak self] in self?.cancelSelection() }
        } else if pending != nil {
            item("Cancel Capture", "xmark") { [weak self] in self?.cancelSelection() }
        } else {
            add(.area)
            add(.window)
            add(.display)
            add(.scroll)
            if settings.lastArea != nil { add(.repeatArea) }
            add(.delayed, title: "Timed Capture (\(settings.value.timer)s)")
            menu.addItem(.separator())
            add(.recording, title: "Record Screen…")
            add(.text)
        }
        menu.addItem(.separator())
        add(.history)
        if let last = library.items.first {
            item("Edit Last Capture", "square.and.pencil") { [weak self] in self?.edit(last) }
            item("Restore Last Preview", "rectangle.on.rectangle") { [weak self] in
                guard let self else { return }
                self.previews.present(last, files: self.library.files, screen: nil, preferences: self.settings.value, actions: self.actions)
            }
        }
        item("Open File…", "folder", "o") { [weak self] in self?.openFile() }
        if sampleProject != nil {
            item("Try Sample Video", "play.rectangle") { [weak self] in self?.trySample() }
        }
        item("Edit Image from Clipboard", "doc.on.clipboard") { [weak self] in self?.clipboardImage() }
        if pins.count > 0 {
            menu.addItem(.separator())
            if pins.hasLocked { item("Unlock Pinned Images", "lock.open") { [weak self] in self?.pins.unlock() } }
            item("Close All Pins (\(pins.count))", "pin.slash") { [weak self] in self?.pins.closeAll() }
        }
        menu.addItem(.separator())
        item(shortcuts.conflicts.isEmpty ? "Settings…" : "Settings… (Shortcut Conflict)", shortcuts.conflicts.isEmpty ? "gearshape" : "exclamationmark.triangle", ",") { [weak self] in self?.preferences() }
        if updater.enabled { item("Check for Updates…", "arrow.clockwise") { [weak self] in self?.checkForUpdates() } }
        item("Welcome to Framewell", "questionmark.circle") { [weak self] in self?.welcome() }
        item("Quit Framewell", "power", "q") { NSApp.terminate(nil) }
    }

    func mainMenu() {
        let bar = NSMenu()
        func add(_ name: String) -> NSMenu {
            let root = NSMenuItem()
            let sub = NSMenu(title: name)
            root.submenu = sub
            bar.addItem(root)
            return sub
        }
        let app = add("Framewell")
        app.addItem(withTitle: "About Framewell", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        if updater.enabled { app.addItem(CommandItem(title: "Check for Updates…", icon: nil) { [weak self] in self?.checkForUpdates() }) }
        app.addItem(.separator())
        app.addItem(withTitle: "Settings…", action: #selector(preferences), keyEquivalent: ",").target = self
        app.addItem(withTitle: "Quit Framewell", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let file = add("File")
        file.addItem(withTitle: "Open…", action: #selector(openFile), keyEquivalent: "o").target = self
        file.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        let edit = add("Edit")
        edit.addItem(withTitle: "Undo", action: NSSelectorFromString("undo:"), keyEquivalent: "z")
        edit.addItem(withTitle: "Redo", action: NSSelectorFromString("redo:"), keyEquivalent: "Z")
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        let window = add("Window")
        window.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        window.addItem(withTitle: "Zoom", action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        NSApp.windowsMenu = window
        NSApp.mainMenu = bar
    }

    func key(_ event: NSEvent) -> Bool {
        if handlePanelKey(event) { return true }
        guard let window = NSApp.keyWindow, window.attachedSheet == nil, window.sheetParent == nil,
              !(window.firstResponder is NSText), let id = window.identifier?.rawValue else { return false }
        let command = event.modifierFlags.contains(.command)
        let shift = event.modifierFlags.contains(.shift)
        let name = event.charactersIgnoringModifiers?.lowercased()
        if command && name == "w" { window.performClose(nil); return true }
        if id == "history", command, name == "f" {
            NotificationCenter.default.post(name: .focusCaptureSearch, object: nil)
            return true
        }
        if let image = models[id] {
            if command {
                switch name {
                case "z": if shift { image.redo() } else { image.undo() }
                case "s": if shift { saveEditable(image.item) } else { image.save() }
                case "c": image.copy()
                case "v": image.pasteImage()
                case "d": image.duplicate()
                case "0": image.fit()
                case "=", "+": image.zoom = min(12, image.zoom * 1.2)
                case "-": image.zoom = max(0.1, image.zoom / 1.2)
                default: return false
                }
                return true
            }
            if !(window.firstResponder is ImageCanvas) {
                if let tool = Tool.allCases.first(where: { $0.shortcut == name }) { image.choose(tool); return true }
                if event.keyCode == 51 { image.remove(); return true }
                if event.keyCode == 36 && image.tool == .crop { image.applyCrop(); return true }
            }
        } else if let studio = studios[id] {
            if command {
                switch name {
                case "s" where shift: saveEditable(studio.item)
                case "s", "e": studio.pause(); studio.exportSheet = true
                case "b": studio.split()
                case "d": studio.duplicate()
                case "z": if shift { studio.redo() } else { studio.undo() }
                default: return false
                }
                return true
            }
            let step = shift ? 1 : 1 / max(1, Double(studio.source.fps))
            switch event.keyCode {
            case 49: studio.play()
            case 123: studio.seek(studio.position - step)
            case 124: studio.seek(studio.position + step)
            case 51, 117: studio.remove()
            default:
                if name == "i" { studio.trimToPlayhead(start: true) }
                else if name == "o" { studio.trimToPlayhead(start: false) }
                else { return false }
            }
            return true
        }
        return false
    }
}
extension FramewellApp: NSPopoverDelegate {
    @objc func showCapturePanel(_ button: NSStatusBarButton) {
        let event = NSApp.currentEvent
        let secondary = event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true
        if secondary || recorder != nil || scroll != nil || pending != nil {
            dismissCapturePanel()
            button.highlight(true)
            statusMenu.popUp(positioning: nil, at: CGPoint(x: 0, y: button.bounds.minY - 3), in: button)
            button.highlight(false)
            return
        }
        if capturePopover.isShown { dismissCapturePanel(); return }
        // A click on the menu bar can also close a transient popover on
        // mouse-down, before AppKit delivers the button's mouse-up action.
        if ProcessInfo.processInfo.systemUptime - panelDismissedAt < 0.16 { return }
        let canRepeat = settings.lastArea != nil
        let navigation = CaptureNavigation(canRepeat: canRepeat)
        captureNavigation = navigation
        let banner = UpdateBanner.isVisible(updater)
        let view = CapturePanel(settings: settings, hotkeys: shortcuts, navigation: navigation, updater: updater, banner: banner,
                                hasLast: !library.items.isEmpty, hasSample: sampleProject != nil,
                                pinCount: pins.count, locked: pins.hasLocked) { [weak self] in self?.runPanelCommand($0) }
        let host = NSHostingController(rootView: view.tint(.brand))
        host.preferredContentSize = CapturePanel.size(canRepeat: canRepeat, banner: banner)
        capturePopover.contentViewController = host
        capturePopover.contentSize = host.preferredContentSize
        capturePopover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        host.view.window?.makeKey()
        button.highlight(capturePopover.isShown)
    }

    func dismissCapturePanel() {
        if capturePopover.isShown { capturePopover.close() }
    }

    func popoverDidClose(_ notification: Notification) {
        panelDismissedAt = ProcessInfo.processInfo.systemUptime
        status.button?.highlight(false)
        captureNavigation = nil
        capturePopover.contentViewController = nil
        updater.acknowledge()
    }

    func handlePanelKey(_ event: NSEvent) -> Bool {
        guard capturePopover.isShown, let nav = captureNavigation,
              event.modifierFlags.intersection([.command, .option, .control]).isEmpty else { return false }
        switch event.keyCode {
        case 53: dismissCapturePanel()
        case 123, 126: nav.move(-1)
        case 124, 125: nav.move(1)
        case 36, 76:
            guard let action = nav.selected else { return false }
            runPanelCommand(.capture(action))
        default: return false
        }
        return true
    }

    private func runPanelCommand(_ command: QuickCommand) {
        dismissCapturePanel()
        switch command {
        case .capture(let action): performAction(action)
        case .settings: preferences()
        case .update: installUpdate()
        case .releaseNotes: updater.showNotes()
        case .checkUpdates: checkForUpdates()
        case .welcome: welcome()
        case .example: trySample()
        case .open: openFile()
        case .edit: if let item = library.items.first { edit(item) }
        case .preview:
            guard let last = library.items.first else { return }
            previews.present(last, files: library.files, screen: nil, preferences: settings.value, actions: actions)
        case .clipboard: clipboardImage()
        case .unlock: pins.unlock()
        case .closePins: pins.closeAll()
        case .quit: NSApp.terminate(nil)
        }
    }
}
