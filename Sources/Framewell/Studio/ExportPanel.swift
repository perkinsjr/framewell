import SwiftUI

struct ExportPanel: View {
    static let size = CGSize(width: 480, height: 439)
    @ObservedObject var model: StudioModel
    @State private var preview: CGImage?
    @State private var failed = false
    private var video: Bool { model.exportOptions.format == .mp4 }
    private var hasAudio: Bool { model.audioCount > 0 || !model.project.sounds.isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(video ? "Export video" : "Export GIF")
                    .font(.indexHeading(29)).tracking(-0.95).accessibilityAddTraits(.isHeader)
                Spacer()
                IndexStrip(selection: $model.exportOptions.format, items: MovieFormat.allCases, height: 33, name: { $0.rawValue }) { format in
                    Text(format.rawValue).font(.system(size: 12, weight: .semibold)).frame(maxWidth: .infinity)
                }.frame(width: 141)
                    .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(Color.rule, lineWidth: 0.7))
                    .clipShape(RoundedRectangle(cornerRadius: 5)).disabled(model.isExporting)
            }.padding(.bottom, 15)
            Rule()
            HStack(spacing: 17) {
                ZStack {
                    Color.stage
                    if let image = preview ?? model.previewImage {
                        Image(decorative: image, scale: 1).resizable().interpolation(.high).scaledToFit()
                    } else if failed {
                        Image(systemName: "film").font(.title2).foregroundStyle(Color.quiet)
                    } else { ProgressView().controlSize(.small) }
                }.frame(width: 147, height: 98)
                    .clipShape(RoundedRectangle(cornerRadius: 5))
                    .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(Color.rule, lineWidth: 0.8))
                VStack(alignment: .leading, spacing: 8) {
                    Text(model.item.title).font(.system(size: 15, weight: .semibold))
                        .lineLimit(2).truncationMode(.middle)
                    IconGroupLabel(symbol: "aspectratio", title: model.outputSize.pixels + " px", size: 12)
                        .foregroundStyle(Color.quiet)
                    IconGroupLabel(symbol: "clock", title: model.duration.clock(fraction: true) + "  ·  \(model.exportOptions.rate) fps", size: 12)
                        .foregroundStyle(Color.quiet)
                }.font(.system(size: 12)).monospacedDigit()
                Spacer(minLength: 0)
            }.padding(.vertical, 16)
            Hairline()
            VStack(spacing: 7) {
                HStack {
                    Text("Maximum edge")
                    Spacer()
                    if video {
                        ChoiceMenu(title: "Maximum edge", choice: $model.exportOptions.maximum, options: [1280,1920,2560,3840,4096]) { "\($0) px" }
                    } else {
                        ChoiceMenu(title: "Maximum edge", choice: $model.exportOptions.gifSize, options: [480,640,800,960,1280]) { "\($0) px" }
                    }
                }
                HStack {
                    Text("Frame rate")
                    Spacer()
                    if video {
                        ChoiceMenu(title: "Frame rate", choice: $model.exportOptions.fps, options: [24,30,60]) { "\($0) fps" }
                    } else {
                        ChoiceMenu(title: "Frame rate", choice: $model.exportOptions.gifFPS, options: [8,10,12,15,20,24]) { "\($0) fps" }
                    }
                }
            }.padding(.vertical, 15).font(.system(size: 13, weight: .medium)).disabled(model.isExporting)
            if let progress = model.progress {
                ProgressView(value: progress).progressViewStyle(.linear).padding(.top, 10)
                Spacer(minLength: 8)
                HStack {
                    Text("Exporting \(Int(progress * 100))%").monospacedDigit()
                    Spacer()
                    Button("Cancel Export", action: model.cancelExport).buttonStyle(SoftButtonStyle())
                }
            } else {
                InlineTip(text: video
                          ? (hasAudio ? "The MP4 includes your audio mix. Save a project to keep the timeline editable." : "This timeline has no audio. The exported MP4 will be silent.")
                          : "GIFs loop without audio. A shorter clip or smaller frame keeps the file size down.",
                          icon: video && hasAudio ? "waveform" : "speaker.slash")
                    .padding(.top, 2)
                Spacer(minLength: 10)
                Rule()
                HStack {
                    Spacer()
                    Button("Cancel") { model.exportSheet = false }.buttonStyle(SoftButtonStyle()).keyboardShortcut(.cancelAction)
                    Button("Choose destination…", action: model.export).buttonStyle(PrimaryStyle()).keyboardShortcut(.defaultAction)
                }.padding(.top, 17)
            }
        }.padding(24).frame(width: Self.size.width, height: Self.size.height).foregroundStyle(Color.ink).background(Color.panel)
            .interactiveDismissDisabled(model.isExporting)
            .task {
                guard model.previewImage == nil else { return }
                do {
                    let recipe = try await MoviePipeline.make(source: model.source, project: model.project, pointer: model.pointer,
                                                              edge: 490, fps: 30, sound: false)
                    let still = try await recipe.still(at: model.position)
                    if !Task.isCancelled { preview = still }
                } catch { failed = true }
            }
    }
}
