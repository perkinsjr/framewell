import SwiftUI

/// Repeated outlines of a selected rectangle. The drawing scales from
/// the status item to full-window artwork without shipping bitmap logos.
struct FrameFan: View {
    var count = 15
    var interactive = false
    var tint: Color = .brand
    @State private var lean: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduce

    var body: some View {
        GeometryReader { proxy in
            Graphic(count: count, lean: reduce ? 0 : lean, tint: tint)
                .animation(reduce ? nil : .easeOut(duration: 0.26), value: lean)
                .onContinuousHover { phase in
                    if !interactive || reduce { return }
                    switch phase {
                    case .active(let position): lean = max(-1, min(1, 2 * position.x / max(1, proxy.size.width) - 1))
                    case .ended: lean = 0
                    }
                }
        }.accessibilityHidden(true)
    }

    private struct Graphic: View, Animatable {
        let count: Int
        var lean: CGFloat
        let tint: Color
        var animatableData: CGFloat {
            get { lean }
            set { lean = newValue }
        }
        var body: some View {
            Canvas { ctx, size in
                let stroke = max(1.65, size.width * 0.01227)
                for frame in FrameFan.outlines(size, count: count, lean: lean) {
                    ctx.stroke(Path(frame), with: .color(tint), lineWidth: stroke)
                }
            }
        }
    }

    static func outlines(_ size: CGSize, count: Int, lean: CGFloat = 0) -> [CGPath] {
        let insetX = size.width * 0.068, insetY = size.height * 0.086
        let w = size.width - 2 * insetX, h = size.height - 2 * insetY
        let width = w * 0.42, height = h * 0.73
        let corner = min(width, height) * 0.112
        let inset = min(3, width * 0.19)
        return (0..<count).map { i in
            let t = CGFloat(i) / CGFloat(max(1, count - 1))
            let x = insetX + (w - width) * t
            let y = insetY + (h - height) * (1 - t) - sin(t * .pi) * h * 0.05
            let rect = CGRect(x: x, y: y, width: width, height: height)
            let angle = (-24 + t * 48 + sin(t * .pi) * 14 * lean) * .pi / 180
            var rotation = CGAffineTransform(translationX: rect.midX, y: rect.midY)
                .rotated(by: angle).translatedBy(x: -rect.midX, y: -rect.midY)
            return CGPath(roundedRect: rect.insetBy(dx: inset, dy: inset),
                          cornerWidth: corner, cornerHeight: corner, transform: &rotation)
        }
    }

    static func statusIcon() -> NSImage {
        let size = CGSize(width: 23, height: 18)
        let image = NSImage(size: size, flipped: true) { rect in
            guard let c = NSGraphicsContext.current?.cgContext else { return false }
            c.setStrokeColor(NSColor.black.cgColor)
            c.setLineWidth(1.55)
            for frame in outlines(rect.size, count: 3) {
                c.addPath(frame)
                c.strokePath()
            }
            return true
        }
        image.accessibilityDescription = "Framewell"
        image.isTemplate = true
        return image
    }
}

struct Wordmark: View {
    let size: CGFloat
    var body: some View {
        Text("Framewell").font(.custom("Inter", fixedSize: size).weight(.bold))
            .tracking(-size * (size > 36 ? 0.061 : 0.041))
            .foregroundStyle(Color.ink).lineLimit(1)
    }
}

struct Rule: View {
    var weight: CGFloat = 1.4
    var body: some View {
        Color.rule.frame(height: min(1, weight)).accessibilityHidden(true)
    }
}

struct IndexShortcut: View {
    let shortcut: Shortcut
    var size: CGFloat = 12
    var body: some View {
        if shortcut.enabled {
            Text(shortcut.display)
                .font(.system(size: size, weight: .medium)).tracking(size * 0.09)
                .lineLimit(1).minimumScaleFactor(0.85)
        }
    }
}

struct InlineActionStyle: ButtonStyle {
    @State private var hovered = false
    @Environment(\.isEnabled) private var enabled
    var accent = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13.5, weight: .medium)).tracking(-0.2)
            .foregroundStyle(accent || hovered ? Color.brand : Color.ink)
            .opacity(!enabled ? 0.4 : configuration.isPressed ? 0.55 : 1)
            .frame(minHeight: 30).contentShape(Rectangle())
            .onHover { hovered = $0 }
    }
}

extension Font {
    static func indexHeading(_ size: CGFloat) -> Font { .custom("Inter", fixedSize: size).weight(.semibold) }
    static func editorial(_ size: CGFloat) -> Font { .custom("InstrumentSerif-Italic", fixedSize: size) }
}

/// Keep the selected tool visible even when the editor is in the background.
struct IndexStrip<Item: Hashable, Label: View>: View {
    @Binding var selection: Item
    let items: [Item]
    var height: CGFloat = 42
    let name: (Item) -> String
    @ViewBuilder var label: (Item) -> Label

    var body: some View {
        HStack(spacing: 3) {
            ForEach(items, id: \.self) { item in
                let selected = selection == item
                Button { selection = item } label: {
                    label(item)
                        .foregroundStyle(selected ? Color.brand : Color.quiet)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(selected ? Color.selection : .clear, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }.buttonStyle(RowStyle(radius: 10))
                    .accessibilityLabel(name(item))
                    .accessibilityAddTraits(selected ? .isSelected : [])
                    .help(name(item))
            }
        }.padding(4).frame(height: height).controlSurface(radius: 14, shadow: false)
    }
}

struct EditorHeading: View {
    let name: String
    let compact: Bool
    var body: some View {
        if compact {
            FrameFan(count: 5).frame(width: 43, height: 28)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(name + " editor").accessibilityAddTraits(.isHeader)
        } else {
            DisplayHeading(lead: name, accent: "editor", size: 22)
                .padding(.leading, 3).padding(.trailing, 5)
        }
    }
}

struct DialogHeading: View {
    let title: String

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.indexHeading(24)).tracking(-0.85)
                .foregroundStyle(Color.ink).accessibilityAddTraits(.isHeader)
            Rule()
        }
    }
}
