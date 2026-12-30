import SwiftUI

struct HistoryTile: View {
    let item: Capture
    let files: LibraryFiles
    let actions: CaptureActions
    let layout: HistoryLayout
    var quickLook: () -> Void
    var rename: () -> Void
    @State private var image: NSImage?
    @State private var unreadable = false
    @State private var hover = false
    @Environment(\.accessibilityReduceMotion) private var reduce

    @ViewBuilder private var commands: some View {
        Button(item.isVideo ? "Edit Video" : "Annotate", systemImage: item.isVideo ? "scissors" : "pencil.tip") { actions.edit(item) }
        Button("Quick Look Original", systemImage: "eye", action: quickLook)
        Button("Copy Original", systemImage: "doc.on.doc") { actions.copy(item) }
        Button("Save Original As…", systemImage: "square.and.arrow.down") { actions.save(item) }
        if !item.isVideo {
            Button("Pin Original", systemImage: "pin") { actions.pin(item) }
            Button("Copy Text or QR Code", systemImage: "text.viewfinder") { actions.text(item) }
        }
        Divider()
        Button("Rename…", systemImage: "pencil", action: rename)
        Button("Remove from History…", systemImage: "trash", role: .destructive) { actions.remove(item) }
    }

    var body: some View {
        Group {
            if layout == .grid {
                VStack(alignment: .leading, spacing: 10) {
                    preview
                        .overlay(alignment: .topTrailing) {
                            if hover {
                                quickActions.padding(2).background(Color.surface.opacity(0.97), in: Capsule(style: .circular))
                                    .overlay(Capsule(style: .circular).strokeBorder(Color.rule, lineWidth: 0.6))
                                    .shadow(color: .black.opacity(0.2), radius: 5, y: 2).padding(8)
                                    .transition(.opacity)
                            }
                        }
                    HStack(spacing: 4) {
                        metadata
                        Spacer(minLength: 0)
                        more
                    }.padding(.horizontal, 2)
                }
            } else {
                HStack(spacing: 14) {
                    preview.frame(width: 94)
                    metadata
                    Spacer(minLength: 1)
                    if item.isVideo {
                        Label(item.duration.clock(), systemImage: "play.fill").font(.system(size: 12)).monospacedDigit()
                            .foregroundStyle(Color.quiet)
                    }
                    quickActions
                    more
                }.padding(.horizontal, 10).padding(.vertical, 9)
                    .background(hover ? Color.subtle : .clear)
                    .overlay(alignment: .bottom) { Hairline() }
            }
        }
        .onHover { value in withAnimation(reduce ? nil : .easeOut(duration: 0.12)) { hover = value } }
        .allowsWindowActivationEvents()
        .contextMenu { commands }
        .task(id: item.id) {
            let url = files.thumbnail(item)
            let cg = await Task.detached(priority: .utility) { try? Bitmap.load(url, limit: 640) }.value
            if !Task.isCancelled {
                image = cg?.ns
                unreadable = cg == nil
            }
        }
    }

    private var preview: some View {
        let shape = RoundedRectangle(cornerRadius: layout == .grid ? 13 : 7, style: .continuous)
        return Color.stage.aspectRatio(1.68, contentMode: .fit)
            .overlay {
                if let image {
                    let aspect = image.size.aspect
                    // Fill the thumbnail for landscape captures, fit unusual sizes
                    // so a very tall stitched capture is still recognizable.
                    if (1.29...1.95).contains(aspect) {
                        Image(nsImage: image).resizable().interpolation(.high).scaledToFill()
                    } else {
                        Image(nsImage: image).resizable().interpolation(.high).scaledToFit().padding(5)
                            .shadow(color: .black.opacity(0.13), radius: 4, y: 1)
                    }
                } else if unreadable {
                    Image(systemName: item.kind.icon).font(.title).foregroundStyle(Color.quiet)
                } else {
                    ProgressView().controlSize(.small)
                }
            }
            .overlay(alignment: .bottomLeading) {
                if item.isVideo && layout == .grid {
                    HStack(spacing: 5) {
                        Image(systemName: "play.fill").font(.system(size: 9))
                        Text(item.duration.clock()).font(.system(size: 11, weight: .semibold)).monospacedDigit()
                    }.padding(.horizontal, 8).frame(height: 22)
                        .foregroundStyle(.white).background(.black.opacity(0.72), in: Capsule(style: .circular)).padding(10)
                }
            }
            .clipShape(shape)
            .shadow(color: Color.midnight.opacity(layout == .grid ? 0.08 : 0), radius: 5, y: 2)
            .overlay(shape.strokeBorder(hover ? Color.brand : Color.rule, lineWidth: hover ? 1.8 : 0.75))
            .contentShape(shape)
            .onTapGesture { actions.edit(item) }
            .onDrag { dragProvider(files.source(item)) }
            .focusable()
            .onKeyPress(.return) { actions.edit(item); return .handled }
            .onKeyPress(.space) { quickLook(); return .handled }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(item.title)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { actions.edit(item) }
            .accessibilityAction(named: "Quick Look Original", quickLook)
            .help("Click to edit, press Space for Quick Look or drag the original into another app")
    }

    private var metadata: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(item.title).font(.system(size: 14, weight: .semibold)).tracking(-0.19).lineLimit(1).truncationMode(.middle)
                .help(item.title)
            HStack(spacing: 5) {
                Image(systemName: item.kind.icon).font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Color.brand)
                if layout == .list {
                    Text(item.kind.rawValue)
                    Text("·")
                }
                Text(item.dimensions)
                Text("·")
                Text(item.date, style: .time)
            }.font(.system(size: 11.5)).foregroundStyle(Color.quiet).lineLimit(1)
        }.contentShape(Rectangle()).onTapGesture { actions.edit(item) }
    }

    private var more: some View {
        Menu { commands } label: {
            Image(systemName: "ellipsis").font(.system(size: 13, weight: .bold)).frame(width: 25, height: 29)
                .foregroundStyle(Color.quiet).contentShape(Rectangle())
        }.menuStyle(.button).buttonStyle(RowStyle(radius: 7)).menuIndicator(.hidden).fixedSize()
            .help("Capture actions").accessibilityLabel("More actions for \(item.title)")
    }

    private var quickActions: some View {
        HStack(spacing: 0) {
            ToolIcon("eye", "Quick Look original (Space)", action: quickLook)
            ToolIcon("doc.on.doc", "Copy original") { actions.copy(item) }
            if !item.isVideo {
                ToolIcon("pin", "Pin original") { actions.pin(item) }
            }
            ToolIcon("square.and.arrow.down", "Save original as…") { actions.save(item) }
        }
    }
}
