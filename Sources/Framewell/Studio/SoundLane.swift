import SwiftUI

struct SoundLane: View {
    @ObservedObject var model: StudioModel
    let width: CGFloat

    var body: some View {
        ZStack(alignment: .leading) {
            RoundedRectangle(cornerRadius: 4).fill(Color.primary.opacity(0.055)).contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).onChanged { value in
                    model.seek(value.location.x / width * model.duration)
                })
            if model.project.sounds.isEmpty {
                Button("＋ Add audio…", action: model.chooseAudio).buttonStyle(.plain).font(.caption)
                    .foregroundStyle(.secondary).padding(.leading, 10)
            }
            ForEach(model.project.sounds) { part in
                if part.offset < model.duration {
                    SoundStrip(model: model, clip: part, width: width)
                        .zIndex(part.id == model.soundID ? 2 : 1)
                }
            }
        }.frame(width: width, height: 32).clipped()
    }
}

private struct SoundStrip: View {
    @ObservedObject var model: StudioModel
    let clip: SoundClip
    let width: CGFloat
    @State private var original: SoundClip?
    var active: Bool { model.panel == .audio && clip.id == model.soundID }
    var visible: Double { min(model.duration - clip.offset, clip.duration) }
    var length: CGFloat { max(4, visible / model.duration * width) }
    var body: some View {
        ZStack(alignment: .leading) {
            RoundedRectangle(cornerRadius: 4).fill(Color.iris.opacity(active ? 0.23 : 0.11))
            let samples = model.waveforms[clip.file.id] ?? []
            let duration = visible
            Canvas { context, size in
                guard !samples.isEmpty else { return }
                var line = Path()
                let scale = Double(samples.count) / clip.file.duration
                for x in stride(from: 1.0, to: size.width, by: 2.5) {
                    let t = x / size.width * duration
                    let i = Int((clip.start + t) * scale).clamped(0, samples.count - 1)
                    let amplitude = min(1, Double(samples[i]) * clip.volume * clip.fades.amount(at: t, duration: duration))
                    let peak = max(0.6, (size.height / 2 - 4) * amplitude)
                    line.move(to: .init(x: x, y: size.height / 2 - peak))
                    line.addLine(to: .init(x: x, y: size.height / 2 + peak))
                }
                context.stroke(line, with: .color(.iris.opacity(active ? 0.95 : 0.78)), lineWidth: 1.6)
            }
            if length > 88 {
                Text(clip.file.name).font(.system(size: 10, weight: .medium)).lineLimit(1).foregroundStyle(.white)
                    .padding(.horizontal, 6).padding(.vertical, 2).background(.black.opacity(0.68), in: RoundedRectangle(cornerRadius: 4))
                    .padding(.horizontal, 14)
            }
        }.frame(width: length, height: 32).clipShape(RoundedRectangle(cornerRadius: 4))
            .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Color.iris.opacity(active ? 1 : 0.55), lineWidth: active ? 2 : 1))
            .contentShape(Rectangle())
            .gesture(drag(.move))
            .overlay {
                if active && length > 36 {
                    HStack {
                        handle(.leading)
                        Spacer(minLength: 0)
                        handle(.trailing)
                    }
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Audio clip, \(clip.file.name), at \(clip.offset.clock(fraction: true))")
            .accessibilityAction { model.soundID = clip.id; model.panel = .audio; model.seek(clip.offset) }
            .offset(x: clip.offset / model.duration * width)
    }

    private enum Operation { case leading, move, trailing }

    private func handle(_ edge: Operation) -> some View {
        RoundedRectangle(cornerRadius: 3).fill(Color.iris).frame(width: 9, height: 32)
            .overlay(Capsule().fill(Color.panel).frame(width: 2, height: 12))
            .onHover { if $0 { NSCursor.resizeLeftRight.set() } else { NSCursor.arrow.set() } }
            .gesture(drag(edge))
    }

    private func drag(_ operation: Operation) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .global).onChanged { value in
            if original == nil {
                model.pause()
                model.panel = .audio
                model.soundID = clip.id
                original = clip
            }
            guard var result = original, abs(value.translation.width) > 0.5 else { return }
            let delta = value.translation.width / width * model.duration
            switch operation {
            case .leading:
                result.trim(leading: true, by: min(delta, model.duration - result.offset - 0.04))
            case .move:
                result.offset = (result.offset + delta).clamped(0, max(0, model.duration - 0.04))
            case .trailing:
                result.end = (result.start + min(result.duration, model.duration - result.offset) + delta)
                    .clamped(min(result.file.duration, result.start + 0.04), result.file.duration)
            }
            model.setSound(result, field: "drag-\(operation)")
        }.onEnded { _ in original = nil }
    }
}
