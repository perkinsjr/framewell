import AppKit
import ScreenCaptureKit

extension NSScreen {
    var displayID: CGDirectDisplayID { (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0 }
    static var underPointer: NSScreen? { screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? .main }
    static var mainHeight: CGFloat { screens.first?.frame.height ?? 0 }
}

struct CaptureSource {
    let screen: NSScreen
    let filter: SCContentFilter
    let region: CGRect     // top left, relative to the display, in points
    let window: SCWindow?
    var scale: CGFloat { max(1, CGFloat(filter.pointPixelScale)) }
    var size: CGSize { (window?.frame.size ?? region.size) * scale }
    var displayID: CGDirectDisplayID { screen.displayID }
    var displayFrame: CGRect { CGDisplayBounds(displayID) }
    var desktopRect: CGRect { window?.frame ?? region.offsetBy(dx: displayFrame.minX, dy: displayFrame.minY) }

    func configure(_ config: SCStreamConfiguration, cursor: Bool, size: CGSize? = nil) {
        let dimensions = size ?? self.size
        config.width = max(1, Int(dimensions.width.rounded()))
        config.height = max(1, Int(dimensions.height.rounded()))
        config.showsCursor = cursor
        config.captureResolution = .best
        config.ignoreShadowsSingleWindow = true
        config.ignoreGlobalClipSingleWindow = true
        config.shouldBeOpaque = false
        config.colorSpaceName = CGColorSpace.sRGB
        if window == nil { config.sourceRect = region }
    }

    func capture(cursor: Bool = false) async throws -> CGImage {
        let config = SCStreamConfiguration()
        configure(config, cursor: cursor)
        return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
    }

    func region(_ value: CGRect) -> CaptureSource {
        CaptureSource(screen: screen, filter: filter, region: value, window: nil)
    }

    func choosing(_ window: SCWindow) -> CaptureSource {
        CaptureSource(screen: screen, filter: SCContentFilter(desktopIndependentWindow: window), region: region, window: window)
    }

    @MainActor
    static func displays(_ content: SCShareableContent, hideIcons: Bool) -> [CaptureSource] {
        let myApp = content.applications.filter { $0.processID == getpid() }
        let finder = hideIcons ? content.applications.filter { $0.bundleIdentifier == "com.apple.finder" } : []
        let openFinderWindows = hideIcons ? content.windows.filter {
            $0.owningApplication?.bundleIdentifier == "com.apple.finder" && $0.windowLayer >= 0
        } : []
        return NSScreen.screens.compactMap { screen in
            guard let d = content.displays.first(where: { $0.displayID == screen.displayID }) else { return nil }
            let filter = SCContentFilter(display: d, excludingApplications: myApp + finder, exceptingWindows: openFinderWindows)
            return CaptureSource(screen: screen, filter: filter, region: screen.frame.size.rect, window: nil)
        }
    }

    static func windows(_ content: SCShareableContent) -> [SCWindow] {
        let visible = content.windows.filter {
            $0.windowLayer == 0 && $0.isOnScreen && $0.owningApplication?.processID != getpid() &&
            $0.frame.width > 30 && $0.frame.height > 25 && $0.owningApplication != nil
        }
        let order = (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]])?
            .compactMap { $0[kCGWindowNumber as String] as? CGWindowID } ?? []
        let ranks = Dictionary(uniqueKeysWithValues: order.enumerated().map { ($0.element, $0.offset) })
        return visible.sorted { (ranks[$0.windowID] ?? .max) < (ranks[$1.windowID] ?? .max) }
    }
}

struct Selection {
    let source: CaptureSource
    let frozen: CGImage?
    var kind: CaptureKind {
        if source.window != nil { return .window }
        return source.region == source.screen.frame.size.rect ? .screen : .area
    }
}

enum SelectionMode: Equatable {
    case area, window, display, text, scroll, record(SourceKind)
    var wantsWindow: Bool { self == .window || self == .record(.window) }
    var wantsDisplay: Bool { self == .display || self == .record(.display) }
    var spaceAllowed: Bool { self == .area || self == .window }
    var instruction: String {
        switch self {
        case .area: return "Drag to capture  ·  Space for a window"
        case .window: return "Click a window  ·  Space for an area"
        case .display: return "Click a display to capture"
        case .text: return "Drag over text or a QR code to copy"
        case .scroll: return "Drag around scrolling content only"
        case .record(.area): return "Drag to select the recording area"
        case .record(.window): return "Click the window to record"
        case .record(.display): return "Click the display to record"
        }
    }
}

@MainActor
final class Selector {
    private var panels: [NSPanel] = []
    private var callback: ((Selection?) -> Void)?
    private var displayObserver: NSObjectProtocol?
    private(set) var mode: SelectionMode = .area
    private var keyMonitor: Any?

    func present(_ displays: [CaptureSource], windows: [SCWindow], mode: SelectionMode, settings: Preferences) async throws -> Selection? {
        guard !displays.isEmpty else { throw UserFailure("No active display was found. Reconnect the display and try again.") }
        self.mode = mode
        // Freeze every display before showing any picker window.
        var previews: [CGDirectDisplayID: CGImage] = [:]
        try await withThrowingTaskGroup(of: (CGDirectDisplayID, CGImage).self) { group in
            for target in displays {
                group.addTask { (target.displayID, try await target.capture(cursor: settings.showCursor && (mode == .area || mode == .window))) }
            }
            for try await (id, image) in group { previews[id] = image }
        }
        try Task.checkCancellation()
        return await withCheckedContinuation { continuation in
            callback = { result in continuation.resume(returning: result) }
            let current = NSScreen.underPointer?.displayID
            for source in displays {
                guard let image = previews[source.displayID] else { continue }
                let view = SelectionView(owner: self, source: source, preview: image, windows: windows, magnifier: settings.magnifier)
                let panel = SelectionPanel(contentRect: source.screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
                panel.level = .screenSaver
                panel.isOpaque = true
                panel.hasShadow = false
                panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
                panel.acceptsMouseMovedEvents = true
                panel.hidesOnDeactivate = false
                panel.isReleasedWhenClosed = false
                panel.contentView = view
                panel.setFrame(source.screen.frame, display: false)
                panel.orderFrontRegardless()
                if source.displayID == current { panel.makeKey() }
                panel.makeFirstResponder(view)
                panels.append(panel)
                view.refresh()
            }
            keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                if event.keyCode == 53 { self?.finish(nil); return nil }
                if event.keyCode == 49 { self?.toggle(); return nil }
                return event
            }
            displayObserver = NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.finish(nil) }
            }
        }
    }

    func toggle() {
        guard mode.spaceAllowed else { return }
        mode = mode == .area ? .window : .area
        for panel in panels { (panel.contentView as? SelectionView)?.refresh() }
    }

    func finish(_ selected: Selection?) {
        guard let callback else { return }
        self.callback = nil
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor); self.keyMonitor = nil }
        if let displayObserver { NotificationCenter.default.removeObserver(displayObserver); self.displayObserver = nil }
        for panel in panels { panel.orderOut(nil) }
        panels.removeAll()
        NSCursor.arrow.set()
        callback(selected)
    }
}

final class SelectionPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

final class SelectionView: NSView {
    weak var owner: Selector?
    let source: CaptureSource
    let preview: CGImage
    let windows: [SCWindow]
    let magnifier: Bool
    var start: CGPoint?
    var current = CGPoint.zero
    var hoverWindow: SCWindow?
    var mode: SelectionMode { owner?.mode ?? .area }
    var scale: CGFloat { CGFloat(preview.width) / max(1, bounds.width) }
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    init(owner: Selector, source: CaptureSource, preview: CGImage, windows: [SCWindow], magnifier: Bool) {
        self.owner = owner
        self.source = source
        self.preview = preview
        self.windows = windows
        self.magnifier = magnifier
        super.init(frame: source.screen.frame.size.rect)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }
    required init?(coder: NSCoder) { nil }

    private var selection: CGRect? {
        if mode.wantsWindow, let w = hoverWindow {
            return w.frame.offsetBy(dx: -source.displayFrame.minX, dy: -source.displayFrame.minY).intersection(bounds)
        }
        if mode.wantsDisplay, bounds.contains(current) { return bounds }
        guard let start else { return nil }
        return CGRect(start, current).integral.intersection(bounds)
    }

    func refresh() {
        start = nil
        if let window { track(convert(window.mouseLocationOutsideOfEventStream, from: nil)) }
        window?.invalidateCursorRects(for: self)
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: (mode.wantsWindow || mode.wantsDisplay) ? .pointingHand : .crosshair)
    }
    private func track(_ p: CGPoint) {
        current = start == nil ? p : p.clamped(to: bounds)
        let global = current + source.displayFrame.origin
        hoverWindow = mode.wantsWindow ? windows.first(where: { $0.frame.contains(global) }) : nil
        needsDisplay = true
    }
    override func mouseEntered(with event: NSEvent) { mouseMoved(with: event) }
    override func mouseExited(with event: NSEvent) { mouseMoved(with: event) }
    override func mouseMoved(with event: NSEvent) { track(convert(event.locationInWindow, from: nil)) }
    override func mouseDown(with event: NSEvent) {
        track(convert(event.locationInWindow, from: nil))
        if mode.wantsWindow {
            if let hoverWindow { owner?.finish(Selection(source: source.choosing(hoverWindow), frozen: nil)) }
            else { NSSound.beep() }
        } else if mode.wantsDisplay {
            owner?.finish(Selection(source: source, frozen: preview))
        } else { start = current }
    }
    override func mouseDragged(with event: NSEvent) { mouseMoved(with: event) }
    override func mouseUp(with event: NSEvent) {
        guard start != nil else { return }
        track(convert(event.locationInWindow, from: nil))
        guard let rect = selection, rect.width >= 3, rect.height >= 3,
              let image = preview.cropping(to: rect.scaled(scale).integral) else { refresh(); return }
        owner?.finish(Selection(source: source.region(rect), frozen: image))
    }
    override func rightMouseDown(with event: NSEvent) { owner?.finish(nil) }
    override func cancelOperation(_ sender: Any?) { owner?.finish(nil) }
    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 53: owner?.finish(nil)
        case 49: owner?.toggle()
        default: break
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        let title = hoverWindow?.owningApplication?.applicationName ?? (mode.wantsDisplay ? source.screen.localizedName : "")
        CaptureOverlay(preview: preview, mode: mode, magnifier: magnifier, title: title, selection: selection,
                       current: current, dragging: start != nil).draw(in: context, bounds: bounds)
    }
}
