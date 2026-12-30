import AppKit
import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class WindowHub: NSObject, NSWindowDelegate {
    private var windows: [String: NSWindow] = [:]
    private var cleanup: [String: () -> Void] = [:]
    private var checks: [String: () -> Bool] = [:]

    @discardableResult func focus(_ id: String) -> Bool {
        guard let window = windows[id] else { return false }
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        return true
    }

    func window(_ id: String) -> NSWindow? { windows[id] }

    @discardableResult
    func show<V: View>(_ id: String, title: String, size: CGSize, minimum: CGSize? = nil,
                       resizable: Bool = true, floating: Bool = false,
                       shouldClose: (() -> Bool)? = nil, close: (() -> Void)? = nil,
                       @ViewBuilder body: () -> V) -> NSWindow {
        if let existing = windows[id] { focus(id); return existing }
        let available = NSScreen.underPointer?.visibleFrame.size ?? size
        let desired = CGSize(width: min(available.width - 28, size.width), height: min(available.height - 48, size.height))
        let window = Self.makeWindow(id: id, title: title, size: desired, resizable: resizable, body: body())
        window.delegate = self
        if let minimum {
            window.contentMinSize = CGSize(width: min(minimum.width, desired.width), height: min(minimum.height, desired.height))
        }
        if floating { window.level = .floating }
        window.center()
        if resizable && !id.hasPrefix("edit-") { window.setFrameAutosaveName("Framewell-" + id) }
        windows[id] = window
        cleanup[id] = close
        checks[id] = shouldClose
        focus(id)
        return window
    }

    static func makeWindow<V: View>(id: String, title: String, size: CGSize, resizable: Bool, body: V) -> NSWindow {
        var style: NSWindow.StyleMask = [.titled, .closable, .miniaturizable]
        if resizable { style.insert(.resizable) }
        let immersive = id == "welcome"
        if immersive || id == "history" || id == "settings" { style.insert(.fullSizeContentView) }
        let window = NSWindow(contentRect: size.rect, styleMask: style, backing: .buffered, defer: false)
        window.identifier = NSUserInterfaceItemIdentifier(id)
        window.title = title
        window.tabbingMode = .disallowed
        window.isReleasedWhenClosed = false
        window.titlebarSeparatorStyle = .none
        window.titlebarAppearsTransparent = true
        window.backgroundColor = NSColor(id == "history" ? Color.historyCanvas : Color.panel)
        if immersive || id == "history" || id == "record" || id == "settings" { window.titleVisibility = .hidden }
        if immersive { window.isMovableByWindowBackground = true }
        let view = NSHostingView(rootView: body.tint(.brand).ignoresSafeArea(.container, edges: immersive ? .all : []))
        view.sizingOptions = []
        window.contentView = view
        window.setContentSize(size)
        return window
    }

    func close(_ id: String) { windows[id]?.performClose(nil) }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        guard let id = sender.identifier?.rawValue else { return true }
        return checks[id]?() ?? true
    }

    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow, let id = window.identifier?.rawValue else { return }
        let done = cleanup.removeValue(forKey: id)
        windows[id] = nil
        checks[id] = nil
        done?()
    }
}

@MainActor
func floatingPanel<V: View>(view: V, frame: NSRect, level: NSWindow.Level = .floating,
                            movable: Bool = false, animateEntry: Bool = false) -> NSPanel {
    let panel = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    panel.level = level
    panel.hidesOnDeactivate = false
    panel.isReleasedWhenClosed = false
    panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
    panel.isFloatingPanel = true
    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.hasShadow = true
    panel.isMovableByWindowBackground = movable
    let hosted = NSHostingView(rootView: view.tint(.brand).allowsWindowActivationEvents())
    hosted.sizingOptions = []
    panel.contentView = hosted
    panel.setFrame(frame, display: true)
    if animateEntry && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
        // Keep the real window at its final position and opacity, including
        // when the display sleeps before Core Animation has a chance to run.
        hosted.wantsLayer = true
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0.5
        fade.toValue = 1
        fade.duration = 0.16
        fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
        hosted.layer?.add(fade, forKey: "appear")
    }
    panel.orderFrontRegardless()
    return panel
}

@MainActor
func saveDestination(title: String, name: String, type: UTType, folder: String? = nil) -> URL? {
    let panel = NSSavePanel()
    panel.allowedContentTypes = [type]
    panel.canCreateDirectories = true
    panel.title = title
    panel.nameFieldStringValue = name
    if let folder, FileManager.default.fileExists(atPath: folder) { panel.directoryURL = URL(fileURLWithPath: folder) }
    NSApp.activate(ignoringOtherApps: true)
    return panel.runModal() == .OK ? panel.url : nil
}

@MainActor
func showError(_ error: Error, title: String = "Framewell") {
    let alert = NSAlert()
    alert.messageText = title
    alert.informativeText = error.localizedDescription
    alert.alertStyle = .warning
    NSApp.activate(ignoringOtherApps: true)
    alert.runModal()
}

@MainActor
func confirm(_ title: String, detail: String, button: String, destructive: Bool = false) -> Bool {
    let alert = NSAlert()
    alert.messageText = title
    alert.informativeText = detail
    alert.addButton(withTitle: button).hasDestructiveAction = destructive
    alert.addButton(withTitle: "Cancel")
    return alert.runModal() == .alertFirstButtonReturn
}

@MainActor
final class Notices {
    private var window: NSPanel?
    private var hide: Task<Void, Never>?
    func dismiss() {
        hide?.cancel()
        window?.orderOut(nil)
        window = nil
    }
    func show(_ title: String, icon: String = "checkmark.circle.fill", seconds: Double = 2, screen: NSScreen? = nil) {
        dismiss()
        guard let area = (screen ?? NSScreen.underPointer)?.visibleFrame else { return }
        let view = NoticeBanner(title: title, icon: icon)
        let host = NSHostingView(rootView: view)
        let desired = host.fittingSize
        let frame = CGRect(x: area.midX - desired.width / 2, y: area.maxY - desired.height - 24, width: desired.width, height: desired.height)
        window = floatingPanel(view: view, frame: frame, level: .statusBar)
        window?.ignoresMouseEvents = true
        hide = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            self?.dismiss()
        }
    }
}
