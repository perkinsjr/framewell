import SwiftUI

/// Use stable time divisions across window sizes, from fractions of a second
/// to hours. A change in zoom shouldn't land ruler labels on arbitrary frames.
struct TimelineRuler {
    let duration: Double
    let width: CGFloat
    var interval: Double {
        let minimum = duration * (duration >= 3600 ? 88 : 68) / max(width, 1)
        let steps: [Double] = [0.01, 0.02, 0.05, 0.1, 0.2, 0.25, 0.5, 1, 2, 5, 10, 15, 20, 30, 60, 120, 300, 600, 900, 1800, 3600]
        return steps.first { $0 >= minimum } ?? ceil(minimum / 3600) * 3600
    }
    var minorCount: Int { min(20_000, max(1, Int((duration / interval * 5).rounded(.down)))) }
    func offset(time: Double, viewport: CGFloat, margin: CGFloat = 14) -> CGFloat {
        let x = (time / max(0.000001, duration)).clamped(0, 1) * width + margin
        return (x - viewport / 2).clamped(0, max(0, width + 2 * margin - viewport))
    }
}

private struct PlayheadCap: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: 0, y: 2.5))
        path.addQuadCurve(to: CGPoint(x: 2.5, y: 0), control: .zero)
        path.addLine(to: CGPoint(x: rect.width - 2.5, y: 0))
        path.addQuadCurve(to: CGPoint(x: rect.width, y: 2.5), control: CGPoint(x: rect.width, y: 0))
        path.addLine(to: CGPoint(x: rect.width, y: rect.height * 0.6))
        path.addLine(to: CGPoint(x: rect.midX, y: rect.height))
        path.addLine(to: CGPoint(x: 0, y: rect.height * 0.6))
        path.closeSubpath()
        return path
    }
}

struct Filmstrip: View {
    @ObservedObject var model: StudioModel
    private let filmHeight: CGFloat = 57
    private let laneHeight: CGFloat = 28
    private let ruleHeight: CGFloat = 31
    private let rowGap: CGFloat = 6
    private let margin: CGFloat = 14
    @State private var scroll = ScrollPosition(edge: .leading)
    @State private var viewport = CGRect.zero
    @State private var hoverX: CGFloat?
    private var hasAudio: Bool { model.panel == .audio || !model.project.sounds.isEmpty }
    private var totalHeight: CGFloat { ruleHeight + filmHeight + 2 * laneHeight + 3 * rowGap + (hasAudio ? 32 + rowGap : 0) }

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            VStack(alignment: .leading, spacing: rowGap) {
                Text("Timeline").font(.indexHeading(14)).tracking(-0.38).foregroundStyle(Color.ink)
                    .frame(height: ruleHeight).padding(.leading, 9)
                lane("Video", icon: "film", panel: .clip, h: filmHeight, color: .brand)
                lane("Zoom", icon: "plus.magnifyingglass", panel: .zoom, h: laneHeight, color: .brand)
                lane("Layers", icon: "square.3.layers.3d", panel: .overlay, h: laneHeight, color: .ember)
                if hasAudio { lane("Audio", icon: "waveform", panel: .audio, h: 32, color: .iris) }
            }.frame(width: 82).padding(.horizontal, 8)
            Hairline(vertical: true)
            GeometryReader { geometry in
                let width = max(1, (geometry.size.width - 2 * margin) * model.timelineZoom)
                let ruler = TimelineRuler(duration: model.duration, width: width)
                ScrollView(.horizontal, showsIndicators: true) {
                    ZStack(alignment: .topLeading) {
                        VStack(spacing: rowGap) {
                            ticks(ruler)
                            clips(width)
                            zooms(width)
                            layers(width)
                            if hasAudio { SoundLane(model: model, width: width) }
                        }
                        playhead(width)
                        if let hoverX, !model.playing {
                            guide(at: hoverX, width: width, viewportWidth: geometry.size.width)
                        }
                    }.frame(width: width, height: totalHeight, alignment: .topLeading)
                        .onContinuousHover { phase in
                            switch phase {
                            case .active(let point): hoverX = point.x.clamped(0, width)
                            case .ended: hoverX = nil
                            }
                        }
                        .padding(.horizontal, margin)
                }.scrollPosition($scroll)
                    .onScrollGeometryChange(for: CGRect.self) { $0.visibleRect } action: { _, rect in
                        if viewport.minX != rect.minX { hoverX = nil }
                        viewport = rect
                    }
                    .onChange(of: width, initial: true) {
                        scroll.scrollTo(x: ruler.offset(time: model.position, viewport: geometry.size.width, margin: margin))
                    }
                    .onChange(of: model.position) {
                        guard model.timelineZoom > 1, viewport.width > 1 else { return }
                        let x = model.position / max(model.duration, 0.00001) * width + margin
                        if x > viewport.maxX - 6 || x < viewport.minX + 6 {
                            scroll.scrollTo(x: ruler.offset(time: model.position, viewport: geometry.size.width, margin: margin))
                        }
                    }
            }
        }.allowsWindowActivationEvents().frame(height: totalHeight + 15).background(Color.panel)
    }

    private func lane(_ title: String, icon: String, panel: StudioPanel, h: CGFloat, color: Color) -> some View {
        let chosen = model.panel == panel
        return Button { model.panel = panel } label: {
            HStack(spacing: 6) {
                Image(systemName: icon).font(.system(size: 12, weight: .semibold)).frame(width: 15).foregroundStyle(color)
                Text(title).lineLimit(1)
            }.font(.system(size: 12, weight: chosen ? .semibold : .medium))
                .foregroundStyle(chosen ? color : Color.quiet)
                .padding(.leading, 7).frame(maxWidth: .infinity, alignment: .leading).frame(height: 27)
                .background(chosen ? color.opacity(0.145) : Color.clear, in: RoundedRectangle(cornerRadius: 4))
        }.buttonStyle(RowStyle(radius: 7)).frame(height: h)
            .accessibilityAddTraits(chosen ? .isSelected : [])
    }

    /// Read a time under the pointer without moving the playhead or seeking.
    /// Keep the label inside the visible part of a magnified timeline.
    private func guide(at x: CGFloat, width: CGFloat, viewportWidth: CGFloat) -> some View {
        let time = x / width * model.duration
        let labelWidth: CGFloat = time >= 3600 ? 86 : 66
        let left = max(0, viewport.minX - margin)
        let right = min(width, viewport.minX + viewportWidth - margin)
        let origin = (x - labelWidth / 2).clamped(left + 2, max(left + 2, right - labelWidth - 2))
        return ZStack(alignment: .topLeading) {
            Rectangle().fill(Color.brand.opacity(0.84))
                .frame(width: 1, height: totalHeight - 21).offset(x: x, y: 21)
            Text(time.clock(fraction: true))
                .font(.system(size: 11, weight: .semibold, design: .monospaced)).lineLimit(1)
                .foregroundStyle(.white).frame(width: labelWidth, height: 21)
                .background(Color.cobalt, in: RoundedRectangle(cornerRadius: 6))
                .shadow(color: .black.opacity(0.12), radius: 2, y: 1)
                .offset(x: origin, y: 1)
        }.allowsHitTesting(false).accessibilityHidden(true)
    }

    private func playhead(_ width: CGFloat) -> some View {
        let x = model.position / max(0.00001, model.duration) * width
        return VStack(spacing: -1) {
            PlayheadCap().frame(width: 13, height: 15)
            Rectangle().frame(width: 2)
        }.frame(width: 15, height: totalHeight - 13)
            .foregroundStyle(Color.adaptive(0xEB3A20, 0xFF725B))
            .shadow(color: .black.opacity(0.16), radius: 1.4, y: 0.5)
            .allowsHitTesting(false).offset(x: x - 7.5, y: 18)
    }

    private func scrub(_ w: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0).onChanged { value in
            model.seek(value.location.x / w * model.duration)
        }
    }

    private func ticks(_ ruler: TimelineRuler) -> some View {
        let step = ruler.interval
        let left = max(0, viewport.minX - margin)
        let right = viewport.width > 0 ? min(viewport.maxX - margin, ruler.width) : ruler.width
        return Canvas { context, _ in
            for i in 0...ruler.minorCount {
                let value = Double(i) * step / 5
                let x = value / max(ruler.duration, 0.000001) * ruler.width
                guard x <= ruler.width else { break }
                var line = Path()
                line.move(to: .init(x: x, y: ruleHeight - (i % 5 == 0 ? 8 : 4)))
                line.addLine(to: .init(x: x, y: ruleHeight))
                context.stroke(line, with: .color(Color.quiet.opacity(i % 5 == 0 ? 0.68 : 0.34)), lineWidth: 0.85)
                if i % 5 == 0, x >= left {
                    let time = value.clock(fraction: step < 1)
                    let label = context.resolve(Text(time).font(.system(size: 10.5, weight: .medium, design: .monospaced)).foregroundColor(Color.quiet))
                    if x + 1 + label.measure(in: CGSize(width: 150, height: ruleHeight)).width < right {
                        context.draw(label, at: CGPoint(x: x + 1, y: 5), anchor: .topLeading)
                    }
                }
            }
        }.frame(width: ruler.width, height: ruleHeight).contentShape(Rectangle()).gesture(scrub(ruler.width))
            .accessibilityRepresentation {
                Slider(value: Binding(get: { model.position }, set: model.seek), in: 0...model.duration) { Text("Playhead") }
                    .accessibilityValue(model.position.clock(fraction: true))
            }
    }

    private func clips(_ width: CGFloat) -> some View {
        ZStack(alignment: .leading) {
            ForEach(Array(model.project.clips.enumerated()), id: \.element.id) { i, clip in
                let w = max(1, clip.duration / model.duration * width)
                let x = model.project.offset(of: i) / model.duration * width
                ClipStrip(model: model, index: i, clip: clip, width: w, timelineWidth: width)
                    .frame(width: w, height: filmHeight).offset(x: x)
            }
        }.frame(width: width, height: filmHeight, alignment: .leading)
    }

    private func zooms(_ w: CGFloat) -> some View {
        ZStack(alignment: .leading) {
            RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.055)).gesture(scrub(w))
            if model.project.zooms.isEmpty {
                Button(action: model.addZoom) { IconGroupLabel(symbol: "plus", title: "Add zoom", size: 10) }.buttonStyle(.plain).font(.system(size: 11, weight: .medium)).foregroundStyle(Color.brand).padding(.leading, 10)
            }
            ForEach(model.project.zooms) { cue in
                let ranges = model.project.timelineRanges(start: cue.start, end: cue.end)
                ForEach(Array(ranges.enumerated()), id: \.offset) { _, range in
                    EffectStrip(model: model, panel: .zoom, id: cue.id, start: cue.start, end: cue.end, range: range,
                                timelineWidth: w, text: "\(cue.factor.formatted(.number.precision(.fractionLength(1...2))))×",
                                icon: cue.automatic ? "sparkles" : "plus.magnifyingglass", tint: .brand)
                }
            }
        }.frame(width: w, height: laneHeight)
    }

    private func layers(_ w: CGFloat) -> some View {
        ZStack(alignment: .leading) {
            RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.055)).gesture(scrub(w))
            if model.project.overlays.isEmpty {
                Button { model.panel = .overlay } label: { IconGroupLabel(symbol: "plus", title: "Add layer", size: 10) }.buttonStyle(.plain).font(.system(size: 11, weight: .medium)).foregroundStyle(Color.ember).padding(.leading, 10)
            }
            ForEach(model.project.overlays) { cue in
                let ranges = model.project.timelineRanges(start: cue.start, end: cue.end)
                ForEach(Array(ranges.enumerated()), id: \.offset) { _, range in
                    EffectStrip(model: model, panel: .overlay, id: cue.id, start: cue.start, end: cue.end, range: range,
                                timelineWidth: w, text: cue.kind == .title || cue.kind == .image ? cue.text : cue.kind.rawValue,
                                icon: cue.kind.icon, tint: .ember)
                }
            }
        }.frame(width: w, height: laneHeight)
    }


}

private struct ClipStrip: View {
    @ObservedObject var model: StudioModel
    let index: Int
    let clip: Clip
    let width: CGFloat
    let timelineWidth: CGFloat
    @State private var dragStart: Clip?
    @State private var initialDuration = 0.0
    private var selected: Bool { model.clipID == clip.id }
    private var selectionColor: Color { Color.adaptive(0x173FEA, 0x537BFF) }
    var body: some View {
        let count = min(140, max(1, Int(ceil(width / 94))))
        let images = model.filmstrip(for: clip)
        let range = model.project.bounds(at: clip.start)
        ZStack(alignment: .bottomLeading) {
            Color.primary.opacity(0.07)
            if !images.isEmpty {
                HStack(spacing: 0) {
                    ForEach(0..<count, id: \.self) { i in
                        let time = clip.start + (clip.end - clip.start) * (Double(i) + 0.5) / Double(count)
                        let n = Int((time - range.lowerBound) / (range.upperBound - range.lowerBound) * Double(images.count))
                        Image(nsImage: images[n.clamped(0, images.count - 1)]).resizable().scaledToFill()
                            .frame(width: width / CGFloat(count), height: 57).clipped()
                    }
                }.allowsHitTesting(false)
            }
            if width > 76 {
                Text(clip.duration.clock(fraction: true) + (clip.rate == 1 ? "" : "  \(clip.rate.formatted())×"))
                    .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.white).padding(.horizontal, 6).padding(.vertical, 2)
                    .background(.black.opacity(0.62), in: RoundedRectangle(cornerRadius: 4)).padding(.bottom, 5).padding(.leading, 13)
            }
        }.frame(width: width, height: 57).clipShape(RoundedRectangle(cornerRadius: 4))
            .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(selected ? selectionColor : Color.primary.opacity(0.25), lineWidth: selected ? 2.5 : 1))
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { value in
                model.selectClip(index, go: false)
                model.seek(model.project.offset(of: index) + value.location.x / width * clip.duration)
            })
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Clip \(index + 1), \(clip.duration.clock(fraction: true))")
            .accessibilityAction { model.selectClip(index) }
            .accessibilityAddTraits(selected ? .isSelected : [])
            .overlay {
                if selected && width > 30 {
                    HStack { handle(true); Spacer(minLength: 0); handle(false) }
                }
            }
    }

    private func handle(_ leading: Bool) -> some View {
        RoundedRectangle(cornerRadius: 3).fill(selectionColor).frame(width: 10, height: 57)
            .overlay(Capsule().fill(Color.white).frame(width: 2, height: 17))
            .onHover { hover in if hover { NSCursor.resizeLeftRight.set() } else { NSCursor.arrow.set() } }
            .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global).onChanged { value in
                if dragStart == nil { dragStart = clip; initialDuration = model.duration }
                guard let start = dragStart else { return }
                let seconds = value.translation.width / timelineWidth * initialDuration * start.rate
                if leading { model.trim(index, start: start.start + seconds) }
                else { model.trim(index, end: start.end + seconds) }
            }.onEnded { _ in dragStart = nil })
    }
}
