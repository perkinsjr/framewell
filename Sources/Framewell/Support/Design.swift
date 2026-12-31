import SwiftUI
import Carbon

extension Color {
    static func adaptive(_ day: Int, _ night: Int) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let dark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            return NSColor(cgColor: Ink(dark ? night : day).cg)!
        })
    }

    // Neutral window greys with one accent. The fixed cobalt is paired with
    // white; links and symbols get a lighter blue in Dark Mode for contrast.
    static let cobalt = Ink.cobalt.color
    static let brand = adaptive(0x173FE8, 0x93A8FF)
    static let panel = adaptive(0xFFFFFF, 0x242426)
    /// Toolbars, sidebars and the page behind grouped settings.
    static let chrome = adaptive(0xF6F6F7, 0x2C2C2E)
    static let surface = adaptive(0xFFFFFF, 0x3A3A3D)
    static let field = adaptive(0xFFFFFF, 0x1E1E20)
    static let stage = adaptive(0xE4E5E8, 0x1A1A1B)
    static let subtle = adaptive(0xECECEE, 0x343437)
    static let quiet = adaptive(0x64646A, 0xAEAEB4)
    static let ink = adaptive(0x1C1C1E, 0xF2F2F3)
    static let ember = adaptive(0xBC3622, 0xFF9079)
    static let iris = adaptive(0x6642BD, 0xBFABFF)
    static let rule = ink.opacity(0.13)
    static let selection = adaptive(0xE6EBFD, 0x343D63)
    static let group = adaptive(0xFFFFFF, 0x363638)
    static let segment = adaptive(0xFFFFFF, 0x58585C)
    static let rail = adaptive(0xD5D5D9, 0x545458)
}

extension Background {
    // Only saved 1.1 projects can request the original full-resolution artwork.
    private static func load(_ name: String) -> CGImage? {
        guard let url = Bundle.main.url(forResource: name, withExtension: "jpg", subdirectory: "Scenery") else { return nil }
        return try? Bitmap.load(url)
    }

    private static let day = load("Headlands")
    private static let night = load("Afterglow")

    var scenery: CGImage? {
        switch self {
        case .poppy: return BrandAssets.poppy
        case .iris: return BrandAssets.iris
        case .headlands: return Self.day
        case .afterglow: return Self.night
        default: return nil
        }
    }
}

struct Backdrop: View {
    var preset: Background = .blueprint
    var body: some View {
        Canvas { ctx, size in
            let frame = FrameStyle(background: preset)
            ctx.withCGContext { frame.paint($0, canvas: size.rect, content: size.rect) }
        }.accessibilityHidden(true)
    }
}

struct Hairline: View {
    var vertical = false
    @Environment(\.displayScale) private var scale
    @Environment(\.colorSchemeContrast) private var contrast
    var body: some View {
        let thickness: CGFloat = contrast == .increased ? 1 : 1 / scale
        Color.ink.opacity(contrast == .increased ? 0.6 : 0.13)
            .frame(width: vertical ? thickness : nil, height: vertical ? nil : thickness)
            .accessibilityHidden(true)
    }
}

struct PrimaryStyle: ButtonStyle {
    var height: CGFloat = 28
    var wide = false
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var over = false

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: height > 34 ? 8 : 6, style: .continuous)
        let hovering = over && enabled
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(Color.actionInk).lineLimit(1)
            .padding(.horizontal, height > 34 ? 16 : 12).frame(maxWidth: wide ? .infinity : nil).frame(height: height)
            .background {
                shape.fill(Color.action)
                    .brightness(configuration.isPressed ? -0.1 : hovering ? -0.045 : 0)
            }
            .contentShape(shape)
            .opacity(enabled ? 1 : 0.42)
            .onHover { over = $0 }
            .animation(reduce ? nil : .easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

struct SoftButtonStyle: ButtonStyle {
    var height: CGFloat = 28
    var wide = false
    var bordered = true
    @Environment(\.isEnabled) private var enabled
    @State private var hover = false
    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: height > 34 ? 8 : 6, style: .continuous)
        configuration.label.font(.system(size: 13, weight: .medium))
            .lineLimit(1).foregroundStyle(Color.ink)
            .padding(.horizontal, height > 34 ? 14 : bordered ? 10 : 8).frame(maxWidth: wide ? .infinity : nil).frame(height: height)
            .background {
                if bordered {
                    shape.fill(Color.surface)
                        .overlay(shape.strokeBorder(Color.rule, lineWidth: 0.8))
                }
                shape.fill(Color.primary.opacity(configuration.isPressed ? 0.1 : enabled && hover ? 0.055 : 0))
            }
            .contentShape(shape).opacity(enabled ? 1 : 0.4)
            .onHover { hover = $0 }
    }
}

struct RowStyle: ButtonStyle {
    var radius: CGFloat = 6
    @State private var over = false
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        configuration.label
            .contentShape(shape)
            .background(Color.primary.opacity(configuration.isPressed ? 0.1 : over && enabled ? 0.055 : 0), in: shape)
            .onHover { over = $0 }
    }
}

struct KeyCaps: View {
    let shortcut: Shortcut
    var compact = false

    private var keys: [String] {
        let modifiers: [(Int, String)] = [(controlKey, "⌃"), (optionKey, "⌥"), (shiftKey, "⇧"), (cmdKey, "⌘")]
        return modifiers.compactMap { shortcut.modifiers & UInt32($0.0) != 0 ? $0.1 : nil } + [shortcut.key]
    }

    var body: some View {
        let size: CGFloat = compact ? 19 : 23
        if shortcut.enabled {
            HStack(spacing: compact ? 3 : 4) {
                ForEach(Array(keys.enumerated()), id: \.offset) { _, key in
                    Text(key)
                        .font(.system(size: compact ? 11 : 13, weight: .medium)).foregroundStyle(Color.ink.opacity(0.84))
                        .padding(.horizontal, 4).frame(minWidth: size, minHeight: size - 1)
                        .background {
                            let shape = RoundedRectangle(cornerRadius: compact ? 4 : 5, style: .continuous)
                            shape.fill(Color.field)
                                .overlay(shape.strokeBorder(Color.primary.opacity(0.13), lineWidth: 0.8))
                                                        }
                }
            }.fixedSize().accessibilityElement(children: .ignore).accessibilityLabel(shortcut.display)
        } else {
            Text("Off").font(.system(size: 12)).foregroundStyle(Color.quiet)
        }
    }
}

extension CaptureAction {
    var label: String {
        switch self {
        case .area: "Capture area"
        case .window: "Capture window"
        case .display: "Capture display"
        case .recording: "Record screen"
        case .scroll: "Scrolling capture"
        case .text: "Copy text or QR code"
        case .delayed: "Timed capture"
        case .repeatArea: "Repeat last area"
        case .history: "Capture history"
        }
    }
}

struct Glyph: View {
    let symbol: String
    var color: Color = .brand
    var size: CGFloat = 30
    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.51, weight: .semibold))
            .foregroundStyle(color).frame(width: size, height: size)
            .background(color.opacity(0.105), in: RoundedRectangle(cornerRadius: size * 0.22, style: .continuous))
            .accessibilityHidden(true)
    }
}

struct ChoiceMenu<Value: Hashable>: View {
    let title: String
    @Binding var choice: Value
    let options: [Value]
    var icon: String? = nil
    var compact = false
    var label: (Value) -> String

    var body: some View {
        Menu {
            Picker(title, selection: $choice) {
                ForEach(options, id: \.self) { option in
                    Text(label(option)).tag(option)
                }
            }.pickerStyle(.inline).labelsHidden()
        } label: {
            HStack(spacing: compact ? 5 : 7) {
                if let icon {
                    Image(systemName: icon).fontWeight(.medium).foregroundStyle(Color.quiet)
                }
                Text(label(choice)).foregroundStyle(Color.ink).lineLimit(1)
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold))
                    .foregroundStyle(Color.quiet)
            }.font(.system(size: compact ? 12 : 13, weight: .medium))
                .padding(.horizontal, compact ? 8 : 10).frame(height: compact ? 24 : 28)
                .background(Color.surface, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Color.rule, lineWidth: 0.8))
                .contentShape(Rectangle())
        }.menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
            .accessibilityLabel(title).accessibilityValue(label(choice)).help(title)
    }
}

struct SwitchLine: View {
    let title: String
    var icon: String? = nil
    var detail: String? = nil
    @Binding var on: Bool
    @Environment(\.isEnabled) private var enabled
    var body: some View {
        Toggle(isOn: $on) {
            HStack(spacing: 11) {
                if let icon {
                    Image(systemName: icon).font(.system(size: 14))
                        .foregroundStyle(Color.quiet)
                        .frame(width: 20).accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 13))
                    if let detail {
                        Text(detail).font(.system(size: 12)).foregroundStyle(Color.quiet)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 4)
            }.contentShape(Rectangle())
        }.toggleStyle(TrackToggleStyle())
    }
}
/// A checked state stays visible when a floating panel resigns key.
struct TrackToggleStyle: ToggleStyle {
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiate
    @Environment(\.accessibilityReduceMotion) private var reduce
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            HStack(spacing: 10) {
                configuration.label
                ZStack(alignment: configuration.isOn ? .trailing : .leading) {
                    Capsule(style: .circular).fill(configuration.isOn ? Color.cobalt : Color.adaptive(0xBFBFC4, 0x5E5E62))
                        .overlay(Capsule(style: .circular).strokeBorder(Color.rule, lineWidth: 0.6))
                    Circle().fill(.white).frame(width: 15, height: 15).shadow(color: .black.opacity(0.25), radius: 1, y: 0.5)
                        .overlay {
                            if configuration.isOn && differentiate {
                                Image(systemName: "checkmark").font(.system(size: 9, weight: .bold)).foregroundStyle(.black)
                            }
                        }.padding(2)
                }.frame(width: 33, height: 19)
                    .animation(reduce ? nil : .snappy(duration: 0.17), value: configuration.isOn)
            }.contentShape(Rectangle())
        }.buttonStyle(.plain).opacity(enabled ? 1 : 0.45)
            .accessibilityRepresentation { Toggle(isOn: configuration.$isOn) { configuration.label } }
    }
}
struct SegmentStrip<Value: Hashable, Label: View>: View {
    @Binding var selection: Value
    let items: [Value]
    var height: CGFloat = 28
    var stretch = false
    var name: (Value) -> String
    @ViewBuilder var label: (Value) -> Label
    @Environment(\.accessibilityReduceMotion) private var reduce
    @Namespace private var highlight

    var body: some View {
        HStack(spacing: 1) {
            ForEach(items, id: \.self) { item in
                let chosen = selection == item
                Button {
                    withAnimation(reduce ? nil : .snappy(duration: 0.2)) { selection = item }
                } label: {
                    label(item)
                        .foregroundStyle(chosen ? Color.ink : Color.quiet)
                        .frame(maxWidth: stretch ? .infinity : nil)
                        .frame(height: height - 4)
                        .background {
                            if chosen {
                                RoundedRectangle(cornerRadius: 5, style: .continuous)
                                    .fill(Color.segment)
                                    .shadow(color: .black.opacity(0.16), radius: 1, y: 0.5)
                                    .matchedGeometryEffect(id: "position", in: highlight)
                            }
                        }
                }.buttonStyle(RowStyle(radius: 5))
                    .help(name(item)).accessibilityLabel(name(item)).accessibilityAddTraits(chosen ? .isSelected : [])
            }
        }.padding(2)
            .background(Color.subtle, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
    }
}

struct IconGroupLabel: View {
    let symbol: String
    let title: String
    var size: CGFloat = 13
    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: symbol).font(.system(size: size, weight: .medium))
            Text(title).lineLimit(1)
        }
    }
}
struct ToolDivider: View {
    var body: some View { Hairline(vertical: true).frame(height: 18).padding(.horizontal, 5) }
}

struct DocumentState: View {
    var failed: Bool
    var redacted = false
    var compact = false
    var body: some View {
        HStack(spacing: 5) {
            if failed || redacted {
                Image(systemName: failed ? "exclamationmark.triangle.fill" : "lock.fill")
                    .font(.system(size: 10, weight: .semibold)).foregroundStyle(failed ? Color.red : Color.quiet)
            }
            if failed {
                Text(compact ? "Save failed" : "Save failed. Export a copy.").foregroundStyle(.red)
            } else if redacted {
                Text(compact ? "Original in history" : "History keeps the unredacted original")
            } else {
                Text(compact ? "Saved" : "Saved in history")
            }
        }.lineLimit(1).font(.system(size: 11)).foregroundStyle(Color.quiet)
            .help(failed ? "Save a copy outside history." : redacted ? "Copy and export flatten redactions. Local history and editable projects retain the original." : "Your edits are kept with the original in local history.")
    }
}

/// Editors and history draw their toolbar in the title bar, beside the
/// window buttons. The name sits where a document title would.
struct WindowBar<Content: View>: View {
    static var height: CGFloat { WindowHub.barHeight }
    var leading: CGFloat = 80
    @ViewBuilder var content: () -> Content
    var body: some View {
        HStack(spacing: 4, content: content)
            .padding(.leading, leading).padding(.trailing, 11)
            .frame(height: Self.height).frame(maxWidth: .infinity)
            .background { Color.chrome.overlay(WindowDragArea()) }
            .overlay(alignment: .bottom) { Hairline() }
            .allowsWindowActivationEvents()
    }
}

struct BarTitle<Detail: View>: View {
    let name: String
    @ViewBuilder var detail: () -> Detail
    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(name).font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.ink)
                .lineLimit(1).truncationMode(.middle).accessibilityAddTraits(.isHeader)
            detail().font(.system(size: 11)).foregroundStyle(Color.quiet).lineLimit(1)
        }.allowsHitTesting(false).help(name)
    }
}
