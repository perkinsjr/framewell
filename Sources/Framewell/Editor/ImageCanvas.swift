import SwiftUI
import AppKit

struct CanvasHost: NSViewRepresentable {
    @ObservedObject var model: ImageModel
    func makeNSView(context: Context) -> ImageCanvas { ImageCanvas(model: model) }
    func updateNSView(_ view: ImageCanvas, context: Context) {
        view.needsDisplay = true
        view.window?.invalidateCursorRects(for: view)
    }
}

final class ImageCanvas: NSView {
    let model: ImageModel
    private enum Action {
        case draw(Int), move(Int, Mark), resize(Int, Mark, Int), pan(CGPoint), cropping
    }
    private var action: Action?
    private var cachedMasks: [CGRect] = []
    private var maskedImage: CGImage?
    private var anchor: CGPoint = .zero
    private var origin: CGPoint = .zero
    private var hand = false
    private var layout: Artwork.Layout { model.document.layout(model.original.size) }
    private var scale: CGFloat { max(0.005, layout.canvas.fit(in: bounds.inset(bounds.height < 480 ? 16 : 26).size) * model.zoom) }
    private var frameOrigin: CGPoint {
        let size = layout.canvas * scale
        return CGPoint(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2) + model.pan
    }
    private var transform: CGAffineTransform {
        let o = frameOrigin
        return layout.transform.concatenating(CGAffineTransform(scaleX: scale, y: scale)).concatenating(.init(translationX: o.x, y: o.y))
    }
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override var isOpaque: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    init(model: ImageModel) {
        self.model = model
        super.init(frame: .zero)
        setAccessibilityRole(.image)
        setAccessibilityLabel("Editable screenshot. Use the tool palette to draw on the image.")
    }
    required init?(coder: NSCoder) { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        let host = window
        DispatchQueue.main.async { [weak self, weak host] in
            guard let self, let host, host.firstResponder === host || host.firstResponder == nil else { return }
            host.makeFirstResponder(self)
        }
    }
    override func resetCursorRects() {
        addCursorRect(bounds, cursor: hand ? .openHand : (model.tool == .select ? .arrow : model.tool == .text ? .iBeam : .crosshair))
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let c = NSGraphicsContext.current?.cgContext else { return }
        let dark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        let info = layout
        let o = frameOrigin, k = scale
        let frame = CGRect(origin: o, size: info.canvas * k)
        c.saveGState()
        c.setShadow(offset: CGSize(width: 0, height: 5), blur: 19, color: Ink.black.opacity(dark ? 0.45 : 0.21))
        c.setFillColor(Ink(dark ? 0x323237 : 0xFCFCFD).cg)
        c.fill(frame)
        c.restoreGState()
        c.setLineWidth(0.7)
        c.setStrokeColor((dark ? Ink.white : Ink.black).opacity(0.11))
        c.stroke(frame.inset(-0.35))
        c.saveGState()
        c.clip(to: frame)
        c.translateBy(x: o.x, y: o.y)
        c.scaleBy(x: k, y: k)
        c.interpolationQuality = k > 3 ? .none : .high
        let masks = model.document.marks.filter { $0.tool == .redact }.map(\.rect)
        if masks != cachedMasks {
            maskedImage = nil
            if action == nil {
                cachedMasks = masks
                if !masks.isEmpty { maskedImage = try? model.document.redactedSource(model.original) }
            }
        }
        model.document.paint(c, image: maskedImage ?? model.original)
        c.restoreGState()
        c.saveGState()
        c.concatenate(transform)
        if model.tool == .crop, let crop = model.cropDraft {
            c.setFillColor(Ink.black.opacity(0.55))
            c.addRect(info.area)
            c.addRect(crop)
            c.fillPath(using: .evenOdd)
            c.setStrokeColor(Ink.white.cg)
            c.setLineWidth(1.5 / k)
            c.stroke(crop)
            c.setStrokeColor(Ink.white.opacity(0.72))
            c.setLineWidth(0.65 / k)
            for i in 1...2 {
                let x = crop.minX + CGFloat(i) * crop.width / 3
                let y = crop.minY + CGFloat(i) * crop.height / 3
                c.strokeLineSegments(between: [CGPoint(x: x, y: crop.minY), CGPoint(x: x, y: crop.maxY),
                                               CGPoint(x: crop.minX, y: y), CGPoint(x: crop.maxX, y: y)])
            }
        } else if let mark = model.mark, action == nil {
            c.setLineWidth(1.3 / k)
            c.setStrokeColor(Ink.cobalt.cg)
            if !mark.tool.isLine {
                c.setLineDash(phase: 0, lengths: [4 / k, 3 / k])
                c.stroke(mark.rect.inset(-2.5 / k))
                c.setLineDash(phase: 0, lengths: [])
            }
            for p in mark.handles {
                c.setFillColor(Ink.white.cg)
                c.addEllipse(in: CGRect(origin: p, size: .zero).inset(-4 / k))
                c.drawPath(using: .fillStroke)
            }
        }
        c.restoreGState()
    }

    private func local(_ event: NSEvent) -> CGPoint { convert(event.locationInWindow, from: nil) }
    private func point(_ event: NSEvent) -> CGPoint { local(event).applying(transform.inverted()) }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        origin = local(event)
        anchor = point(event)
        if hand || event.modifierFlags.contains(.option) { action = .pan(model.pan); return }
        let inside = layout.area.contains(anchor)
        if model.tool == .crop {
            if inside { model.cropDraft = nil; action = .cropping }
            return
        }
        if let i = model.selectedIndex, let mark = model.mark,
           let h = mark.handles.firstIndex(where: { $0.distance(anchor) <= 8 / scale }) {
            model.beginDrag()
            action = .resize(i, mark, h)
            return
        }
        guard inside else { model.selected = nil; return }
        if model.tool == .select || event.clickCount > 1 || event.modifierFlags.contains(.command) {
            guard let i = model.document.marks.lastIndex(where: { $0.contains(anchor, slop: 5 / scale) }) else {
                model.selected = nil
                return
            }
            let mark = model.document.marks[i]
            model.selected = mark.id
            model.frameTab = false
            if mark.tool == .text && event.clickCount > 1 { model.pendingText = mark; return }
            model.beginDrag()
            action = .move(i, mark)
            return
        }

        model.selected = nil
        var mark = Mark(tool: model.tool, start: anchor, end: anchor, style: model.defaults)
        if mark.tool == .text {
            mark.text = ""
            model.pendingText = mark
            return
        }
        if mark.tool == .step {
            mark.number = model.nextNumber
            model.commit { $0.marks.append(mark) }
            model.selected = mark.id
            return
        }
        if mark.tool == .pen { mark.trail = [anchor] }
        model.beginDrag()
        let i = model.document.marks.count
        model.document.marks.append(mark)
        model.selected = mark.id
        action = .draw(i)
    }

    private func constrained(_ p: CGPoint, shift: Bool) -> CGPoint {
        let end = p.clamped(to: layout.area)
        let delta = end - anchor
        if model.tool.isLine && shift {
            let angle = (atan2(delta.y, delta.x) / (.pi / 4)).rounded() * (.pi / 4)
            return (anchor + CGPoint(x: cos(angle), y: sin(angle)) * anchor.distance(end)).clamped(to: layout.area)
        }
        let ratio = model.tool == .crop ? model.cropRatio.ratio : nil
        if let r = ratio ?? (shift && model.tool != .pen ? 1 : nil) {
            let wide = model.document.turns % 2 == 0 ? r : 1 / r
            let w = min(abs(delta.x), abs(delta.y) * wide)
            return anchor + CGPoint(x: delta.x < 0 ? -w : w, y: (delta.y < 0 ? -w : w) / wide)
        }
        return end
    }

    override func mouseDragged(with event: NSEvent) {
        guard let action else { return }
        let p = point(event)
        let end = constrained(p, shift: event.modifierFlags.contains(.shift))
        switch action {
        case .pan(let start): model.pan = start + local(event) - origin
        case .cropping: model.cropDraft = CGRect(anchor, end).integral.intersection(layout.area)
        case .draw(let index):
            guard model.document.marks.indices.contains(index) else { return }
            var m = model.document.marks[index]
            m.end = end
            if m.tool == .pen { m.trail.append(end) }
            model.document.marks[index] = m
        case let .move(i, initial):
            var m = initial
            m.offset(p - anchor)
            if model.document.marks.indices.contains(i) { model.document.marks[i] = m }
        case let .resize(i, initial, handle):
            var m = initial
            m.resize(handle: handle, to: p.clamped(to: layout.area))
            if model.document.marks.indices.contains(i) { model.document.marks[i] = m }
        }
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        if let action {
            mouseDragged(with: event)
            if case .draw(let i) = action, model.document.marks.indices.contains(i) {
                let mark = model.document.marks[i]
                if mark.rect.size.longest < 1 || (!mark.tool.isLine && mark.tool != .pen && min(mark.rect.width, mark.rect.height) < 1) {
                    model.document.marks.remove(at: i)
                    model.selected = nil
                }
            }
        }
        action = nil
        model.endDrag()
        needsDisplay = true
    }

    override func magnify(with event: NSEvent) {
        let old = model.zoom
        model.zoom = (old * (1 + event.magnification)).clamped(0.1, 12)
        let p = local(event) - bounds.center
        model.pan = p - (p - model.pan) * (model.zoom / old)
    }
    override func scrollWheel(with event: NSEvent) {
        model.pan = model.pan + CGPoint(x: event.scrollingDeltaX, y: event.scrollingDeltaY)
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { action = nil; model.escape(); return }
        if event.keyCode == 49 { hand = true; window?.invalidateCursorRects(for: self); return }
        guard action == nil else { return }
        let d: CGFloat = event.modifierFlags.contains(.shift) ? 10 : 1
        switch event.keyCode {
        case 36, 76: if model.tool == .crop { model.applyCrop() } else if let m = model.mark, m.tool == .text { model.pendingText = m }
        case 51, 117: model.remove()
        case 123: model.move(.init(x: -d, y: 0))
        case 124: model.move(.init(x: d, y: 0))
        case 125: model.move(.init(x: 0, y: d))
        case 126: model.move(.init(x: 0, y: -d))
        default:
            if let tool = Tool.allCases.first(where: { $0.shortcut == event.charactersIgnoringModifiers?.lowercased() }) { model.choose(tool) }
            else { super.keyDown(with: event) }
        }
    }
    override func keyUp(with event: NSEvent) {
        if event.keyCode == 49 { hand = false; window?.invalidateCursorRects(for: self) }
        else { super.keyUp(with: event) }
    }
}
