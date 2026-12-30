import AppKit
import AVFoundation
import SwiftUI

struct StudioView: View {
    @ObservedObject var model: StudioModel
    var saveEditable: () -> Void = {}
    @State private var showInspector = true
    @Environment(\.accessibilityReduceMotion) private var reduce

    var body: some View {
        GeometryReader { proxy in
            let compact = proxy.size.width < 1130
            VStack(spacing: 0) {
                actions(compact: compact)
                Rule()
                HStack(spacing: 0) {
                    VStack(spacing: 0) {
                        MovieStage(model: model)
                        Hairline()
                        Transport(model: model)
                        Rule(weight: 1.1)
                        Filmstrip(model: model)
                    }
                    if showInspector {
                        Hairline(vertical: true)
                        StudioInspector(model: model).frame(width: compact ? 262 : 289)
                            .transition(.move(edge: .trailing).combined(with: .opacity))
                    }
                }.clipped()
            }
        }.background(Color.panel)
            .onChange(of: model.panel) { showInspector = true }
            .sheet(isPresented: $model.exportSheet) { ExportPanel(model: model) }
            .onAppear { model.start() }
    }

    private func actions(compact: Bool) -> some View {
        HStack(spacing: 4) {
            EditorHeading(name: "Video", compact: compact)
            ToolDivider()
            ToolIcon("arrow.uturn.backward", "Undo (⌘Z)", action: model.undo).disabled(!model.canUndo)
            ToolIcon("arrow.uturn.forward", "Redo (⇧⌘Z)", action: model.redo).disabled(!model.canRedo)
            ToolDivider()
            Menu {
                Button("Add Video…", systemImage: "film.stack", action: model.appendVideo)
                Button("Add Audio…", systemImage: "waveform.badge.plus", action: model.chooseAudio)
                Button("Add Image…", systemImage: "photo.badge.plus") { model.addOverlay(.image) }
            } label: {
                IconGroupLabel(symbol: "plus", title: "Media")
            }.menuStyle(.button).buttonStyle(SoftButtonStyle(height: 31))
                .menuIndicator(.hidden).fixedSize().disabled(model.importing).help("Add a video, audio file or image")
            Button(action: model.split) { IconGroupLabel(symbol: "scissors", title: "Split", size: 14) }
                .buttonStyle(SoftButtonStyle(height: 31, bordered: false))
                .help(model.panel == .audio && model.sound != nil ? "Split selected audio at playhead (⌘B)" : "Split video at playhead (⌘B)")
            Button(action: model.addZoom) { IconGroupLabel(symbol: "plus.magnifyingglass", title: "Zoom", size: 14) }
                .buttonStyle(SoftButtonStyle(height: 31, bordered: false)).help("Add a zoom at the playhead")
            LayerMenu(model: model)
            Spacer(minLength: 3)
            if model.busy || model.importing { ProgressView().controlSize(.small).padding(.horizontal, 4) }
            else if !compact { DocumentState(failed: model.saveFailure, redacted: model.project.overlays.contains { $0.kind == .mask }, compact: true).padding(.trailing, 8) }
            ToolIcon("camera", "Edit current frame as an image", action: model.exportStill)
            ToolDivider()
            if compact {
                ToolIcon("doc.badge.plus", "Save an editable project (⇧⌘S)", action: saveEditable)
                    .disabled(model.importing)
            } else {
                Button(action: saveEditable) { IconGroupLabel(symbol: "doc.badge.plus", title: "Save project…") }
                    .buttonStyle(SoftButtonStyle(height: 33, bordered: false))
                    .disabled(model.importing).help("Save an editable project outside history (⇧⌘S)")
            }
            Button { model.pause(); model.exportSheet = true } label: {
                IconGroupLabel(symbol: "square.and.arrow.up", title: "Export…")
            }.buttonStyle(PrimaryStyle()).padding(.leading, 3).disabled(model.importing)
            ToolIcon("sidebar.right", showInspector ? "Hide inspector" : "Show inspector", selected: showInspector) {
                withAnimation(reduce ? nil : .smooth(duration: 0.19)) { showInspector.toggle() }
            }.padding(.leading, 6)
        }.padding(.horizontal, 15).frame(height: 55)
    }
}

struct LayerMenu: View {
    @ObservedObject var model: StudioModel
    var prominent = false
    var body: some View {
        Menu {
            ForEach(OverlayType.allCases, id: \.self) { kind in
                Button { model.addOverlay(kind) } label: { Label(kind.rawValue, systemImage: kind.icon) }
            }
        } label: {
            HStack(spacing: 6) {
                IconGroupLabel(symbol: prominent ? "plus" : "square.3.layers.3d", title: prominent ? "Add layer" : "Layer", size: 14)
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold)).foregroundStyle(Color.quiet)
            }
        }.menuStyle(.button).buttonStyle(SoftButtonStyle(height: prominent ? 27 : 31, bordered: prominent))
            .menuIndicator(.hidden).fixedSize().help("Add a layer at the playhead")
    }
}
private final class PlayerSurface: NSView {
    let playerLayer: AVPlayerLayer
    init(_ player: AVPlayer) {
        playerLayer = AVPlayerLayer(player: player)
        super.init(frame: .zero)
        wantsLayer = true
        playerLayer.videoGravity = .resizeAspect
        layer = playerLayer
    }
    required init?(coder: NSCoder) { nil }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

private struct MoviePlayerView: NSViewRepresentable {
    let player: AVPlayer
    func makeNSView(context: Context) -> PlayerSurface { PlayerSurface(player) }
    func updateNSView(_ nsView: PlayerSurface, context: Context) {}
}

struct MovieStage: View {
    @ObservedObject var model: StudioModel

    var body: some View {
        GeometryReader { geometry in
            let area = geometry.size.rect.inset(geometry.size.height < 380 ? 16 : 24).fitted(model.previewSize)
            let layout = model.project.frame.layout(model.project.sourceSize(model.source.size))
            let k = area.width / layout.canvas.width
            let content = layout.content.scaled(k).offsetBy(dx: area.minX, dy: area.minY)
            ZStack {
                WorkspaceBackdrop()
                Group {
                    if let image = model.previewImage {
                        Image(decorative: image, scale: 1).resizable().scaledToFit()
                    } else {
                        MoviePlayerView(player: model.player)
                    }
                }.frame(width: max(1, area.width), height: max(1, area.height))
                    .background(Color.black)
                    .shadow(color: .black.opacity(0.2), radius: 11, y: 4).position(area.center)
                if let error = model.error {
                    InlineTip(text: error, icon: "exclamationmark.triangle.fill", warning: true)
                        .padding(15).frame(maxWidth: 390).background(Color.panel, in: RoundedRectangle(cornerRadius: 12))
                } else if !model.previewReady {
                    ProgressView("Preparing preview").padding(18).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
                } else if (model.panel == .zoom && model.zoom != nil) || (model.panel == .overlay && model.overlay != nil) {
                    EffectPlacement(model: model, size: content.size)
                        .frame(width: max(1, content.width), height: max(1, content.height))
                        .position(content.center)
                } else {
                    Color.clear.contentShape(Rectangle()).onTapGesture { model.play() }
                }
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity).clipped().allowsWindowActivationEvents()
    }
}

private struct Transport: View {
    @ObservedObject var model: StudioModel
    var body: some View {
        HStack(spacing: 2) {
            HStack(spacing: 6) {
                TimeField(label: "Playhead", time: Binding(get: { model.position }, set: model.seek),
                          inline: true, begin: model.pause).foregroundStyle(Color.ink)
                Text("/").foregroundStyle(Color.quiet.opacity(0.7)).accessibilityHidden(true)
                Text(model.duration.clock(fraction: true)).foregroundStyle(Color.quiet)
                    .accessibilityLabel("Total duration \(model.duration.clock(fraction: true))")
            }.font(.system(size: 13, weight: .semibold, design: .monospaced))
                .lineLimit(1).minimumScaleFactor(0.78)
                .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 7) {
                ToolIcon("backward.end.fill", "Start") { model.seek(0) }
                ToolIcon("backward.frame.fill", "Previous frame (←)") { model.seek(model.position - 1 / max(1, Double(model.source.fps))) }
                Button(action: model.play) {
                    Image(systemName: model.playing ? "pause.fill" : "play.fill")
                        .font(.system(size: 15, weight: .semibold))
                        .offset(x: model.playing ? 0 : 1)
                        .frame(width: 35, height: 35).foregroundStyle(.white)
                        .background(Color.cobalt, in: Circle())
                        .shadow(color: Color.cobalt.opacity(0.17), radius: 3, y: 2)
                }.buttonStyle(.plain).disabled(model.busy || !model.previewReady)
                    .help("Play or pause (Space)").accessibilityLabel(model.playing ? "Pause" : "Play")
                ToolIcon("forward.frame.fill", "Next frame (→)") { model.seek(model.position + 1 / max(1, Double(model.source.fps))) }
                ToolIcon("forward.end.fill", "End") { model.seek(model.duration) }
            }
            HStack(spacing: 1) {
                ToolIcon("minus.magnifyingglass", "Zoom out timeline") { model.timelineZoom = max(1, model.timelineZoom / 1.5) }
                    .disabled(model.timelineZoom == 1)
                Button { model.timelineZoom = 1 } label: {
                    Text(Double(model.timelineZoom).formatted(.number.precision(.fractionLength(0...2))) + "×")
                        .font(.system(size: 12, weight: .medium)).monospacedDigit()
                        .foregroundStyle(Color.quiet).frame(minWidth: 39, minHeight: 26)
                }.buttonStyle(RowStyle(radius: 6)).help("Fit the whole timeline").accessibilityLabel("Fit the whole timeline")
                ToolIcon("plus.magnifyingglass", "Zoom in timeline") { model.timelineZoom = min(12, model.timelineZoom * 1.5) }
                    .disabled(model.timelineZoom == 12)
            }.frame(maxWidth: .infinity, alignment: .trailing)
        }.padding(.horizontal, 19).frame(height: 50)
    }
}
