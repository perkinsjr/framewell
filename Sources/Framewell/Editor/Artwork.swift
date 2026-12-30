import AppKit
import CoreImage

enum Tool: String, Codable, CaseIterable, Identifiable {
    case select = "Select", arrow = "Arrow", box = "Rectangle", oval = "Ellipse", line = "Line"
    case pen = "Pencil", highlight = "Highlighter", text = "Text", step = "Step", focus = "Spotlight"
    case redact = "Redact", pixelate = "Pixelate", blur = "Blur", crop = "Crop", image = "Insert Image"

    var id: String { rawValue }
    var icon: String {
        switch self {
        case .select: return "cursorarrow"
        case .arrow: return "arrow.up.forward"
        case .box: return "rectangle"
        case .oval: return "circle"
        case .line: return "line.diagonal"
        case .pen: return "pencil.tip"
        case .highlight: return "highlighter"
        case .text: return "textformat"
        case .step: return "1.circle"
        case .focus: return "scope"
        case .redact: return "rectangle.fill"
        case .pixelate: return "checkerboard.rectangle"
        case .blur: return "drop.halffull"
        case .crop: return "crop"
        case .image: return "photo.badge.plus"
        }
    }

    var shortcut: String {
        switch self {
        case .select: return "v"
        case .arrow: return "a"
        case .box: return "r"
        case .oval: return "o"
        case .line: return "l"
        case .pen: return "p"
        case .highlight: return "h"
        case .text: return "t"
        case .step: return "n"
        case .focus: return "s"
        case .redact: return "x"
        case .pixelate: return "m"
        case .blur: return "b"
        case .crop: return "c"
        case .image: return "g"
        }
    }

    var hasColor: Bool { ![Tool.select, .focus, .redact, .pixelate, .blur, .crop, .image].contains(self) }
    var hasWidth: Bool { ![Tool.select, .redact, .crop, .text, .step, .highlight, .focus, .image].contains(self) }
    var isLine: Bool { self == .line || self == .arrow }
    var hasHandles: Bool { ![Tool.text, .step, .pen].contains(self) }
}

struct MarkStyle: Codable, Equatable {
    var ink = Ink.coral
    var weight: Double = 6
    var fontSize: Double = 36
    var fill = false
    var caption = true
    var opacity: Double = 45
    var curve: Double = 0
}

// Store placed images once inside the capture folder. Moving a layer then
// only changes its geometry in the small, editable JSON document.
struct PlacedImage: Equatable, Codable {
    let id: UUID
    var pixels: CGImage?
    enum CodingKeys: String, CodingKey { case id }
    static func == (a: Self, b: Self) -> Bool { a.id == b.id }
}

struct Mark: Identifiable, Equatable, Codable {
    var id = UUID()
    var tool: Tool
    var start: CGPoint
    var end: CGPoint
    var style = MarkStyle()
    var text = ""
    var number = 1
    var trail: [CGPoint] = []
    var placed: PlacedImage?

    var textSize: CGSize {
        let font = CTFontCreateWithName("HelveticaNeue-Bold" as CFString, style.fontSize, nil)
        let width = text.components(separatedBy: "\n").map { value -> Double in
            let str = NSAttributedString(string: value, attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font])
            return CTLineGetTypographicBounds(CTLineCreateWithAttributedString(str), nil, nil, nil)
        }.max() ?? 0
        let height = Double(text.components(separatedBy: "\n").count) * style.fontSize * 1.23
        return CGSize(width: max(12, ceil(width)) + style.fontSize * 0.56, height: ceil(height) + style.fontSize * 0.28)
    }

    var rect: CGRect {
        switch tool {
        case .step:
            let r = max(style.fontSize * 0.78, 10)
            return CGRect(x: start.x - r, y: start.y - r, width: 2 * r, height: 2 * r)
        case .text: return CGRect(origin: start, size: textSize)
        case .pen:
            var minX = start.x, maxX = start.x, minY = start.y, maxY = start.y
            for p in trail {
                minX = min(minX, p.x); maxX = max(maxX, p.x)
                minY = min(minY, p.y); maxY = max(maxY, p.y)
            }
            return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
        default: return CGRect(start, end)
        }
    }

    var handles: [CGPoint] {
        if !tool.hasHandles { return [] }
        if tool.isLine { return [start, end] }
        let r = rect
        return [r.origin, CGPoint(x: r.maxX, y: r.minY), r.end, CGPoint(x: r.minX, y: r.maxY)]
    }

    mutating func offset(_ delta: CGPoint) {
        start = start + delta
        end = end + delta
        trail = trail.map { $0 + delta }
    }

    mutating func resize(handle: Int, to p: CGPoint) {
        if tool.isLine {
            if handle == 0 { start = p } else { end = p }
        } else {
            let other = handles[(handle + 2) % 4]
            start = other
            if let pixels = placed?.pixels {
                let ratio = pixels.size.aspect
                let d = p - other
                let w = max(2, min(abs(d.x), abs(d.y) * ratio))
                end = start + CGPoint(x: d.x < 0 ? -w : w, y: d.y < 0 ? -w / ratio : w / ratio)
            } else { end = p }
        }
    }

    private var control: CGPoint {
        let d = end - start
        return (start + end) * 0.5 + CGPoint(x: -d.y, y: d.x) * (style.curve / 100)
    }

    var path: CGPath {
        let p = CGMutablePath()
        p.move(to: start)
        switch tool {
        case .arrow, .line: p.addQuadCurve(to: end, control: control)
        case .pen:
            if trail.count > 1 {
                for i in 1..<trail.count {
                    p.addQuadCurve(to: (trail[i - 1] + trail[i]) * 0.5, control: trail[i - 1])
                }
            }
            p.addLine(to: end)
        default: break
        }
        return p
    }

    func contains(_ point: CGPoint, slop: CGFloat) -> Bool {
        if tool.isLine || tool == .pen {
            return path.copy(strokingWithWidth: style.weight + 2 * slop, lineCap: .round, lineJoin: .round, miterLimit: 1).contains(point)
        }
        return rect.inset(-slop).contains(point)
    }

    private func filter(_ c: CGContext, original: CGImage) {
        let region = rect.integral.intersection(original.size.rect)
        guard !region.isEmpty, let cut = original.cropping(to: region) else { return }
        let input = CIImage(cgImage: cut)
        let output: CIImage
        if tool == .blur {
            output = input.clampedToExtent().applyingGaussianBlur(sigma: max(3, style.weight * 1.3))
        } else {
            output = input.clampedToExtent().applyingFilter("CIPixellate", parameters: [kCIInputScaleKey: max(5, style.weight * 2)])
        }
        if let result = Bitmap.ci.createCGImage(output, from: input.extent) {
            c.paint(result, in: region)
        } else {
            c.setFillColor(Ink.black.cg)
            c.fill(region)
        }
    }

    func paint(_ c: CGContext, original: CGImage) {
        let w = style.weight
        let ink = style.ink
        let r = rect
        c.saveGState()
        defer { c.restoreGState() }
        c.setStrokeColor(ink.cg)
        c.setFillColor(ink.cg)
        c.setLineWidth(w)
        c.setLineCap(.round)
        c.setLineJoin(.round)
        switch tool {
        case .select, .crop: break
        case .image:
            if let image = placed?.pixels {
                c.setAlpha(style.opacity / 100)
                c.paint(image, in: r)
            }
        case .pen, .line, .arrow:
            c.addPath(path)
            c.strokePath()
            if tool == .arrow {
                let direction = end - control
                let angle = atan2(direction.y, direction.x)
                let length = min(start.distance(end) * 0.54, CGFloat(4.2 * w + 6))
                let v = CGPoint(x: cos(angle), y: sin(angle))
                let normal = CGPoint(x: -v.y, y: v.x)
                let rear = end - v * length
                c.move(to: end + v * (w * 0.5))
                c.addLine(to: rear + normal * (length * 0.45))
                c.addLine(to: rear + v * (length * 0.24))
                c.addLine(to: rear - normal * (length * 0.45))
                c.closePath()
                c.drawPath(using: .fill)
            }
        case .box, .oval:
            if tool == .box { c.rounded(r, min(w * 1.1, 14)) } else { c.addEllipse(in: r) }
            c.drawPath(using: style.fill ? .fill : .stroke)
        case .highlight:
            c.setFillColor(ink.opacity(style.opacity / 100))
            c.rounded(r, max(2, min(5, r.height / 8)))
            c.fillPath()
        case .redact:
            c.setBlendMode(.copy)
            c.setShouldAntialias(false)
            c.setFillColor(CGColor(gray: 0, alpha: 1))
            c.fill(r.integral)
        case .focus:
            c.setFillColor(Ink.black.opacity(style.opacity / 100))
            c.addRect(original.size.rect)
            c.rounded(r, 7)
            c.fillPath(using: .evenOdd)
        case .blur, .pixelate: filter(c, original: original)
        case .step:
            c.fillEllipse(in: r)
            c.setStrokeColor(Ink.white.cg)
            c.setLineWidth(max(style.fontSize * 0.065, 1))
            c.strokeEllipse(in: r)
            let color = (ink.r * 0.3 + ink.g * 0.6 + ink.b * 0.1) > 0.68 ? Ink.black.cg : Ink.white.cg
            c.label("\(number)", at: r.center, size: style.fontSize * (number > 9 ? 0.82 : 0.97), color: color, centered: true)
        case .text:
            if style.caption {
                c.setFillColor(Ink.black.opacity(0.91))
                c.rounded(r, style.fontSize * 0.24)
                c.fillPath()
            }
            for (i, line) in text.components(separatedBy: "\n").enumerated() {
                let p = CGPoint(x: start.x + style.fontSize * 0.28, y: start.y + style.fontSize * (0.14 + Double(i) * 1.23))
                c.label(line, at: p, size: style.fontSize, color: ink.cg)
            }
        }
    }
}

struct Artwork: Equatable, Codable {
    var marks: [Mark] = []
    var crop: CGRect?
    var turns = 0
    var flip = false
    var style = FrameStyle()
    var targetWidth: Int?

    struct Layout {
        let area: CGRect
        let canvas: CGSize
        let content: CGRect
        let transform: CGAffineTransform
    }

    func layout(_ image: CGSize) -> Layout {
        let crop = self.crop?.integral.intersection(image.rect)
        let area = crop?.isEmpty == false ? crop! : image.rect
        let rotated = turns % 2 == 0 ? area.size : CGSize(width: area.height, height: area.width)
        let (canvas, content) = style.layout(rotated)
        let transform = CGAffineTransform(translationX: content.midX, y: content.midY)
            .scaledBy(x: flip ? -1 : 1, y: 1).rotated(by: CGFloat(turns) * .pi / 2)
            .translatedBy(x: -area.midX, y: -area.midY)
        return Layout(area: area, canvas: canvas, content: content, transform: transform)
    }

    func outputSize(_ image: CGSize) -> CGSize {
        let size = layout(image).canvas
        guard let w = targetWidth, w > 0 else { return size }
        return CGSize(width: w, height: max(1, Int((Double(w) / size.aspect).rounded())))
    }

    func paint(_ c: CGContext, image: CGImage) {
        let info = layout(image.size)
        style.paint(c, canvas: info.canvas.rect, content: info.content)
        c.saveGState()
        c.rounded(info.content, style.corner * info.content.size.longest / 100)
        c.clip()
        c.concatenate(info.transform)
        c.paint(image, in: image.size.rect)
        for mark in marks where mark.tool != .redact { mark.paint(c, original: image) }
        // Always cover the original pixels after other tools, including filters
        // sampling from the original. A later blur cannot undo a redaction.
        for mark in marks where mark.tool == .redact { mark.paint(c, original: image) }
        c.restoreGState()
    }

    func redactedSource(_ image: CGImage) throws -> CGImage {
        let masks = marks.filter { $0.tool == .redact }
        guard !masks.isEmpty else { return image }
        guard let safe = Bitmap.draw(image.size, body: { c in
            c.paint(image, in: image.size.rect)
            for mask in masks { mask.paint(c, original: image) }
        }) else { throw UserFailure("Couldn’t apply the redactions. No image was exported.") }
        return safe
    }

    func render(_ image: CGImage) throws -> CGImage {
        // Filters and resampling must never read a pixel beneath a solid mask.
        let safe = try redactedSource(image)
        let size = outputSize(image.size)
        let natural = layout(image.size).canvas
        guard let result = Bitmap.draw(size, body: { c in
            c.scaleBy(x: size.width / natural.width, y: size.height / natural.height)
            paint(c, image: safe)
        }) else { throw UserFailure("The image is too large to render. Try a smaller output width or crop.") }
        return result
    }
}
