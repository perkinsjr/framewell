import SwiftUI

// Show a live outline while dragging. Recompose the player only on release,
// keeping the geometry stable while the user positions or resizes a layer.
struct EffectPlacement: View {
    @ObservedObject var model: StudioModel
    let size: CGSize
    @State private var center: CGPoint?
    @State private var draftSize: CGSize?
    @State private var frozenRegion: CGRect?

    private var region: CGRect { frozenRegion ?? model.project.region(at: model.sourceTime, pointer: model.pointer) }
    private var layer: VideoOverlay? {
        guard model.panel == .overlay, let selected = model.overlay,
              model.sourceTime >= selected.start, model.sourceTime < selected.end else { return nil }
        return selected
    }

    private func local(_ point: CGPoint) -> CGPoint {
        CGPoint(x: (point.x - region.minX) / region.width * size.width,
                y: (point.y - region.minY) / region.height * size.height)
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear.contentShape(Rectangle()).gesture(move)
            if let layer, !model.playing, layer.kind != .title {
                let middle = center ?? local(layer.center)
                let box = draftSize ?? CGSize(width: layer.width / region.width * size.width,
                                             height: layer.height / region.height * size.height)
                Rectangle().stroke(.black.opacity(0.7), lineWidth: 2)
                    .overlay(Rectangle().stroke(.white, style: .init(lineWidth: 1.5, dash: [5, 4])))
                    .frame(width: max(1, box.width), height: max(1, box.height))
                    .position(middle).allowsHitTesting(false)
                if center == nil {
                    let corner = middle + CGPoint(x: box.width / 2, y: box.height / 2)
                    Circle().fill(.white).frame(width: 10, height: 10).overlay(Circle().stroke(Color.brand, lineWidth: 2))
                        .frame(width: 21, height: 21).contentShape(Rectangle()).gesture(resize(layer))
                        .position(corner).help("Drag to resize from the center")
                }
            } else if let center {
                Image(systemName: "scope").font(.title).foregroundStyle(.white).shadow(radius: 2)
                    .position(center).allowsHitTesting(false)
            }
        }
        .frame(width: size.width, height: size.height).clipped().contentShape(Rectangle())
        .onHover { active in if active { NSCursor.crosshair.set() } else { NSCursor.arrow.set() } }
        .help("Click or drag to position the selected effect")
    }

    private var move: some Gesture {
        DragGesture(minimumDistance: 0).onChanged { value in
            if frozenRegion == nil { model.pause(); frozenRegion = region }
            var proposed = value.location
            if let layer, layer.kind != .title {
                let anchor = local(layer.center)
                let box = CGRect(local(layer.rectangle.origin), local(layer.rectangle.end))
                if box.contains(value.startLocation) {
                    proposed = anchor + (value.location - value.startLocation)
                }
            }
            center = proposed.clamped(to: size.rect)
        }.onEnded { _ in
            if let center { model.place(center.normalized(in: size.rect)) }
            center = nil
            frozenRegion = nil
        }
    }

    private func resize(_ layer: VideoOverlay) -> some Gesture {
        DragGesture(minimumDistance: 1, coordinateSpace: .global).onChanged { value in
            if frozenRegion == nil { model.pause(); frozenRegion = region }
            let originalW = layer.width / region.width * size.width
            let originalH = layer.height / region.height * size.height
            let w = (originalW + value.translation.width * 2).clamped(4, size.width / region.width)
            let h = (originalH + value.translation.height * 2).clamped(4, size.height / region.height)
            if layer.kind == .image {
                let k = min(w / originalW, size.height / region.height / originalH)
                draftSize = CGSize(width: originalW * k, height: originalH * k)
            } else { draftSize = CGSize(width: w, height: h) }
        }.onEnded { _ in
            if let draftSize {
                model.resizeOverlay(CGSize(width: draftSize.width / size.width * region.width,
                                          height: draftSize.height / size.height * region.height))
            }
            draftSize = nil
            frozenRegion = nil
        }
    }
}
