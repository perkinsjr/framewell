import SwiftUI
import UniformTypeIdentifiers

struct ImageEditor: View {
    @ObservedObject var model: ImageModel
    var saveEditable: () -> Void = {}
    @State private var resize = false
    @State private var showInspector = true
    @State private var dropTarget = false
    @Environment(\.accessibilityReduceMotion) private var reduce

    var body: some View {
        GeometryReader { proxy in
            let compact = proxy.size.width < 1070
            VStack(spacing: 0) {
                toolbar(compact: compact)
                Rule()
                HStack(spacing: 0) {
                    VStack(spacing: 0) {
                        VStack(spacing: 0) {
                            MarkPalette(model: model, reveal: { showInspector = true })
                            workspace
                        }.background(WorkspaceBackdrop())
                        Hairline()
                        status(compact: compact)
                    }
                    if showInspector {
                        Hairline(vertical: true)
                        inspector.frame(width: compact ? 253 : 275).transition(.move(edge: .trailing).combined(with: .opacity))
                    }
                }.clipped()
            }
        }.background(Color.panel)
            .sheet(item: $model.pendingText) { mark in
                CaptionEditor(initial: mark, save: model.addText, cancel: { model.pendingText = nil })
            }
            .sheet(isPresented: $resize) { OutputSizeSheet(model: model) }
    }

    private var workspace: some View {
        CanvasHost(model: model).frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipped()
            .dropDestination(for: URL.self) { urls, _ in
                let files = urls.filter(\.isFileURL)
                guard !files.isEmpty else { return false }
                model.insertFiles(files)
                showInspector = true
                return true
            } isTargeted: { dropTarget = $0 }
            .overlay {
                if dropTarget {
                    RoundedRectangle(cornerRadius: 12).inset(by: 8)
                        .fill(Color.brand.opacity(0.07))
                        .strokeBorder(Color.brand, style: StrokeStyle(lineWidth: 2, dash: [6,4]))
                        .allowsHitTesting(false)
                }
            }
    }

    private func toolbar(compact: Bool) -> some View {
        HStack(spacing: 4) {
            EditorHeading(name: "Image", compact: compact)
            ToolDivider()
            ToolIcon("arrow.uturn.backward", "Undo (⌘Z)", action: model.undo).disabled(!model.canUndo)
            ToolIcon("arrow.uturn.forward", "Redo (⇧⌘Z)", action: model.redo).disabled(!model.canRedo)
            ToolDivider()
            ToolIcon("rotate.left", "Rotate left") { model.commit { $0.turns = ($0.turns + 3) % 4 }; model.fit() }
            ToolIcon("rotate.right", "Rotate right") { model.commit { $0.turns = ($0.turns + 1) % 4 }; model.fit() }
            ToolIcon("arrow.left.and.right.righttriangle.left.righttriangle.right", "Flip horizontally") { model.commit { $0.flip.toggle() } }
            if compact {
                ToolIcon("arrow.up.left.and.arrow.down.right", "Resize export") { resize = true }
            } else {
                Button { resize = true } label: { IconGroupLabel(symbol: "arrow.up.left.and.arrow.down.right", title: "Resize") }
                    .buttonStyle(SoftButtonStyle(height: 31, bordered: false))
            }
            ToolDivider()
            ToolIcon("text.viewfinder", "Copy text or QR code", action: model.ocr).disabled(model.busy)
            ToolIcon("pin", "Pin above windows", action: model.pin).disabled(model.busy)
            Spacer(minLength: 4)
            if model.busy { ProgressView().controlSize(.small).padding(.horizontal, 4) }
            if compact {
                ToolIcon("doc.badge.plus", "Save an editable project (⇧⌘S)", action: saveEditable)
            } else {
                Button(action: saveEditable) { IconGroupLabel(symbol: "doc.badge.plus", title: "Save project…") }
                    .buttonStyle(SoftButtonStyle(height: 32, bordered: false))
                    .help("Save an editable project outside history (⇧⌘S)")
            }
            ToolDivider()
            HStack(spacing: 8) {
                Button(action: model.copy) { IconGroupLabel(symbol: "doc.on.doc", title: "Copy") }
                    .buttonStyle(SoftButtonStyle()).help("Copy edited image (⌘C)")
                ChoiceMenu(title: "Export format", choice: $model.format, options: [UTType.png, .jpeg, .tiff]) { type in
                    type == .jpeg ? "JPEG" : type == .tiff ? "TIFF" : "PNG"
                }
                Button(action: model.save) { IconGroupLabel(symbol: "square.and.arrow.down", title: "Save as…") }
                    .buttonStyle(PrimaryStyle()).help("Save the edited image (⌘S)")
            }.disabled(model.busy)
            ToolIcon("sidebar.right", showInspector ? "Hide inspector" : "Show inspector", selected: showInspector) {
                withAnimation(reduce ? nil : .smooth(duration: 0.19)) { showInspector.toggle() }
            }.padding(.leading, 6)
        }.padding(.horizontal, 15).frame(height: 55)
    }

    private var inspector: some View {
        VStack(spacing: 0) {
            IndexStrip(selection: $model.frameTab, items: [false, true], height: 39,
                         name: { $0 ? "Canvas" : "Markup" }) { frame in
                IconGroupLabel(symbol: frame ? "rectangle.inset.filled" : "pencil.tip", title: frame ? "Canvas" : "Markup")
                    .font(.system(size: 12.5, weight: .semibold))
            }.padding(.horizontal, 13).padding(.top, 13)
            ScrollView {
                VStack(alignment: .leading, spacing: 17) {
                    if model.frameTab {
                        BackgroundControls(style: model.framing)
                        Button { model.commit { $0.style = FrameStyle() } } label: {
                            IconGroupLabel(symbol: "arrow.counterclockwise", title: "Reset canvas")
                        }.buttonStyle(SoftButtonStyle(height: 30, wide: true))
                            .disabled(model.document.style == FrameStyle())
                    } else {
                        MarkInspector(model: model)
                    }
                    if model.document.crop != nil {
                        Button {
                            model.commit { $0.crop = nil }
                            model.fit()
                        } label: { IconGroupLabel(symbol: "crop", title: "Restore uncropped image") }
                            .buttonStyle(SoftButtonStyle(height: 30, wide: true))
                    }
                }.padding(.horizontal, 19).padding(.bottom, 19).padding(.top, 15)
            }.id(model.frameTab)
        }.background(Color.panel)
    }

    private func status(compact: Bool) -> some View {
        HStack(spacing: 11) {
            Button { resize = true } label: {
                Text(model.size.pixels + " px").font(.system(size: 12, weight: .medium)).monospacedDigit().padding(.horizontal, 5).frame(height: 27)
            }.buttonStyle(RowStyle(radius: 6)).help("Resize exported image")
            Hairline(vertical: true).frame(height: 14)
            DocumentState(failed: model.saveError, redacted: model.document.marks.contains { $0.tool == .redact }, compact: compact)
            Spacer(minLength: 4)
            HStack(spacing: 5) {
                Image(systemName: "hand.draw")
                Text("Drag PNG")
            }.font(.system(size: 12, weight: .medium)).foregroundStyle(Color.brand)
                .contentShape(Rectangle()).onDrag { model.drag() }.help("Drag the edited PNG to another app")
            Hairline(vertical: true).frame(height: 14)
            HStack(spacing: 0) {
                ToolIcon("minus", "Zoom out (⌘−)") { model.zoom = max(0.1, model.zoom / 1.25) }
                    .disabled(model.zoom <= 0.1)
                Menu {
                    Button("Fit to Window", action: model.fit)
                    Divider()
                    ForEach([25,50,75,100,125,150,200,300,400], id: \.self) { percentage in
                        Button("\(percentage)%") { model.zoom = CGFloat(percentage) / 100 }
                    }
                } label: {
                    Text("\(Int((model.zoom * 100).rounded()))%").monospacedDigit()
                        .font(.system(size: 12, weight: .medium)).frame(width: 48, height: 25)
                }.menuStyle(.button).buttonStyle(RowStyle(radius: 6)).menuIndicator(.hidden).fixedSize().help("Zoom relative to fit")
                ToolIcon("plus", "Zoom in (⌘+)") { model.zoom = min(12, model.zoom * 1.25) }.disabled(model.zoom >= 12)
                ToolIcon("arrow.down.right.and.arrow.up.left", "Fit to window (⌘0)", action: model.fit)
            }
        }.foregroundStyle(Color.quiet).padding(.horizontal, 12).frame(height: 39)
    }
}

private struct MarkPalette: View {
    @ObservedObject var model: ImageModel
    let reveal: () -> Void
    private let sections: [[Tool]] = [
        [.select],
        [.arrow, .line, .box, .oval],
        [.pen, .highlight, .text, .step],
        [.focus, .redact, .pixelate, .blur],
        [.crop, .image]
    ]

    var body: some View {
        HStack(spacing: 0) {
            ForEach(sections.indices, id: \.self) { index in
                if index > 0 { Hairline(vertical: true).frame(height: 20).padding(.horizontal, 7) }
                ForEach(sections[index]) { tool in
                    let active = model.tool == tool
                    Button {
                        model.choose(tool)
                        reveal()
                    } label: {
                        Image(systemName: tool.icon)
                            .font(.system(size: 16, weight: active ? .semibold : .medium))
                            .foregroundStyle(active ? Color.white : Color.ink)
                            .frame(maxWidth: 42, maxHeight: 33)
                            .background(active ? Color.cobalt : .clear, in: RoundedRectangle(cornerRadius: 10))
                    }.buttonStyle(RowStyle(radius: 10))
                        .help("\(tool.rawValue)  (\(tool.shortcut.uppercased()))")
                        .accessibilityLabel(tool.rawValue).accessibilityAddTraits(active ? .isSelected : [])
                }
            }
        }.padding(.horizontal, 6).frame(height: 44)
            .controlSurface(radius: 15)
            .shadow(color: Color.midnight.opacity(0.06), radius: 7, y: 3)
            .padding(.horizontal, 12).padding(.top, 12)
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .contain).accessibilityLabel("Markup tools")
    }
}

struct OutputSizeSheet: View {
    @ObservedObject var model: ImageModel
    @Environment(\.dismiss) private var dismiss
    @State private var width = ""
    @FocusState private var focus: Bool
    private var natural: CGSize { model.document.layout(model.original.size).canvas }
    private var height: Int { Int((CGFloat(Int(width) ?? 0) / natural.aspect).clamped(0, 10_000_000).rounded()) }
    private var valid: Bool {
        guard let w = Int(width), (1...65000).contains(w) else { return false }
        return height >= 1 && height <= 100_000 && w * height <= 125_000_000
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 17) {
            DialogHeading(title: "Resize export")
            HStack(spacing: 12) {
                TextField("Width", text: $width).textFieldStyle(.plain).focused($focus)
                    .monospacedDigit().accessibilityLabel("Width in pixels")
                    .padding(.horizontal, 10).frame(width: 102, height: 34)
                    .background(Color.field, in: RoundedRectangle(cornerRadius: 6))
                    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(focus ? Color.brand : Color.rule, lineWidth: focus ? 1.5 : 1))
                Text("px").foregroundStyle(Color.quiet)
                Image(systemName: "link").foregroundStyle(Color.brand).accessibilityHidden(true)
                Text("\(height) px").monospacedDigit().foregroundStyle(Color.ink)
                    .accessibilityLabel("Height \(height) pixels")
            }
            InlineTip(text: valid ? "Height follows the canvas aspect ratio." : "Enter a valid width up to 65,000 px and 125 megapixels.", warning: !valid)
            HStack {
                Button("Original size") { model.commit { $0.targetWidth = nil }; dismiss() }.buttonStyle(SoftButtonStyle(bordered: false))
                Spacer()
                Button("Cancel") { dismiss() }.buttonStyle(SoftButtonStyle()).keyboardShortcut(.cancelAction)
                Button("Apply") {
                    model.commit { $0.targetWidth = Int(width) }
                    dismiss()
                }.buttonStyle(PrimaryStyle()).keyboardShortcut(.defaultAction).disabled(!valid)
            }
        }.padding(23).frame(width: 392).background(Color.panel)
            .onAppear { width = String(Int(model.size.width)); focus = true }
    }
}

struct CaptionEditor: View {
    let initial: Mark
    let save: (Mark) -> Void
    let cancel: () -> Void
    @State private var text = ""
    @FocusState private var focused: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            DialogHeading(title: "Text annotation")
            TextEditor(text: $text).scrollContentBackground(.hidden).font(.system(size: 16)).padding(7).frame(height: 110)
                .background(Color.field, in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(focused ? Color.brand : Color.rule, lineWidth: focused ? 1.5 : 1))
                .focused($focused).accessibilityLabel("Annotation text")
            HStack {
                Spacer()
                Button("Cancel", action: cancel).buttonStyle(SoftButtonStyle()).keyboardShortcut(.cancelAction)
                Button("Apply") {
                    var mark = initial
                    mark.text = text
                    save(mark)
                }.buttonStyle(PrimaryStyle()).keyboardShortcut(.return, modifiers: .command).help("Apply text (⌘Return)")
                    .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }.padding(23).frame(width: 394).background(Color.panel).onAppear { text = initial.text; focused = true }
    }
}
