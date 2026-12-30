import SwiftUI

struct ZoomOverview: View {
    @ObservedObject var model: StudioModel
    var cue: ZoomCue
    @State private var draft: CGPoint?
    private var sampleTime: Double {
        let t = model.sourceTime
        return t >= cue.start && t < cue.end ? t : (cue.start + cue.end) / 2
    }

    private var image: NSImage? {
        let t = sampleTime
        let range = model.project.bounds(at: t)
        let samples: [NSImage]
        if let input = model.project.input(at: t) { samples = model.addedThumbnails[input.id] ?? [] }
        else { samples = model.thumbnails }
        guard !samples.isEmpty else { return nil }
        let f = (t - range.lowerBound) / max(0.0001, range.upperBound - range.lowerBound)
        return samples[Int(f * Double(samples.count)).clamped(0, samples.count - 1)]
    }

    private var target: CGPoint {
        if let draft { return draft }
        if cue.followsPointer, let point = model.pointer.position(sampleTime, smoothing: 1)?.point { return point }
        return cue.center
    }

    var body: some View {
        GeometryReader { geo in
            let source = geo.size.rect.fitted(model.source.size)
            let crop = model.project.crop
            let camera = Viewport(zoom: cue.factor, center: target.normalized(in: crop)).box
            let box = CGRect(x: (crop.minX + camera.minX * crop.width) * source.width,
                             y: (crop.minY + camera.minY * crop.height) * source.height,
                             width: camera.width * crop.width * source.width, height: camera.height * crop.height * source.height)
            ZStack {
                Color.black
                if let image { Image(nsImage: image).resizable().scaledToFit() }
                Canvas { context, size in
                    var matte = Path(size.rect)
                    matte.addRect(box)
                    context.fill(matte, with: .color(.black.opacity(0.47)), style: FillStyle(eoFill: true))
                    context.stroke(Path(box.inset(1)), with: .color(Color.cobalt), lineWidth: 2)
                }
                Circle().fill(Color.cobalt).frame(width: 10, height: 10)
                    .overlay(Circle().strokeBorder(.white, lineWidth: 2))
                    .shadow(color: .black.opacity(0.4), radius: 1, y: 1)
                    .position(target.scaled(to: source.size))
            }.frame(width: source.width, height: source.height)
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .contentShape(Rectangle())
                .overlay {
                    PointerSurface(crosshair: true) { event in
                        let point = event.position.clamped(to: source.size.rect).normalized(in: source.size.rect)
                        if event.finished {
                            model.setZoomFocus(point)
                            draft = nil
                        } else {
                            if draft == nil { model.pause() }
                            draft = point
                        }
                    }
                }
                .position(source.center)
        }.frame(height: 140)
            .padding(5).background(Color.subtle, in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color.rule, lineWidth: 0.65).allowsHitTesting(false))
            .help("Drag to set the zoom focus. The box shows the view at full magnification.")
            .accessibilityElement(children: .ignore).accessibilityLabel("Zoom focus")
            .accessibilityValue("\(Int(target.x * 100)) percent from the left, \(Int(target.y * 100)) percent from the top")
            .accessibilityAction(named: "Move left") { model.setZoomFocus(target + CGPoint(x: -0.05, y: 0)) }
            .accessibilityAction(named: "Move right") { model.setZoomFocus(target + CGPoint(x: 0.05, y: 0)) }
            .accessibilityAction(named: "Move up") { model.setZoomFocus(target + CGPoint(x: 0, y: -0.05)) }
            .accessibilityAction(named: "Move down") { model.setZoomFocus(target + CGPoint(x: 0, y: 0.05)) }
    }
}

struct CursorChoices: View {
    @Binding var style: CursorStyle

    var body: some View {
        HStack(spacing: 8) {
            ForEach(CursorShape.allCases, id: \.self) { shape in
                let active = shape == style.shape
                Button { style.shape = shape } label: {
                    VStack(spacing: 6) {
                        PointerGlyph(shape: shape, tint: style.tint).equatable()
                        Text(shape.rawValue.components(separatedBy: " ").first ?? "").font(.system(size: 11, weight: .medium))
                            .foregroundStyle(active ? Color.brand : Color.ink)
                    }.frame(maxWidth: .infinity, minHeight: 70)
                        .background(active ? Color.selection.opacity(0.7) : Color.surface, in: RoundedRectangle(cornerRadius: 6))
                        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(active ? Color.brand : Color.rule, lineWidth: active ? 1.6 : 0.7))
                }.buttonStyle(RowStyle(radius: 6))
                    .accessibilityLabel(shape.rawValue).accessibilityAddTraits(active ? .isSelected : []).help(shape.rawValue)
            }
        }
    }
}

// The playhead updates its parent 30 times a second. Rerasterize only
// when a property used by the actual pointer drawing changes.
private struct PointerGlyph: View, Equatable {
    let shape: CursorShape
    let tint: Ink

    var body: some View {
        if let icon = MovieRenderer.pointerBitmap(CursorStyle(shape: shape, tint: tint)) {
            Image(decorative: icon, scale: 1).resizable().interpolation(.high).scaledToFit().frame(height: 29)
        }
    }
}
