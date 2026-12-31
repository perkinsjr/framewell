import AppKit
import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class WindowHub: NSObject, NSWindowDelegate {
    /// The system's unified title bar height. Windows with a WindowBar draw
    /// their toolbar into this strip, centered on the window buttons.
    static let barHeight: CGFloat = 52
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
    var isEmpty: Bool { windows.isEmpty }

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
        let unified = id == "history" || id.hasPrefix("edit-")
        if immersive || unified || id == "settings" { style.insert(.fullSizeContentView) }
        let window = NSWindow(contentRect: size.rect, styleMask: style, backing: .buffered, defer: false)
        window.identifier = NSUserInterfaceItemIdentifier(id)
        window.title = title
        window.tabbingMode = .disallowed
        window.isReleasedWhenClosed = false
        window.titlebarSeparatorStyle = .none
        window.titlebarAppearsTransparent = true
        window.backgroundColor = NSColor(id == "record" ? Color.chrome : Color.panel)
        if immersive || unified || id == "record" || id == "settings" { window.titleVisibility = .hidden }
        if unified {
            // An empty toolbar gives the title bar its full height and centers
            // the window buttons on ours.
            let bar = NSToolbar(identifier: "Framewell-bar")
            window.toolbar = bar
            window.toolbarStyle = .unified
            window.isMovable = false
        }
        if immersive { window.isMovableByWindowBackground = true }
        let view = NSHostingView(rootView: body.tint(.brand).ignoresSafeArea(.container, edges: immersive ? .all : []))
        view.sizingOptions = []
        // Drop the title bar inset entirely. Ignoring it in SwiftUI would let
        // scroll views stretch up behind the toolbar and take its clicks.
        if unified { view.safeAreaRegions = [] }
        window.contentView = view
        // Otherwise a window with a toolbar opens with its first field focused.
        window.initialFirstResponder = view
        window.setContentSize(size)
        return window
    }

    func close(_ id: String) { windows[id]?.performClose(nil) }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        guard let id = sender.identifier?.rawValue else { return true }
        return checks[id]?() ?? true
    }

    func window(_ window: NSWindow, willUseFullScreenPresentationOptions proposed: NSApplication.PresentationOptions) -> NSApplication.PresentationOptions {
        // Our toolbar stays visible in full screen; the empty native one hides.
        window.toolbar == nil ? proposed : [.fullScreen, .autoHideToolbar, .autoHideMenuBar, .autoHideDock]
    }

    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow, let id = window.identifier?.rawValue else { return }
        let done = cleanup.removeValue(forKey: id)
        windows[id] = nil
        checks[id] = nil
        done?()
    }
}

/// The empty part of a WindowBar: drag to move, double-click to zoom. The
/// window itself isn't movable, because AppKit would then claim every click in
/// the title bar, including those on our buttons.
struct WindowDragArea: NSViewRepresentable {
    final class Area: NSView {
        override var mouseDownCanMoveWindow: Bool { false }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with event: NSEvent) {
            guard event.clickCount == 2 else { window?.performDrag(with: event); return }
            switch UserDefaults.standard.string(forKey: "AppleActionOnDoubleClick") {
            case "None": break
            case "Minimize": window?.performMiniaturize(nil)
            default: window?.performZoom(nil)
            }
        }
    }
    func makeNSView(context: Context) -> Area { Area() }
    func updateNSView(_ nsView: Area, context: Context) {}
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
