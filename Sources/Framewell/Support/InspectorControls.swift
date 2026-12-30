import SwiftUI

struct Scrubber: View {
    let name: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    var step: Double = 1
    var suffix: String = ""
    @State private var entry: String?
    @FocusState private var typing: Bool

    private var digits: Int { step >= 1 ? 0 : (step < 0.1 ? 2 : 1) }
    private var number: String { value.formatted(.number.precision(.fractionLength(0...digits))) }
    private func snap(_ proposal: Double) {
        guard proposal.isFinite, step > 0 else { return }
        let snapped = range.lowerBound + ((proposal - range.lowerBound) / step).rounded() * step
        let next = proposal >= range.upperBound ? range.upperBound : snapped.clamped(range.lowerBound, range.upperBound)
        if abs(next - value) > 0.000001 { value = next }
    }

    private func submit() {
        defer { entry = nil }
        guard let entry, entry != number,
              let proposed = try? Double(entry.trimmingCharacters(in: .whitespaces), format: .number),
              proposed.isFinite else { return }
        // Arrow curves, in particular, can begin between the rail's coarse stops.
        let scale = pow(10.0, Double(digits))
        let next = (proposed.clamped(range.lowerBound, range.upperBound) * scale).rounded() / scale
        if abs(next - value) > 0.000001 { value = next }
    }

    var body: some View {
        VStack(spacing: 2) {
            HStack {
                Text(name).font(.system(size: 12.5, weight: .medium))
                Spacer(minLength: 4)
                if entry != nil {
                    TextField(name, text: Binding(get: { entry ?? number }, set: { entry = $0 }))
                        .multilineTextAlignment(.trailing).textFieldStyle(.plain)
                        .padding(.horizontal, 6).frame(width: 64, height: 22)
                        .background(Color.field, in: RoundedRectangle(cornerRadius: 6))
                        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color.brand))
                        .focused($typing).onAppear { typing = true }
                        .onSubmit(submit).onExitCommand { entry = nil }
                        .onChange(of: typing) { if !typing { submit() } }
                } else {
                    Button { entry = number } label: {
                        Text(number + suffix).font(.system(size: 11.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(Color.ink).lineLimit(1).padding(.horizontal, 7)
                            .frame(minWidth: 51, minHeight: 22)
                            .background(Color.surface, in: RoundedRectangle(cornerRadius: 6))
                            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color.rule, lineWidth: 0.8))
                    }.buttonStyle(RowStyle(radius: 6)).help("Enter an exact value for \(name.lowercased())")
                        .accessibilityLabel("Set \(name)").accessibilityValue(number + suffix)
                }
            }
            ValueRail(name: name, value: Binding(get: { value }, set: snap), range: range, step: step)
        }
    }
}

struct ValueRail: View {
    let name: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    var step: Double = 1
    @State private var over = false
    @State private var dragging = false
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduce

    var body: some View {
        GeometryReader { geo in
            let diameter: CGFloat = 14
            let width = max(1, geo.size.width - diameter)
            let extent = max(0.0000001, range.upperBound - range.lowerBound)
            let position = width * ((value - range.lowerBound) / extent).clamped(0, 1)
            let base = range.lowerBound < 0 && range.upperBound > 0 ? width * (-range.lowerBound / extent) : 0
            ZStack(alignment: .leading) {
                Capsule().fill(Color.adaptive(0xD6D5CE, 0x505053)).frame(height: 4)
                Capsule().fill(Color.brand)
                    .frame(width: abs(position - base) + (base == 0 ? diameter / 2 : 0), height: 4)
                    .offset(x: min(base, position) + (base == 0 ? 0 : diameter / 2))
                Circle().fill(.white)
                    .overlay(Circle().strokeBorder(Color.black.opacity(0.16), lineWidth: 0.6))
                    .frame(width: diameter, height: diameter)
                    .shadow(color: .black.opacity(0.18), radius: 1.4, y: 0.8)
                    .scaleEffect((over || dragging) && enabled && !reduce ? 1.12 : 1)
                    .offset(x: position)
            }.frame(maxHeight: .infinity).contentShape(Rectangle())
                .overlay {
                    PointerSurface { event in
                        dragging = !event.finished
                        value = range.lowerBound + ((event.position.x - diameter / 2) / width).clamped(0, 1) * extent
                    }
                }
                .onHover { over = $0 }
                .animation(reduce ? nil : .easeOut(duration: 0.12), value: over)
        }.frame(height: 17).opacity(enabled ? 1 : 0.45)
            .accessibilityRepresentation {
                Slider(value: $value, in: range, step: step) { Text(name) }
            }
    }
}

struct BackgroundControls: View {
    @Binding var style: FrameStyle
    var includeNone = true
    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack {
                SectionHeading("Aspect ratio")
                ChoiceMenu(title: "Aspect ratio", choice: $style.format, options: Format.allCases,
                           icon: "aspectratio", compact: true) { $0 == .native ? "Fit" : $0.rawValue }
            }
            Hairline()
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    SectionHeading("Background")
                    Text(style.background.rawValue).font(.system(size: 12)).foregroundStyle(Color.quiet)
                }
                LazyVGrid(columns: Array(repeating: .init(.flexible(), spacing: 9), count: 2), spacing: 9) {
                    ForEach(Background.featured) { preset($0, height: 47) }
                }
                LazyVGrid(columns: Array(repeating: .init(.flexible(), spacing: 8), count: 4), spacing: 8) {
                    ForEach(Background.swatches.filter { includeNone || $0 != .none }) { bg in
                        preset(bg, height: 31)
                    }
                }
                if style.background == .custom {
                    ColorPicker("Fill color", selection: Binding(get: { style.custom.color }, set: { style.custom = Ink($0) }), supportsOpacity: false)
                }
            }
            Hairline()
            Scrubber(name: "Padding", value: $style.padding, range: 0...40, suffix: "%")
            Scrubber(name: "Corners", value: $style.corner, range: 0...8, step: 0.2, suffix: "%")
            Scrubber(name: "Shadow", value: $style.shadow, range: 0...90, suffix: "%")
        }.font(.system(size: 12))
    }

    private func preset(_ bg: Background, height: CGFloat) -> some View {
        let active = style.background == bg
        let radius: CGFloat = height > 36 ? 10 : 7
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return Button {
            var next = style
            next.set(bg)
            style = next
        } label: {
            ZStack {
                if bg == .none {
                    Color.subtle
                    Image(systemName: "nosign").foregroundStyle(Color.quiet)
                } else if bg == .custom {
                    AngularGradient(colors: Ink.marks.prefix(7).map(\.color) + [Ink.coral.color], center: .center)
                    Circle().fill(style.custom.color).frame(width: 24, height: 24)
                        .overlay(Circle().strokeBorder(.white, lineWidth: 1))
                } else {
                    Backdrop(preset: bg)
                }
                if active && bg != .none {
                    Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).foregroundStyle(.white)
                        .frame(width: 18, height: 18).background(.black.opacity(0.52), in: Circle())
                }
            }.frame(height: height).clipShape(shape)
                .overlay(shape.strokeBorder(Color.rule, lineWidth: 0.8))
                .overlay(RoundedRectangle(cornerRadius: radius + 3, style: .continuous).inset(by: -3).strokeBorder(active ? Color.brand : .clear, lineWidth: 2))
        }.buttonStyle(RowStyle(radius: 7)).help(bg.rawValue).accessibilityLabel(bg.rawValue)
            .accessibilityAddTraits(active ? .isSelected : [])
    }
}

struct InlineTip: View {
    var text: String
    var icon = "info.circle"
    var warning = false
    var body: some View {
        HStack(alignment: .top, spacing: 7) {
            Image(systemName: icon).font(.system(size: 13, weight: .medium))
                .foregroundStyle(warning ? Color.ember : Color.brand)
            Text(text).font(.system(size: 12)).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
                .foregroundStyle(Color.quiet).frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
struct InspectorMenu<Items: View>: View {
    let title: String
    let symbol: String
    let value: String
    @ViewBuilder var items: () -> Items

    var body: some View {
        Menu {
            items()
        } label: {
            HStack(spacing: 9) {
                Image(systemName: symbol).foregroundStyle(Color.brand)
                Text(value).font(.system(size: 12.5, weight: .medium)).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 2)
                Image(systemName: "chevron.down").font(.system(size: 10, weight: .bold)).foregroundStyle(Color.quiet)
            }.padding(.horizontal, 10).frame(height: 32)
                .background(Color.surface, in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.rule, lineWidth: 0.7))
        }.menuStyle(.button).buttonStyle(RowStyle(radius: 8)).menuIndicator(.hidden)
            .accessibilityLabel(title).accessibilityValue(value)
    }
}
