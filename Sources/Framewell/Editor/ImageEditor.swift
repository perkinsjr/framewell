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
            let compact = proxy.size.width < 1060
            VStack(spacing: 0) {
                toolbar(compact: compact)
                HStack(spacing: 0) {
                    VStack(spacing: 0) {
                        workspace.background(Color.stage)
                        Hairline()
                        status(compact: compact)
                    }
                    if showInspector {
                        Hairline(vertical: true)
                        inspector.frame(width: compact ? 244 : 260).transition(.move(edge: .trailing).combined(with: .opacity))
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
                    RoundedRectangle(cornerRadius: 8).inset(by: 6)
                        .fill(Color.brand.opacity(0.07))
                        .strokeBorder(Color.brand, style: StrokeStyle(lineWidth: 2, dash: [6,4]))
                        .allowsHitTesting(false)
                }
            }
    }

    private func toolbar(compact: Bool) -> some View {
        WindowBar {
            BarTitle(name: model.item.title) {
                DocumentState(failed: model.saveError, redacted: false, compact: true)
            }.frame(minWidth: 44, maxWidth: compact ? 92 : 132, alignment: .leading).padding(.trailing, 4)
            ToolIcon("arrow.uturn.backward", "Undo (⌘Z)", action: model.undo).disabled(!model.canUndo)
            ToolIcon("arrow.uturn.forward", "Redo (⇧⌘Z)", action: model.redo).disabled(!model.canRedo)
            ToolDivider()
            MarkPalette(model: model, compact: compact, reveal: { showInspector = true })
            Spacer(minLength: 2)
            if model.busy { ProgressView().controlSize(.small).padding(.horizontal, 4) }
            more
            HStack(spacing: 6) {
                if compact {
                    ToolIcon("doc.on.doc", "Copy edited image (⌘C)", action: model.copy)
                } else {
                    Button("Copy", action: model.copy).buttonStyle(SoftButtonStyle()).help("Copy edited image (⌘C)")
                }
                Button("Save as…", action: model.save).buttonStyle(PrimaryStyle()).help("Save the edited image (⌘S)")
            }.fixedSize().disabled(model.busy)
            ToolIcon("sidebar.right", showInspector ? "Hide inspector" : "Show inspector", selected: showInspector) {
                withAnimation(reduce ? nil : .smooth(duration: 0.19)) { showInspector.toggle() }
            }.padding(.leading, 2)
        }
    }

    private var more: some View {
        Menu {
            Button("Rotate Left", systemImage: "rotate.left") { model.commit { $0.turns = ($0.turns + 3) % 4 }; model.fit() }
            Button("Rotate Right", systemImage: "rotate.right") { model.commit { $0.turns = ($0.turns + 1) % 4 }; model.fit() }
            Button("Flip Horizontally", systemImage: "arrow.left.and.right.righttriangle.left.righttriangle.right") { model.commit { $0.flip.toggle() } }
            Button("Resize Export…", systemImage: "arrow.up.left.and.arrow.down.right") { resize = true }
            Divider()
            Button("Copy Text or QR Code", systemImage: "text.viewfinder", action: model.ocr).disabled(model.busy)
            Button("Pin Above Windows", systemImage: "pin", action: model.pin).disabled(model.busy)
            Divider()
            Button("Save Editable Project…", systemImage: "doc.badge.plus", action: saveEditable)
        } label: {
            Image(systemName: "ellipsis").font(.system(size: 14)).foregroundStyle(Color.ink).frame(width: 28, height: 28)
        }.menuStyle(.button).buttonStyle(RowStyle()).menuIndicator(.hidden).fixedSize()
            .help("Rotate, resize, pin and more").accessibilityLabel("More image commands")
    }

    private var inspector: some View {
        VStack(spacing: 0) {
            IndexStrip(selection: $model.frameTab, items: [false, true],
                       name: { $0 ? "Canvas" : "Markup" }) { frame in
                Text(frame ? "Canvas" : "Markup").font(.system(size: 12, weight: .medium))
            }.padding(.horizontal, 14).padding(.top, 14)
            ScrollView {
                VStack(alignment: .leading, spacing: 15) {
                    if model.frameTab {
                        BackgroundControls(style: model.framing)
                        Button { model.commit { $0.style = FrameStyle() } } label: {
                            IconGroupLabel(symbol: "arrow.counterclockwise", title: "Reset canvas")
                        }.buttonStyle(SoftButtonStyle(wide: true))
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
                }.padding(14)
            }.id(model.frameTab)
        }.background(Color.panel)
    }

    private func status(compact: Bool) -> some View {
        HStack(spacing: 11) {
            Button { resize = true } label: {
                Text(model.size.pixels + " px").font(.system(size: 11)).monospacedDigit().padding(.horizontal, 5).frame(height: 27)
            }.buttonStyle(RowStyle(radius: 5)).help("Resize exported image")
            DocumentState(failed: model.saveError, redacted: model.document.marks.contains { $0.tool == .redact }, compact: compact)
            Spacer(minLength: 4)
            ChoiceMenu(title: "Export format", choice: $model.format, options: [UTType.png, .jpeg, .tiff], compact: true) { type in
                type == .jpeg ? "JPEG" : type == .tiff ? "TIFF" : "PNG"
            }.disabled(model.busy)
            HStack(spacing: 5) {
                Image(systemName: "hand.draw")
                Text("Drag PNG")
            }.font(.system(size: 11, weight: .medium)).foregroundStyle(Color.ink)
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
                        .font(.system(size: 11)).frame(width: 44, height: 24)
                }.menuStyle(.button).buttonStyle(RowStyle(radius: 6)).menuIndicator(.hidden).fixedSize().help("Zoom relative to fit")
                ToolIcon("plus", "Zoom in (⌘+)") { model.zoom = min(12, model.zoom * 1.25) }.disabled(model.zoom >= 12)
                ToolIcon("arrow.down.right.and.arrow.up.left", "Fit to window (⌘0)", action: model.fit)
            }
        }.foregroundStyle(Color.quiet).padding(.leading, 9).padding(.trailing, 8).frame(height: 34).background(Color.panel)
    }
}

private struct MarkPalette: View {
    @ObservedObject var model: ImageModel
    let compact: Bool
    let reveal: () -> Void
    private let sections: [[Tool]] = [
        [.select],
        [.arrow, .line, .box, .oval],
        [.pen, .highlight, .text, .step],
        [.focus, .redact, .pixelate, .blur],
        [.crop, .image]
    ]

    var body: some View {
        HStack(spacing: compact ? 0 : 1) {
            ForEach(sections.indices, id: \.self) { index in
                if index > 0 && !compact { Hairline(vertical: true).frame(height: 18).padding(.horizontal, 4) }
                ForEach(sections[index]) { tool in
                    let active = model.tool == tool
                    Button {
                        model.choose(tool)
                        reveal()
                    } label: {
                        Image(systemName: tool.icon).font(.system(size: 13.5))
                            .foregroundStyle(active ? Color.white : Color.ink)
                            .frame(width: 27, height: 27)
                            .background(active ? Color.cobalt : .clear, in: RoundedRectangle(cornerRadius: 6))
                    }.buttonStyle(RowStyle())
                        .help("\(tool.rawValue)  (\(tool.shortcut.uppercased()))")
                        .accessibilityLabel(tool.rawValue).accessibilityAddTraits(active ? .isSelected : [])
                }
            }
        }.fixedSize().accessibilityElement(children: .contain).accessibilityLabel("Markup tools")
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
