import AppKit

/// Only draws the selector window. Crops always use the frozen original.
struct CaptureOverlay {
    let preview: CGImage
    let mode: SelectionMode
    let magnifier: Bool
    let title: String
    let selection: CGRect?
    let current: CGPoint
    let dragging: Bool

    private var accent: Ink {
        if case .record = mode { return Ink(0xFF8163) }
        return .cobalt
    }

    /// Return the vertical centers of the two 36-point badges. Prefer free
    /// space outside the selection and keep the instructions off the pointer.
    static func badgeCenters(in bounds: CGRect, selection: CGRect?, pointer: CGPoint) -> (size: CGFloat?, hint: CGFloat) {
        let top = bounds.minY + 56
        let bottom = bounds.maxY - 56
        let nearEnd = pointer.y > bounds.maxY - 127
        var hint = nearEnd ? top : bottom
        guard let rect = selection, !rect.isNull, rect.width > 2, rect.height > 2 else { return (nil, hint) }
        let y: CGFloat
        if rect.minY >= bounds.minY + 69 {
            y = max(bounds.minY + 50, rect.minY - 26)
        } else if rect.maxY <= bounds.maxY - 60 {
            y = rect.maxY + 26
        } else { y = top }
        if abs(hint - y) < 44 {
            let other = nearEnd ? bottom : top
            hint = abs(pointer.y - other) > 46 ? other : (nearEnd ? y + 47 : y - 47)
        }
        return (y, hint)
    }

    func draw(in c: CGContext, bounds: CGRect) {
        c.saveGState()
        defer { c.restoreGState() }
        let scale = CGFloat(preview.width) / max(1, bounds.width)
        c.paint(preview, in: bounds)
        c.setFillColor(Ink(0x111117).opacity(0.42))
        c.addRect(bounds)
        if let selection, !selection.isNull { c.addRect(selection) }
        c.fillPath(using: .evenOdd)
        guard bounds.contains(current) || dragging else { return }

        if !mode.wantsDisplay && !mode.wantsWindow {
            c.saveGState()
            if let selection, !selection.isNull {
                c.addRect(bounds)
                c.addRect(selection)
                c.clip(using: .evenOdd)
            }
            c.setLineWidth(0.7)
            c.setStrokeColor(Ink.white.opacity(0.64))
            c.strokeLineSegments(between: [CGPoint(x: current.x, y: bounds.minY), CGPoint(x: current.x, y: bounds.maxY),
                                           CGPoint(x: bounds.minX, y: current.y), CGPoint(x: bounds.maxX, y: current.y)])
            c.restoreGState()
        }
        let centers = Self.badgeCenters(in: bounds, selection: selection, pointer: current)
        if let rect = selection, let y = centers.size {
            c.setLineWidth(2)
            c.setStrokeColor(Ink.black.opacity(0.33))
            c.stroke(rect.inset(-1.8))
            c.setLineWidth(1.5)
            c.setStrokeColor(Ink.white.cg)
            c.stroke(rect.inset(0.6))
            c.setStrokeColor(accent.cg)
            c.stroke(rect.inset(-0.9))
            if !mode.wantsDisplay {
                c.setLineCap(.square)
                c.setLineJoin(.miter)
                c.setStrokeColor(Ink.white.cg)
                c.setLineWidth(3)
                for x in [rect.minX, rect.maxX] {
                    for y in [rect.minY, rect.maxY] {
                        let length = min(16, rect.width * 0.2, rect.height * 0.2)
                        c.move(to: CGPoint(x: x + (x == rect.minX ? length : -length), y: y))
                        c.addLine(to: CGPoint(x: x, y: y))
                        c.addLine(to: CGPoint(x: x, y: y + (y == rect.minY ? length : -length)))
                        c.strokePath()
                        if rect.width > 22 && rect.height > 22 {
                            let handle = CGRect(x: x - 3, y: y - 3, width: 6, height: 6)
                            c.setFillColor(Ink.white.cg)
                            c.fill(handle.inset(-1))
                            c.setFillColor(accent.cg)
                            c.fill(handle)
                        }
                    }
                }
            }
            let size = rect.scaled(scale).integral.size.pixels
            badge(title.isEmpty ? "\(size) px" : "\(title)   ·   \(size) px", point: CGPoint(x: rect.midX, y: y),
                  bounds: bounds, symbol: mode.wantsWindow ? "macwindow" : (mode.wantsDisplay ? "display" : "viewfinder"), context: c)
        }
        if !dragging {
            let y = centers.hint
            let action: String
            switch mode {
            case .scroll: action = "arrow.up.and.down.square"
            case .text: action = "text.viewfinder"
            case .record: action = "record.circle"
            default: action = mode.wantsWindow ? "macwindow" : "viewfinder"
            }
            badge(mode.instruction + "   ·   Esc to cancel", point: CGPoint(x: bounds.midX, y: y),
                  bounds: bounds, symbol: action, context: c)
        }
        if magnifier && !mode.wantsWindow && !mode.wantsDisplay {
            lens(in: c, bounds: bounds, scale: scale)
        }
    }

    private func lens(in c: CGContext, bounds: CGRect, scale: CGFloat) {
        // Prefer the quadrant away from the capture. Fall back inside the
        // display at its outer edges so the lens is always readable.
        let side: CGFloat = 100
        let gap: CGFloat = 24
        func origin(_ position: CGFloat, _ middle: CGFloat, _ limit: CGFloat) -> CGFloat {
            if position < middle && position >= side + 16 { return max(6, position - side - gap) }
            if position + side + 16 <= limit { return min(limit - side - 6, position + gap) }
            return max(6, position - side - gap)
        }
        let x = origin(current.x, selection?.midX ?? 0, bounds.maxX)
        let y = origin(current.y, selection?.midY ?? 0, bounds.maxY)
        let lens = CGRect(x: x, y: y, width: side, height: side)
        c.saveGState()
        c.setShadow(offset: CGSize(width: 0, height: 3), blur: 11, color: Ink.black.opacity(0.45))
        c.setFillColor(Ink(0x161613).cg)
        c.rounded(lens.inset(-3), 13)
        c.fillPath()
        c.restoreGState()
        c.saveGState()
        c.rounded(lens, 10)
        c.clip()
        c.interpolationQuality = .none
        let pixel = CGPoint(x: (floor(current.x * scale) + 0.5) / scale, y: (floor(current.y * scale) + 0.5) / scale)
        let zoom: CGFloat = 7 * scale
        c.paint(preview, in: CGRect(origin: lens.center - pixel * zoom, size: bounds.size * zoom))
        c.setStrokeColor(Ink.black.opacity(0.21))
        c.setLineWidth(0.6)
        for n in -8..<8 {
            let v = CGFloat(n) * 7 + 3.5
            c.strokeLineSegments(between: [CGPoint(x: lens.midX + v, y: lens.minY), CGPoint(x: lens.midX + v, y: lens.maxY),
                                           CGPoint(x: lens.minX, y: lens.midY + v), CGPoint(x: lens.maxX, y: lens.midY + v)])
        }
        let dot = CGRect(origin: lens.center, size: .zero).inset(-3.5)
        c.setLineWidth(3.2)
        c.setStrokeColor(Ink.white.opacity(0.97))
        c.stroke(dot)
        c.setLineWidth(1.8)
        c.setStrokeColor(accent.cg)
        c.stroke(dot)
        c.restoreGState()
        c.setStrokeColor(Ink.white.cg)
        c.setLineWidth(2)
        c.rounded(lens.inset(-1), 11)
        c.strokePath()
    }

    private func badge(_ text: String, point: CGPoint, bounds: CGRect, symbol: String, context c: CGContext) {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byTruncatingMiddle
        let attrs: [NSAttributedString.Key: Any] = [
            .paragraphStyle: paragraph,
            .font: NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .medium), .foregroundColor: NSColor.white
        ]
        let size = (text as NSString).size(withAttributes: attrs)
        let w = min(bounds.width - 16, ceil(size.width) + 52)
        let rect = CGRect(x: (point.x - w / 2).clamped(8, bounds.width - w - 8), y: (point.y - 18).clamped(32, bounds.height - 44), width: w, height: 36)
        c.saveGState()
        c.setShadow(offset: .init(width: 0, height: 2), blur: 6, color: Ink.black.opacity(0.19))
        c.setFillColor(Ink(0x171719).opacity(0.97))
        c.rounded(rect, 8)
        c.fillPath()
        c.restoreGState()
        c.setStrokeColor(Ink.white.opacity(0.24))
        c.setLineWidth(0.8)
        c.rounded(rect.inset(0.6), 7)
        c.strokePath()
        if let icon = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(paletteColors: [NSColor(cgColor: accent == .cobalt ? Ink(0xAFBDFF).cg : accent.cg) ?? .white])) {
            let box = CGRect(x: rect.minX + 13, y: rect.midY - 8, width: 16, height: 16)
            icon.draw(in: box.fitted(icon.size), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        }
        (text as NSString).draw(in: CGRect(x: rect.minX + 37, y: rect.midY - size.height / 2, width: w - 46, height: ceil(size.height) + 1), withAttributes: attrs)
    }
}
