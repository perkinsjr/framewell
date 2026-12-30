import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct CaptureActions {
    var edit: (Capture) -> Void
    var copy: (Capture) -> Void
    var save: (Capture) -> Void
    var pin: (Capture) -> Void
    var text: (Capture) -> Void
    var remove: (Capture) -> Void
}

func dragProvider(_ url: URL) -> NSItemProvider {
    let provider = NSItemProvider(object: url as NSURL)
    provider.suggestedName = url.lastPathComponent
    let type = UTType(filenameExtension: url.pathExtension) ?? .data
    provider.registerFileRepresentation(forTypeIdentifier: type.identifier, fileOptions: [], visibility: .all) { done in
        done(url, false, nil)
        return nil
    }
    return provider
}

@MainActor
final class PreviewPresenter {
    private var panel: NSPanel?
    private var timer: Task<Void, Never>?
    private var seconds: Int = 0
    private(set) var capture: Capture?
    private func startTimer() {
        timer?.cancel()
        guard seconds > 0 else { return }
        timer = Task { [weak self, seconds] in
            try? await Task.sleep(for: .seconds(seconds))
            if !Task.isCancelled { self?.close() }
        }
    }

    func present(_ item: Capture, files: LibraryFiles, screen: NSScreen?, preferences: Preferences, actions: CaptureActions) {
        close()
        guard let area = (screen ?? NSScreen.underPointer)?.visibleFrame,
              let thumbnail = try? Bitmap.load(files.thumbnail(item), limit: 560) else { return }
        capture = item
        let w = CapturePreview.width
        let h = CapturePreview.height(for: thumbnail.size)
        let corner = preferences.corner
        let frame = CGRect(x: corner.right ? area.maxX - w - 20 : area.minX + 20,
                           y: corner.top ? area.maxY - h - 20 : area.minY + 20, width: w, height: h)
        let view = CapturePreview(item: item, thumbnail: thumbnail.ns, source: files.source(item), actions: actions,
                                  close: { [weak self] in self?.close() }, hover: { [weak self] isHover in
            if isHover { self?.timer?.cancel() } else { self?.startTimer() }
        })
        seconds = preferences.previewTime
        panel = floatingPanel(view: view, frame: frame, level: .statusBar, animateEntry: true)
        startTimer()
    }

    func close() {
        timer?.cancel()
        panel?.orderOut(nil)
        panel = nil
        capture = nil
    }
}

struct CapturePreview: View {
    let item: Capture
    let thumbnail: NSImage
    let source: URL
    let actions: CaptureActions
    let close: () -> Void
    let hover: (Bool) -> Void
    static let width: CGFloat = 288
    static func height(for size: CGSize) -> CGFloat { ((width - 14) / size.aspect).clamped(109, 208).rounded() + 54 }
    @State private var inside = false
    @Environment(\.accessibilityReduceMotion) private var reduce

    var body: some View {
        VStack(spacing: 8) {
            ZStack(alignment: .topTrailing) {
                Color.stage
                Image(nsImage: thumbnail).resizable().scaledToFit()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .overlay(alignment: .bottomLeading) {
                        if item.isVideo || inside {
                            HStack(spacing: 5) {
                                if item.isVideo { Image(systemName: "play.fill").font(.system(size: 9)) }
                                Text(item.isVideo ? item.duration.clock() : item.dimensions)
                                    .font(.system(size: 11, weight: .medium)).monospacedDigit()
                            }.padding(.horizontal, 8).padding(.vertical, 4).foregroundStyle(.white)
                                .background(.black.opacity(0.66), in: RoundedRectangle(cornerRadius: 5)).padding(8).allowsHitTesting(false)
                        }
                    }
                    .contentShape(Rectangle())
                    .onTapGesture { perform(actions.edit) }
                    .onDrag { dragProvider(source) }
                    .accessibilityLabel(item.title)
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction { perform(actions.edit) }
                    .help("Drag into another app or click to edit")
                Button(action: close) {
                    Image(systemName: "xmark").font(.system(size: 10, weight: .bold)).foregroundStyle(.white)
                        .frame(width: 21, height: 21).background(.black.opacity(0.62), in: Circle())
                        .overlay(Circle().strokeBorder(.white.opacity(0.25), lineWidth: 0.6))
                        .padding(8).contentShape(Rectangle())
                }.buttonStyle(.plain).help("Dismiss").accessibilityLabel("Dismiss preview")
            }.clipShape(RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color.rule, lineWidth: 0.7).allowsHitTesting(false))
            HStack(spacing: 4) {
                ToolIcon("doc.on.doc", item.isVideo ? "Copy source file" : "Copy screenshot") { perform(actions.copy) }
                ToolIcon("square.and.arrow.down", item.isVideo ? "Save source video" : "Save image") { perform(actions.save) }
                if !item.isVideo {
                    Hairline(vertical: true).frame(height: 16).padding(.horizontal, 2)
                    ToolIcon("pin", "Pin above other windows") { perform(actions.pin) }
                    ToolIcon("text.viewfinder", "Copy text or QR code") { perform(actions.text) }
                }
                Spacer(minLength: 1)
                Button {
                    perform(actions.edit)
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: item.isVideo ? "scissors" : "pencil.tip")
                        Text(item.isVideo ? "Edit video" : "Annotate")
                    }
                }.buttonStyle(PrimaryStyle(height: 31))
            }.frame(height: 31)
        }.padding(7)
            .foregroundStyle(Color.ink)
            .background(Color.panel, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.rule, lineWidth: 0.8).allowsHitTesting(false))
            .onHover { over in
                hover(over)
                withAnimation(reduce ? nil : .easeOut(duration: 0.12)) { inside = over }
            }
            .contextMenu {
                Button("Edit") { perform(actions.edit) }
                Button("Save As…") { perform(actions.save) }
                Divider()
                Button("Remove from History…", role: .destructive) { perform(actions.remove) }
            }
    }

    private func perform(_ action: (Capture) -> Void) { close(); action(item) }
}

@MainActor
final class Pins {
    private var panels = [UUID: NSPanel]()
    var count: Int { panels.count }
    var hasLocked: Bool { panels.values.contains(where: \.ignoresMouseEvents) }
    func show(_ image: CGImage, edit: @escaping () -> Void) {
        guard let frame = NSScreen.underPointer?.visibleFrame else { return }
        let scale = min(1 / (NSScreen.underPointer?.backingScaleFactor ?? 2), image.size.fit(in: frame.size * 0.62))
        let size = image.size * scale
        let offset = CGFloat(panels.count % 8) * 14
        let r = CGRect(x: frame.midX - size.width / 2 + offset, y: frame.midY - size.height / 2 - offset, width: size.width, height: size.height)
        let panel = NSPanel(contentRect: r, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        let id = UUID()
        let view = PinImage(image: image, edit: edit) { [weak self] in
            self?.panels.removeValue(forKey: id)?.orderOut(nil)
        }
        panel.contentView = view
        panel.level = .floating
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.isFloatingPanel = true
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.setFrame(r, display: true)
        panel.orderFrontRegardless()
        panels[id] = panel
    }

    func unlock() { panels.values.forEach { $0.ignoresMouseEvents = false } }
    func closeAll() {
        panels.values.forEach { $0.orderOut(nil) }
        panels.removeAll()
    }
}

final class PinImage: NSView {
    let image: CGImage
    let edit: () -> Void
    let dismiss: () -> Void
    var showingControls = false
    private var close: CGRect { CGRect(x: 7, y: 7, width: 23, height: 23) }
    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    init(image: CGImage, edit: @escaping () -> Void, dismiss: @escaping () -> Void) {
        self.image = image
        self.edit = edit
        self.dismiss = dismiss
        super.init(frame: image.size.rect)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.activeAlways, .mouseEnteredAndExited, .inVisibleRect], owner: self))
        toolTip = "Drag to move. Scroll to resize. Right-click for opacity and click-through."
    }
    required init?(coder: NSCoder) { nil }
    override func mouseEntered(with event: NSEvent) { showingControls = true; needsDisplay = true }
    override func mouseExited(with event: NSEvent) { showingControls = false; needsDisplay = true }
    override func draw(_ dirtyRect: NSRect) {
        guard let c = NSGraphicsContext.current?.cgContext else { return }
        c.paint(image, in: bounds)
        if showingControls {
            c.setFillColor(Ink.black.opacity(0.75))
            c.fillEllipse(in: close)
            c.setStrokeColor(Ink.white.cg)
            c.setLineWidth(1.7)
            let r = close.inset(7.5)
            c.strokeLineSegments(between: [r.origin, r.end, CGPoint(x: r.maxX, y: r.minY), CGPoint(x: r.minX, y: r.maxY)])
        }
    }

    override func mouseDown(with event: NSEvent) {
        if close.contains(convert(event.locationInWindow, from: nil)) { dismiss() }
        else if event.clickCount == 2 { edit() }
        else { window?.performDrag(with: event) }
    }

    private func resize(_ magnitude: CGFloat) {
        guard let window, let screen = window.screen else { return }
        let rect = window.frame
        let scale = (rect.size.longest * magnitude / image.size.longest).clamped(48 / image.size.longest, image.size.fit(in: screen.visibleFrame.size))
        let s = image.size * scale
        let target = CGRect(x: rect.midX - s.width / 2, y: rect.midY - s.height / 2, width: s.width, height: s.height)
        window.setFrame(window.constrainFrameRect(target, to: screen), display: true)
    }
    override func scrollWheel(with event: NSEvent) {
        resize(1 + event.scrollingDeltaY.clamped(-30, 30) * (event.hasPreciseScrollingDeltas ? 0.008 : 0.08))
    }
    override func magnify(with event: NSEvent) { resize(1 + event.magnification) }
    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = NSMenu()
        for (i, label) in ["Copy", "Edit", "Zoom In", "Zoom Out", "100% Opacity", "70% Opacity", "40% Opacity", "Enable Click-Through", "Close"].enumerated() {
            if [2, 4, 7, 8].contains(i) { menu.addItem(.separator()) }
            let item = menu.addItem(withTitle: label, action: #selector(choose(_:)), keyEquivalent: "")
            item.tag = i
            item.target = self
        }
        return menu
    }
    @objc private func choose(_ item: NSMenuItem) {
        switch item.tag {
        case 0: try? Clipboard.copy(image)
        case 1: edit()
        case 2: resize(1.25)
        case 3: resize(0.8)
        case 4, 5, 6: window?.alphaValue = [1, 0.70, 0.40][item.tag - 4]
        case 7:
            window?.ignoresMouseEvents = true
            showingControls = false
            needsDisplay = true
        default: dismiss()
        }
    }
}
