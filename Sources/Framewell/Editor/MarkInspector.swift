import SwiftUI

struct MarkInspector: View {
    @ObservedObject var model: ImageModel
    private var tool: Tool { model.activeTool }

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            HStack(spacing: 5) {
                Image(systemName: tool.icon).font(.system(size: 18, weight: .medium)).foregroundStyle(Color.brand).frame(width: 22)
                Text(tool.rawValue).font(.indexHeading(22)).tracking(-0.65).padding(.leading, 4)
                Spacer()
                if model.mark != nil {
                    ToolIcon("plus.square.on.square", "Duplicate (⌘D)", action: model.duplicate)
                    ToolIcon("trash", "Delete", action: model.remove)
                }
            }
            if tool == .select && model.mark == nil {
                InlineTip(text: "Select a mark to move or resize it. Use the arrow keys to nudge it.")
            }
            if tool.hasColor {
                Rule(weight: 1)
                HStack {
                    SectionHeading("Color")
                    Text(model.binding(\.ink).wrappedValue.hex).foregroundStyle(Color.quiet)
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                }
                Swatches(color: model.binding(\.ink))
            }
            if tool.hasWidth {
                Scrubber(name: tool == .blur || tool == .pixelate ? "Strength" : "Stroke", value: model.binding(\.weight), range: 1...36, suffix: " px")
            }
            if tool.isLine {
                Scrubber(name: "Curve", value: model.binding(\.curve), range: -75...75, step: 5, suffix: "%")
            }
            if [.highlight, .focus, .image].contains(tool) {
                Scrubber(name: "Opacity", value: model.binding(\.opacity), range: tool == .image ? 0...100 : 10...90, suffix: "%")
            }
            if [.box, .oval].contains(tool) { SwitchLine(title: "Fill shape", on: model.binding(\.fill)) }
            if [.text, .step].contains(tool) {
                Scrubber(name: "Size", value: model.binding(\.fontSize), range: 10...160, suffix: " px")
                if tool == .text {
                    SwitchLine(title: "Dark background", on: model.binding(\.caption))
                    if let mark = model.mark {
                        Button("Edit Text…") { model.pendingText = mark }.buttonStyle(SoftButtonStyle(height: 29, wide: true))
                    } else { InlineTip(text: "Click the image to add text.") }
                } else if let mark = model.mark {
                    Stepper("Step \(mark.number)", value: Binding(get: { mark.number }, set: { n in
                        if let i = model.selectedIndex { model.commit { $0.marks[i].number = n } }
                    }), in: 1...99)
                }
            }
            if tool == .redact {
                InlineTip(text: "The black box permanently covers pixels on export. The editable original stays in history.", icon: "lock.fill", warning: true)
            }
            if [.blur, .pixelate].contains(tool) {
                InlineTip(text: "Use Redact for private details. Blur and pixelation can leave them readable.", icon: "lock.fill", warning: true)
            }
            if tool == .crop { crop }
            if model.mark != nil { placement }
        }.font(.system(size: 12))
        if !model.document.marks.isEmpty && tool != .crop {
            Hairline()
            layers
        } else if model.mark == nil && [.arrow, .line, .box, .oval, .pen, .highlight, .step, .focus].contains(tool) {
            Hairline()
            InlineTip(text: hint, icon: "cursorarrow")
        }
    }

    @ViewBuilder private var crop: some View {
        InlineTip(text: "Drag a crop area and press Return to apply it.")
        HStack {
            SectionHeading("Aspect ratio")
            ChoiceMenu(title: "Crop aspect ratio", choice: $model.cropRatio, options: Format.allCases) { $0 == .native ? "Free" : $0.rawValue }
                .onChange(of: model.cropRatio) { model.cropDraft = nil }
        }
        if let rect = model.cropDraft { Text(rect.size.pixels + " px").monospacedDigit().foregroundStyle(Color.quiet) }
        HStack {
            Button("Cancel") { model.choose(.select) }.buttonStyle(SoftButtonStyle(height: 30))
            Button("Apply Crop", action: model.applyCrop).buttonStyle(PrimaryStyle(height: 30, wide: true)).disabled(model.cropDraft == nil)
        }
    }

    private var placement: some View {
        HStack(spacing: 5) {
            if model.tool != .select {
                Button { model.tool = .select } label: { IconGroupLabel(symbol: "cursorarrow", title: "Move") }
                    .buttonStyle(SoftButtonStyle(height: 29)).help("Move this annotation")
            }
            Spacer()
            if model.document.marks.count > 1, tool != .redact {
                let marks = model.document.marks.filter { $0.tool != .redact }
                ToolIcon("square.3.layers.3d.bottom.filled", "Send to back") { model.reorder(false) }
                    .disabled(marks.first?.id == model.selected)
                ToolIcon("square.3.layers.3d.top.filled", "Bring to front") { model.reorder(true) }
                    .disabled(marks.last?.id == model.selected)
            }
        }
    }

    private var layers: some View {
        let marks = model.document.marks
        let ordered = marks.reversed().filter { $0.tool == .redact } + marks.reversed().filter { $0.tool != .redact }
        return VStack(alignment: .leading, spacing: 3) {
            HStack {
                SectionHeading("Layers")
                Text("\(marks.count)").font(.system(size: 12, weight: .medium)).foregroundStyle(Color.quiet)
            }.padding(.bottom, 6)
            ForEach(ordered) { mark in
                let selected = mark.id == model.selected
                Button {
                    model.choose(.select)
                    model.selected = mark.id
                } label: {
                    HStack(spacing: 9) {
                        Image(systemName: mark.tool.icon).frame(width: 18).font(.system(size: 13, weight: .medium))
                        Text(layerName(mark)).lineLimit(1).font(.system(size: 12.5, weight: selected ? .semibold : .medium))
                        Spacer()
                        if mark.tool.hasColor {
                            Circle().fill(mark.style.ink.color).frame(width: 11, height: 11)
                                .overlay(Circle().strokeBorder(Color.rule, lineWidth: 0.7))
                        } else if mark.tool == .redact {
                            Image(systemName: "lock.fill").font(.system(size: 11))
                        }
                    }.padding(.horizontal, 10).frame(height: 32)
                        .foregroundStyle(selected ? Color.white : Color.ink)
                        .background(selected ? Color.cobalt : .clear, in: RoundedRectangle(cornerRadius: 5))
                }.buttonStyle(RowStyle(radius: 8)).accessibilityLabel(layerName(mark))
                    .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
    }

    private func layerName(_ mark: Mark) -> String {
        if mark.tool == .text { return mark.text }
        if mark.tool == .step { return "Step \(mark.number)" }
        if mark.tool == .image { return "Image" }
        return mark.tool.rawValue
    }

    private var hint: String {
        switch tool {
        case .arrow, .line: return "Drag to draw. Hold Shift to snap to 45° angles."
        case .box, .oval: return "Drag to draw. Hold Shift to keep both sides the same size."
        case .step: return "Click to add step \(model.nextNumber). Each new step is numbered automatically."
        case .focus: return "Drag around a detail to dim the rest of the screenshot."
        case .highlight: return "Drag across the detail you want to highlight."
        default: return "Drag to draw. Hold Space to pan."
        }
    }
}

extension Ink {
    var hex: String {
        let channels = [r, g, b].map { Int(($0.clamped(0, 1) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", channels[0], channels[1], channels[2])
    }
}

struct Swatches: View {
    @Binding var color: Ink
    private var isPreset: Bool { Ink.marks.contains(color) }

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 7), count: 5), spacing: 11) {
            ForEach(Ink.marks, id: \.self) { ink in
                let active = color == ink
                Button { color = ink } label: {
                    RoundedRectangle(cornerRadius: 4).fill(ink.color).frame(height: 26)
                        .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Color.rule, lineWidth: 0.8))
                        .overlay {
                            if active {
                                Image(systemName: "checkmark").font(.system(size: 11, weight: .bold))
                                    .foregroundStyle(ink.r * 0.299 + ink.g * 0.587 + ink.b * 0.114 > 0.64 ? .black : .white)
                            }
                        }.overlay(RoundedRectangle(cornerRadius: 7).inset(by: -3).strokeBorder(active ? Color.brand : .clear, lineWidth: 1.8))
                }.buttonStyle(.plain).help(ink.hex).accessibilityLabel("Set color to \(ink.hex)")
                    .accessibilityAddTraits(active ? .isSelected : [])
            }
            ColorPicker("Custom color", selection: Binding(get: { color.color }, set: { color = Ink($0) }), supportsOpacity: false)
                .labelsHidden().scaleEffect(1.45).frame(maxWidth: .infinity).frame(height: 26)
                .clipShape(RoundedRectangle(cornerRadius: 4))
                .overlay {
                    RoundedRectangle(cornerRadius: 4).fill(AngularGradient(colors: Ink.marks.prefix(7).map(\.color) + [Ink.coral.color], center: .center))
                        .overlay(RoundedRectangle(cornerRadius: 2).fill(isPreset ? Color.surface : color.color).padding(3))
                        .overlay(RoundedRectangle(cornerRadius: 7).inset(by: -3).strokeBorder(isPreset ? .clear : Color.brand, lineWidth: 1.8))
                        .allowsHitTesting(false)
                }
                .help("Custom color")
        }.padding(.vertical, 3)
    }
}
