import AppKit
import SwiftUI

struct Ink: Codable, Equatable, Hashable {
    var r: CGFloat
    var g: CGFloat
    var b: CGFloat
    var a: CGFloat = 1

    init(_ hex: Int, alpha: CGFloat = 1) {
        r = CGFloat((hex >> 16) & 255) / 255
        g = CGFloat((hex >> 8) & 255) / 255
        b = CGFloat(hex & 255) / 255
        a = alpha
    }
    init(_ value: Color) {
        let color = NSColor(value).usingColorSpace(.sRGB) ?? .black
        r = color.redComponent
        g = color.greenComponent
        b = color.blueComponent
        a = color.alphaComponent
    }
    var cg: CGColor { CGColor(srgbRed: r, green: g, blue: b, alpha: a) }
    var color: Color { Color(cgColor: cg) }
    func opacity(_ alpha: CGFloat) -> CGColor { cg.copy(alpha: alpha) ?? cg }

    static let cobalt = Ink(0x173FEA)
    static let teal = Ink(0x00887D)
    static let sun = Ink(0xFFB43D)
    static let coral = Ink(0xF74B45)
    static let white = Ink(0xFFFFFF)
    static let black = Ink(0x0B0C10)
    static let marks = [coral, Ink(0xFF851A), Ink(0xFFCB21), Ink(0x22B36B), Ink(0x0A91FA), Ink(0x8359ED), Ink(0xF94A9F), black, white]
}

enum Format: String, Codable, CaseIterable, Identifiable {
    case native = "Fit", landscape = "16:9", portrait = "9:16", square = "1:1", classic = "4:3", feed = "4:5", wide = "3:2"
    var id: String { rawValue }
    var ratio: CGFloat? {
        switch self {
        case .native: return nil
        case .landscape: return 16 / 9
        case .portrait: return 9 / 16
        case .square: return 1
        case .classic: return 4 / 3
        case .feed: return 4 / 5
        case .wide: return 3 / 2
        }
    }
}

enum Background: String, Codable, CaseIterable, Identifiable {
    case none = "None", custom = "Custom", paper = "Paper", stone = "Graphite"
    case poppy = "Poppy", iris = "Iris"
    case blueprint = "Blueprint", vermilion = "Vermilion"
    // Decode and reproduce artwork selected by an earlier version.
    case headlands = "Headlands", afterglow = "Afterglow"
    case lagoon = "Lagoon", tide = "Tide", dawn = "Apricot", berry = "Berry"
    case silk = "Lilac", haze = "Dusk", citrus = "Citrus", pine = "Forest"
    case linen = "Linen", ink = "Ink", sky = "Pool", mist = "Mist"
    var id: String { rawValue }
    static let prints: [Background] = [.blueprint, .vermilion]
    static let featured: [Background] = [.poppy, .iris] + prints
    static let swatches = allCases.filter { !featured.contains($0) && $0 != .headlands && $0 != .afterglow }

    var stops: [Ink] {
        let values: [Int]
        switch self {
        case .none: return []
        case .custom: return []
        case .paper: values = [0xFAFAFC]
        case .stone: values = [0x20242B]
        case .poppy: values = [0xAECBF9, 0xFFE5C6, 0xF0632B]
        case .iris: values = [0xFFEBCC, 0xBEB5FF, 0x3441BB]
        case .blueprint: values = [0x173FEA, 0xA7C2FF]
        case .vermilion: values = [0xFF552F, 0xFFCF90]
        case .headlands: values = [0x228C9C, 0xFFE586, 0x09506A]
        case .afterglow: values = [0x24214F, 0xFF9B6B, 0x152744]
        case .lagoon: values = [0x9CE9DC, 0x3CAEAF, 0x184777]
        case .tide: values = [0xA3CAFF, 0x4978F1, 0x48358B]
        case .dawn: values = [0xFFDE92, 0xFF9273, 0xD34265]
        case .berry: values = [0xFD9EC3, 0xB55CC7, 0x49398D]
        case .silk: values = [0xE9DDFB, 0xC8B5FC, 0x8C9BE5]
        case .haze: values = [0xFEC7A4, 0xC392CC, 0x4664AF]
        case .citrus: values = [0xFFED9E, 0xC5E586, 0x38AC80]
        case .pine: values = [0x93B89B, 0x29766B, 0x12393F]
        case .linen: values = [0xFFF4DC, 0xF5DFCF, 0xD8B49B]
        case .ink: values = [0x444B60, 0x1C2338, 0x080D1A]
        case .sky: values = [0xB0F6F7, 0x65B8FD, 0x4569F4]
        case .mist: values = [0xF0F4F7, 0xDEE7E9, 0xB9C9D7]
        }
        return values.map { Ink($0) }
    }
}

extension Background {
    // Render the same curves at preview and export size. Concentric strokes
    // extend past every edge so portrait and ultrawide frames need no crops.
    func drawPrint(_ c: CGContext, in rect: CGRect) {
        guard let base = stops.first, let accent = stops.last else { return }
        c.saveGState()
        defer { c.restoreGState() }
        c.clip(to: rect)
        c.setFillColor(base.cg)
        c.fill(rect)
        c.translateBy(x: rect.minX, y: rect.minY)
        let w = rect.width, h = rect.height, unit = min(w, h)
        if self == .vermilion {
            c.translateBy(x: w, y: 0)
            c.scaleBy(x: -1, y: 1)
        }
        for i in 0..<36 {
            let t = CGFloat(i) / 35
            c.saveGState()
            c.translateBy(x: w * (-0.19 + t * 1.41), y: h * (1.05 - 1.11 * t))
            c.rotate(by: (t - 0.5) * 0.93)
            let width = max(w * 0.68, h * 0.49)
            let height = max(h * 0.99, w * 0.48)
            c.setLineWidth(max(0.6, unit * 0.0046))
            c.setStrokeColor(accent.opacity(0.25 + 0.23 * abs(t * 2 - 1)))
            c.rounded(.init(x: -width/2, y: -height/2, width: width, height: height), unit * 0.13)
            c.strokePath()
            c.restoreGState()
        }
    }
}

struct FrameStyle: Equatable, Codable {
    var background: Background = .none
    var custom = Ink(0xE1E5EB)
    var format: Format = .native
    var padding: Double = 0
    var corner: Double = 0
    var shadow: Double = 0
    var valid: Bool { (0...40).contains(padding) && (0...100).contains(corner) && (0...100).contains(shadow) }

    mutating func set(_ value: Background) {
        if value == .none {
            padding = 0
            corner = 0
            shadow = 0
        } else if background == .none && padding == 0 {
            padding = 8
            corner = 1.2
            shadow = 36
        }
        background = value
    }

    func layout(_ size: CGSize) -> (canvas: CGSize, content: CGRect) {
        let edge = (size.longest * padding / 100).rounded()
        var w = size.width + edge * 2
        var h = size.height + edge * 2
        if let aspect = format.ratio {
            if w / max(1, h) < aspect { w = (h * aspect).rounded() } else { h = (w / aspect).rounded() }
        }
        return (CGSize(width: w, height: h), CGRect(x: ((w - size.width) / 2).rounded(), y: ((h - size.height) / 2).rounded(), width: size.width, height: size.height))
    }

    func paint(_ c: CGContext, canvas: CGRect, content: CGRect) {
        let stops = background == .custom ? [custom] : background.stops
        c.saveGState()
        if Background.prints.contains(background) {
            background.drawPrint(c, in: canvas)
        } else if let art = background.scenery {
            c.saveGState()
            c.clip(to: canvas)
            let factor = max(canvas.width / art.size.width, canvas.height / art.size.height)
            let size = art.size * factor
            c.paint(art, in: CGRect(x: canvas.midX - size.width / 2, y: canvas.midY - size.height / 2, width: size.width, height: size.height))
            c.restoreGState()
        } else if stops.count == 1 {
            c.setFillColor(stops[0].cg)
            c.fill(canvas)
        } else if stops.count > 1, let gradient = CGGradient(colorsSpace: Bitmap.space, colors: stops.map(\.cg) as CFArray, locations: nil) {
            c.drawLinearGradient(gradient, start: canvas.origin, end: canvas.end, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
            if let wash = CGGradient(colorsSpace: Bitmap.space, colors: [stops[0].opacity(0.45), stops[0].opacity(0)] as CFArray, locations: nil) {
                c.drawRadialGradient(wash, startCenter: CGPoint(x: canvas.maxX, y: canvas.minY), startRadius: 0,
                                     endCenter: CGPoint(x: canvas.maxX, y: canvas.minY), endRadius: canvas.size.longest * 0.85, options: [])
            }
        }
        if shadow > 0 {
            let k = content.size.longest / 100
            c.setShadow(offset: CGSize(width: 0, height: 1.1 * k), blur: k * 2.8, color: Ink.black.opacity(shadow / 100))
            c.setFillColor(Ink.black.cg)
            c.rounded(content.inset(0.5), corner * k)
            c.fillPath()
        }
        c.restoreGState()
    }
}

struct SectionHeading: View {
    let title: String
    init(_ text: String) { title = text }
    var body: some View {
        Text(title).font(.system(size: 14, weight: .semibold)).tracking(-0.23)
            .foregroundStyle(Color.ink).frame(maxWidth: .infinity, alignment: .leading).accessibilityAddTraits(.isHeader)
    }
}

struct ToolIcon: View {
    var name: String
    var label: String
    var selected: Bool
    var action: () -> Void
    @State private var hover = false
    @Environment(\.isEnabled) var enabled
    init(_ name: String, _ label: String, selected: Bool = false, action: @escaping () -> Void) {
        self.name = name
        self.label = label
        self.selected = selected
        self.action = action
    }
    var body: some View {
        Button(action: action) {
            Image(systemName: name).font(.system(size: 15, weight: .medium))
                .symbolRenderingMode(.monochrome)
                .frame(width: 32, height: 31)
                .foregroundStyle(selected ? Color.brand : Color.ink)
                .background(selected ? Color.selection : (hover ? Color.primary.opacity(0.07) : Color.clear), in: RoundedRectangle(cornerRadius: 9))
                .contentShape(Rectangle())
        }.buttonStyle(.plain).help(label).accessibilityLabel(label)
            .opacity(enabled ? 1 : 0.35).onHover { hover = $0 }
            .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
