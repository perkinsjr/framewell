import SwiftUI

// A source effect can be visible in more than one timeline segment after cuts,
// speed changes or duplication. Only draw handles at its actual source edges.
struct EffectSpan: Equatable {
    enum Edge { case start, move, end }
    let start: Double
    let end: Double
    let speed: Double
    let clipStart: Double
    let clipEnd: Double
    let recordingDuration: Double

    init(project: MovieProject, visible: ClosedRange<Double>, start: Double, end: Double) {
        let clip = project.clips[project.map((visible.lowerBound + visible.upperBound) / 2).index]
        self.start = start
        self.end = end
        speed = clip.rate
        clipStart = clip.start
        clipEnd = clip.end
        recordingDuration = project.sourceDuration
    }
    var showsStart: Bool { start >= clipStart - 0.0001 }
    var showsEnd: Bool { end <= clipEnd + 0.0001 }

    func adjusted(_ edge: Edge, timelineDelta: Double) -> ClosedRange<Double> {
        let short = min(0.04, end - start, clipEnd - clipStart)
        let delta = timelineDelta * speed
        switch edge {
        case .move:
            let movement = delta.clamped(max(-start, clipStart + short - end), min(recordingDuration - end, clipEnd - short - start))
            return max(0, start + movement)...min(recordingDuration, end + movement)
        case .start:
            return (start + delta).clamped(0, min(end, clipEnd) - short)...end
        case .end:
            return start...(end + delta).clamped(max(start, clipStart) + short, recordingDuration)
        }
    }
}

struct EffectStrip: View {
    @ObservedObject var model: StudioModel
    let panel: StudioPanel
    let id: UUID
    let start: Double
    let end: Double
    let range: ClosedRange<Double>
    let timelineWidth: CGFloat
    let text: String
    let icon: String
    let tint: Color
    @State private var initial: EffectSpan?
    @State private var moved = false
    private var selected: Bool {
        model.panel == panel && (panel == .zoom ? model.zoomID == id : model.overlayID == id)
    }
    private var solid: Color { panel == .zoom ? Color.cobalt : Ink(0xBE391F).color }
    private var w: CGFloat { max(4, (range.upperBound - range.lowerBound) / model.duration * timelineWidth) }
    private var span: EffectSpan { EffectSpan(project: model.project, visible: range, start: start, end: end) }

    var body: some View {
        HStack(spacing: 5) {
            if w > 26 { Image(systemName: icon) }
            if w > 49 { Text(text).lineLimit(1) }
        }.padding(.horizontal, min(selected ? 13 : 8, w / 4)).frame(width: w, height: 28, alignment: .leading)
            .foregroundStyle(selected ? .white : tint).font(.system(size: 11.5, weight: .semibold))
            .background(selected ? solid : tint.opacity(0.115), in: RoundedRectangle(cornerRadius: 4))
            .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(selected ? solid : tint.opacity(0.32), lineWidth: 1))
            .clipped()
            .contentShape(Rectangle())
            .gesture(drag(.move))
            .overlay {
                if selected && w >= 24 {
                    HStack(spacing: 0) {
                        if span.showsStart { handle(.start) }
                        Spacer(minLength: 0)
                        if span.showsEnd { handle(.end) }
                    }
                }
            }
            .help("Click to preview. Drag to move, or drag either end to adjust the duration.")
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(panel.rawValue), \(text), \(range.lowerBound.clock(fraction: true)) to \(range.upperBound.clock(fraction: true))")
            .accessibilityAction { select(); model.seek((range.lowerBound + range.upperBound) / 2) }
            .offset(x: range.lowerBound / model.duration * timelineWidth).zIndex(selected ? 2 : 1)
    }

    private func select() {
        model.panel = panel
        if panel == .zoom { model.zoomID = id } else { model.overlayID = id }
        model.pause()
    }

    private func handle(_ edge: EffectSpan.Edge) -> some View {
        Capsule().fill(.white.opacity(0.93)).frame(width: 2, height: 13).frame(width: 11, height: 28)
            .contentShape(Rectangle())
            .onHover { if $0 { NSCursor.resizeLeftRight.set() } else { NSCursor.arrow.set() } }
            .gesture(drag(edge))
    }

    private func drag(_ edge: EffectSpan.Edge) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .global).onChanged { value in
            if initial == nil { initial = span; select() }
            guard let initial, abs(value.translation.width) > 1 || moved else { return }
            moved = true
            let delta = value.translation.width * model.duration / timelineWidth
            let next = initial.adjusted(edge, timelineDelta: delta)
            model.retime(id: id, panel: panel, range: next)
        }.onEnded { _ in
            if !moved { model.seek((range.lowerBound + range.upperBound) / 2) }
            initial = nil
            moved = false
        }
    }
}
