import SwiftUI

struct StudioInspector: View {
    @ObservedObject var model: StudioModel
    var body: some View {
        VStack(spacing: 0) {
            IndexStrip(selection: $model.panel, items: StudioPanel.allCases, height: 52, name: { $0.rawValue }) { panel in
                VStack(spacing: 4) {
                    Image(systemName: panel.icon).font(.system(size: 15, weight: .medium)).frame(height: 17)
                    Text(panel.rawValue).font(.system(size: 10.5, weight: .medium)).lineLimit(1).minimumScaleFactor(0.9)
                }
            }.padding(.horizontal, 9).padding(.top, 10)
            GeometryReader { geometry in
                let compact = geometry.size.height < 555
                ScrollView {
                    VStack(alignment: .leading, spacing: compact ? 10 : 15) {
                        switch model.panel {
                        case .clip: ClipInspector(model: model)
                        case .zoom: ZoomInspector(model: model)
                        case .cursor: CursorInspector(model: model)
                        case .overlay: LayerInspector(model: model)
                        case .canvas: CanvasInspector(model: model)
                        case .audio: AudioInspector(model: model)
                        }
                    }.font(.system(size: 12)).padding(.horizontal, 17).padding(.vertical, compact ? 13 : 17).frame(maxWidth: .infinity, alignment: .leading)
                }.id(model.panel)
            }
        }.background(Color.panel)
    }
}

struct InspectorTitle: View {
    var name: String
    init(_ name: String) { self.name = name }
    var body: some View { Text(name).font(.indexHeading(22)).tracking(-0.63).accessibilityAddTraits(.isHeader) }
}

private struct ClipInspector: View {
    @ObservedObject var model: StudioModel
    var body: some View {
        let clip = model.clip
        let i = model.clipIndex
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 3) {
                InspectorTitle("Clip \(i + 1)")
                Spacer()
                ToolIcon("chevron.left", "Previous clip") { model.selectClip(i - 1) }.disabled(i == 0)
                ToolIcon("chevron.right", "Next clip") { model.selectClip(i + 1) }.disabled(i == model.project.clips.count - 1)
            }
            Text(model.clipName).font(.system(size: 13, weight: .medium)).lineLimit(1).truncationMode(.middle)
            Text("\(model.clipAsset.size.pixels)  ·  \(Int(model.clipAsset.fps.rounded())) fps")
                .foregroundStyle(Color.quiet).monospacedDigit()
        }
        Hairline()
        let limits = model.clipBounds
        HStack {
            SectionHeading("Source range")
            Text(clip.duration.clock(fraction: true)).monospacedDigit().foregroundStyle(Color.quiet).help("Playback duration")
        }
        RangeSliders(start: Binding(get: { clip.start - limits.lowerBound }, set: { model.trim(i, start: $0 + limits.lowerBound) }),
                     end: Binding(get: { clip.end - limits.lowerBound }, set: { model.trim(i, end: $0 + limits.lowerBound) }),
                     duration: limits.upperBound - limits.lowerBound)
        HStack(spacing: 9) {
            Button("Set In") { model.trimToPlayhead(start: true) }.help("Trim at the playhead (I)")
            Button("Set Out") { model.trimToPlayhead(start: false) }.help("Trim the end at the playhead (O)")
        }.buttonStyle(SoftButtonStyle(height: 28, wide: true))
        Hairline()
        HStack {
            SectionHeading("Speed")
            ChoiceMenu(title: "Clip speed", choice: model.clipBinding(\.rate), options: [0.25,0.5,0.75,1.0,1.25,1.5,2.0,3.0,4.0], compact: true) { "\($0.formatted())×" }
        }
        if model.audioCount > 0 {
            Scrubber(name: "Clip volume", value: model.clipBinding(\.volume), range: 0...2, step: 0.05, suffix: "×")
        }
        FadeControls(start: model.fadeBinding(\.fadeIn), end: model.fadeBinding(\.fadeOut))
        HStack(spacing: 8) {
            ToolIcon("arrow.left", "Move earlier") { model.move(-1) }.disabled(i == 0)
            ToolIcon("arrow.right", "Move later") { model.move(1) }.disabled(i + 1 >= model.project.clips.count)
            ToolDivider()
            ToolIcon("plus.square.on.square", "Duplicate clip", action: model.duplicate)
            Spacer()
            ToolIcon("trash", "Delete clip", action: model.remove).disabled(model.project.clips.count < 2)
        }
        Hairline()
        Button(action: model.appendVideo) { IconGroupLabel(symbol: "film.stack", title: "Add video…") }
            .buttonStyle(SoftButtonStyle(height: 31, wide: true)).disabled(model.importing)
        Button("Reset cuts and speed") {
            model.update { $0.resetClips() }
            model.selectClip(0)
        }.buttonStyle(SoftButtonStyle(height: 29, wide: true, bordered: false))
            .disabled(model.project.clips.count == 1 && clip.start == 0 && clip.end == model.project.sourceDuration && clip.rate == 1 && clip.volume == 1)
    }
}

private struct FadeControls: View {
    @Binding var start: Double
    @Binding var end: Double
    var body: some View {
        HStack(spacing: 14) {
            Scrubber(name: "Fade in", value: $start, range: 0...5, step: 0.1, suffix: " s")
            Scrubber(name: "Fade out", value: $end, range: 0...5, step: 0.1, suffix: " s")
        }
    }
}

private struct ZoomInspector: View {
    @ObservedObject var model: StudioModel
    var body: some View {
        HStack(spacing: 5) {
            InspectorTitle("Zoom")
            Spacer()
            Button(action: model.addZoom) { IconGroupLabel(symbol: "plus", title: "Add", size: 11) }
                .buttonStyle(SoftButtonStyle(height: 27))
            Menu {
                if !model.pointer.samples.isEmpty {
                    Button("Generate Smart Zooms", systemImage: "sparkles", action: model.autoZoom)
                }
                if model.project.zooms.contains(where: \.automatic) {
                    Button("Remove Automatic Zooms") { model.update { $0.zooms.removeAll(where: \.automatic) } }
                }
                if model.zoom != nil {
                    Button("Remove Selected Zoom", systemImage: "trash", role: .destructive, action: model.remove)
                }
            } label: {
                Image(systemName: "ellipsis").font(.system(size: 14, weight: .bold)).frame(width: 25, height: 26)
            }.menuStyle(.button).buttonStyle(RowStyle()).menuIndicator(.hidden)
                .fixedSize().help("Zoom actions").accessibilityLabel("Zoom actions")
                .disabled(model.pointer.samples.isEmpty && model.project.zooms.isEmpty)
        }
        if let cue = model.zoom {
            let all = model.project.zooms.sorted { $0.start < $1.start }
            let selected = all.firstIndex { $0.id == cue.id } ?? 0
            HStack(spacing: 3) {
                ChoiceMenu(title: "Selected zoom", choice: Binding(get: { cue.id }, set: { id in
                    if let zoom = all.first(where: { $0.id == id }) { model.selectZoom(zoom) }
                }), options: all.map(\.id), icon: cue.automatic ? "sparkles" : "scope", compact: true) { id in
                    let item = all.first(where: { $0.id == id }) ?? cue
                    return "\(item.automatic ? "Auto" : "Manual") · \(item.start.clock(fraction: true))"
                }
                Spacer(minLength: 0)
                ToolIcon("chevron.left", "Previous zoom") { if selected > 0 { model.selectZoom(all[selected - 1]) } }.disabled(selected == 0)
                ToolIcon("chevron.right", "Next zoom") { if selected + 1 < all.count { model.selectZoom(all[selected + 1]) } }.disabled(selected + 1 >= all.count)
            }
            ZoomOverview(model: model, cue: cue)
            if !model.pointer.samples.isEmpty {
                SwitchLine(title: "Follow cursor", icon: "cursorarrow.motionlines", on: model.zoomBinding(\.followsPointer, false))
            }
            Scrubber(name: "Magnification", value: model.zoomBinding(\.factor, 1.75), range: 1.1...5, step: 0.05, suffix: "×")
            Scrubber(name: "Ease in and out", value: model.zoomBinding(\.ease, 0.4), range: 0...1.5, step: 0.01, suffix: " s")
            Hairline()
            HStack {
                SectionHeading("Source range")
                Text((cue.end - cue.start).clock(fraction: true)).foregroundStyle(Color.quiet).monospacedDigit()
            }
            RangeSliders(start: model.zoomBinding(\.start, 0), end: model.zoomBinding(\.end, 1), duration: model.project.sourceDuration)
            Hairline()
        } else {
            InlineTip(text: "Move the playhead to a detail you want to show, then add a zoom.")
        }
        Scrubber(name: "Motion blur", value: model.binding(\.motionBlur), range: 0...1, step: 0.02)
        HStack {
            if !model.pointer.samples.isEmpty {
                Button(action: model.autoZoom) { IconGroupLabel(symbol: "sparkles", title: "Smart zooms") }
                    .buttonStyle(SoftButtonStyle(height: 29)).help("Regenerate automatic zooms from clicks")
            }
            Spacer()
            if model.zoom != nil { ToolIcon("trash", "Remove zoom", action: model.remove) }
        }
    }
}

private struct CursorInspector: View {
    @ObservedObject var model: StudioModel
    var body: some View {
        HStack {
            InspectorTitle("Cursor")
            Spacer()
            if !model.pointer.samples.isEmpty {
                SwitchLine(title: "Show", on: model.binding(\.cursor.show)).fixedSize()
                    .accessibilityLabel("Show cursor")
            }
        }
        if model.pointer.samples.isEmpty {
            InlineTip(text: "This video has no cursor track. Enable editable cursor tracking in Recording Settings for new recordings.")
        } else {
            if model.project.cursor.show {
                CursorChoices(style: model.binding(\.cursor))
                Scrubber(name: "Size", value: model.binding(\.cursor.scale), range: 0.5...4, step: 0.05, suffix: "×")
                Scrubber(name: "Smoothing", value: model.binding(\.cursor.smoothing), range: 0...1, step: 0.05)
                SwitchLine(title: "Highlight cursor", on: model.binding(\.cursor.halo))
            }
            Hairline()
            SwitchLine(title: "Animate clicks", on: model.binding(\.cursor.clicks))
            if model.project.cursor.clicks {
                Scrubber(name: "Click radius", value: model.binding(\.cursor.clickSize), range: 0.4...3, step: 0.1, suffix: "×")
            }
            Hairline()
            SectionHeading("Accent color")
            Swatches(color: model.binding(\.cursor.tint))
        }
    }
}

private struct LayerInspector: View {
    @ObservedObject var model: StudioModel
    var body: some View {
        HStack {
            InspectorTitle("Layers")
            Spacer()
            LayerMenu(model: model, prominent: true)
        }
        if let layer = model.overlay {
            InspectorMenu(title: "Layer", symbol: layer.kind.icon, value: "\(layer.kind.rawValue) · \(layer.start.clock(fraction: true))") {
                ForEach(model.project.overlays) { item in
                    Button {
                        model.selectLayer(item)
                    } label: {
                        Label("\(item.kind.rawValue) · \(item.start.clock(fraction: true))", systemImage: item.id == layer.id ? "checkmark" : item.kind.icon)
                    }
                }
            }
            InlineTip(text: "Click or drag in the preview to position this layer.", icon: "cursorarrow")
            if layer.kind == .title {
                TextField("Title", text: model.layerBinding(\.text, ""), axis: .vertical)
                    .lineLimit(1...4).font(.system(size: 14, weight: .medium)).textFieldStyle(.plain).padding(10)
                    .background(Color.field, in: RoundedRectangle(cornerRadius: 8)).overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.rule))
                SwitchLine(title: "Dark background", on: model.layerBinding(\.caption, true))
                Scrubber(name: "Type size", value: model.layerBinding(\.font, 4), range: 1...12, step: 0.1, suffix: "%")
            } else if layer.kind == .image {
                Text(layer.text).lineLimit(1).truncationMode(.middle).foregroundStyle(.secondary)
                Scrubber(name: "Width", value: Binding(get: { layer.width * 100 }, set: { width in
                    model.resizeOverlay(CGSize(width: width / 100, height: layer.height))
                }), range: 0.1...100, step: 0.5, suffix: "%")
                Scrubber(name: "Opacity", value: Binding(get: { (layer.opacity ?? 1) * 100 }, set: { percent in
                    model.layerBinding(\.opacity, 1).wrappedValue = percent / 100
                }), range: 0...100, suffix: "%")
            } else {
                Scrubber(name: "Width", value: model.layerBinding(\.width, 0.3), range: 0.01...1, step: 0.01)
                Scrubber(name: "Height", value: model.layerBinding(\.height, 0.2), range: 0.01...1, step: 0.01)
            }
            if layer.kind == .outline || layer.kind == .title {
                HStack {
                    SectionHeading("Color")
                    Text(layer.color.hex).font(.system(size: 11, weight: .medium, design: .monospaced)).foregroundStyle(Color.quiet)
                    ColorPicker("Layer color", selection: Binding(get: { layer.color.color }, set: { model.layerBinding(\.color, .white).wrappedValue = Ink($0) }), supportsOpacity: false)
                        .labelsHidden().frame(width: 25, height: 25).clipShape(Circle())
                        .overlay(Circle().fill(layer.color.color).strokeBorder(Color.rule).allowsHitTesting(false))
                }
            }
            if layer.kind == .mask || layer.kind == .blur {
                Text(layer.kind == .mask ? "Check the covered area throughout the export. History retains the unredacted original." : "Blur can leave details visible. For sensitive information, use a solid redaction.")
                    .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            SectionHeading("Source range")
            RangeSliders(start: model.layerBinding(\.start, 0), end: model.layerBinding(\.end, 1), duration: model.project.sourceDuration)
            HStack {
                Button("Match clip", action: model.spanClip).buttonStyle(SoftButtonStyle(height: 28)).help("Show this layer for the whole clip at the playhead")
                Spacer()
                ToolIcon("plus.square.on.square", "Duplicate layer", action: model.duplicate)
                ToolIcon("trash", "Remove layer", action: model.remove)
            }
        } else {
            Text("Add text, cover a detail or draw attention to part of the video.").foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct CanvasInspector: View {
    @ObservedObject var model: StudioModel
    var body: some View {
        BackgroundControls(style: model.binding(\.frame))
        Hairline()
        SectionHeading("Crop source")
        ForEach(["Left", "Right", "Top", "Bottom"], id: \.self) { side in
            Scrubber(name: side, value: crop(side), range: 0...45, step: 0.5, suffix: "%")
        }
        Button("Reset canvas and crop") { model.update { $0.frame = FrameStyle(); $0.crop = CGRect(x: 0, y: 0, width: 1, height: 1) } }
            .buttonStyle(SoftButtonStyle(height: 30, wide: true))
    }
    private func crop(_ side: String) -> Binding<Double> {
        Binding(get: {
            let r = model.project.crop
            switch side {
            case "Left": return r.minX * 100
            case "Top": return r.minY * 100
            case "Right": return (1 - r.maxX) * 100
            default: return (1 - r.maxY) * 100
            }
        }, set: { value in
            model.update("crop\(side)") { p in
                let v = value / 100
                switch side {
                case "Left": p.crop.size.width = p.crop.maxX - v; p.crop.origin.x = v
                case "Top": p.crop.size.height = p.crop.maxY - v; p.crop.origin.y = v
                case "Right": p.crop.size.width = 1 - p.crop.minX - v
                default: p.crop.size.height = 1 - p.crop.minY - v
                }
            }
        })
    }
}

private struct AudioInspector: View {
    @ObservedObject var model: StudioModel
    var body: some View {
        HStack {
            InspectorTitle("Audio")
            Spacer()
            Button(action: model.chooseAudio) { IconGroupLabel(symbol: "plus", title: "Add audio…", size: 11) }
                .buttonStyle(SoftButtonStyle(height: 27)).disabled(model.importing)
        }
        if let sound = model.sound {
            InspectorMenu(title: "Audio clip", symbol: "waveform", value: sound.file.name) {
                ForEach(model.project.sounds) { audio in
                    Button {
                        model.soundID = audio.id
                        model.seek(audio.offset)
                    } label: {
                        Label("\(audio.file.name) · \(audio.offset.clock(fraction: true))", systemImage: audio.id == sound.id ? "checkmark" : "waveform")
                    }
                }
            }
            let offset = Binding<Double>(get: { min(sound.offset, model.duration) }, set: {
                model.soundBinding(\.offset).wrappedValue = $0.clamped(0, max(0, model.duration - 0.04))
            })
            VStack(spacing: 7) {
                HStack(spacing: 7) {
                    Text("Start").fontWeight(.medium)
                    TimeField(label: "Audio start", time: offset)
                    Button("At playhead") { offset.wrappedValue = model.position }.buttonStyle(SoftButtonStyle(height: 26))
                }
                ValueRail(name: "Start on timeline", value: offset, range: 0...model.duration, step: 0.01)
            }
            if sound.offset >= model.duration {
                Text("This clip starts after the video ends. Move it earlier to hear it.").foregroundStyle(.orange)
            }
            Scrubber(name: "Volume", value: model.soundBinding(\.volume), range: 0...2, step: 0.05, suffix: "×")
            FadeControls(start: model.soundBinding(\.fades.fadeIn), end: model.soundBinding(\.fades.fadeOut))
            SectionHeading("Audio source range")
            RangeSliders(start: model.soundBinding(\.start), end: model.soundBinding(\.end), duration: sound.file.duration)
            HStack {
                Button("Split", action: model.split).buttonStyle(SoftButtonStyle(height: 28))
                Button("Duplicate", action: model.duplicate).buttonStyle(SoftButtonStyle(height: 28))
                Spacer()
                ToolIcon("trash", "Remove audio clip", action: model.remove)
            }
            InlineTip(text: "Drag the waveform to move it. Audio beyond the end of the video is trimmed on export.")
        } else {
            Text("Add a local audio file at the playhead, then drag its waveform to adjust the timing.").foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        if model.audioCount > 0 {
            Hairline()
            SectionHeading("Video audio")
            ForEach(0..<model.audioCount, id: \.self) { i in
                let level = Binding<Double>(get: {
                    model.project.audioLevels.indices.contains(i) ? model.project.audioLevels[i] : 1
                }, set: { value in
                    model.update("volume-\(i)") {
                        while $0.audioLevels.count <= i { $0.audioLevels.append(1) }
                        $0.audioLevels[i] = value
                    }
                })
                Scrubber(name: model.audioCount == 1 ? "Source volume" : "Track \(i + 1)", value: level, range: 0...2, step: 0.05, suffix: "×")
                Button(level.wrappedValue > 0 ? "Mute" : "Unmute") { level.wrappedValue = level.wrappedValue > 0 ? 0 : 1 }.buttonStyle(SoftButtonStyle(height: 27))
            }
            Hairline()
            Scrubber(name: "Clip \(model.clipIndex + 1) volume", value: model.clipBinding(\.volume), range: 0...2, step: 0.05, suffix: "×")
        } else if model.sound == nil {
            Text("The video has no embedded audio. For new recordings, turn on Microphone or Mac Audio in recording setup.")
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        Text("GIF exports are silent.").foregroundStyle(Color.quiet)
    }
}
