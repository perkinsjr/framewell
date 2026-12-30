import CoreImage
import AppKit
import AVFoundation

private extension CIImage {
    func located(_ rect: CGRect) -> CIImage {
        let sx = rect.width / extent.width
        let sy = rect.height / extent.height
        return transformed(by: .init(a: sx, b: 0, c: 0, d: sy, tx: rect.minX - extent.minX * sx, ty: rect.minY - extent.minY * sy))
    }
    func opacity(_ amount: CGFloat) -> CIImage {
        applyingFilter("CIColorMatrix", parameters: ["inputAVector": CIVector(x: 0, y: 0, z: 0, w: amount.clamped(0, 1))])
    }
    func oriented(_ transform: CGAffineTransform) -> CIImage {
        guard !transform.isIdentity else { return self }
        let flip = CGAffineTransform(scaleX: 1, y: -1)
        let moved = transformed(by: flip.concatenating(transform).concatenating(flip))
        return moved.transformed(by: .init(translationX: -moved.extent.minX, y: -moved.extent.minY))
    }
}

// One immutable rendering recipe is shared by the player, MP4 encoder and GIF
// exporter. Document coordinates are normalized from the top left. Core Image
// coordinates are in pixels from the lower left.
final class MovieRenderer: @unchecked Sendable {
    let project: MovieProject
    let pointer: PointerTrack
    let clicks: [PointerSample]
    let transform: CGAffineTransform
    let originalSize: CGSize
    let extraTransforms: [UUID: CGAffineTransform]
    let size: CGSize
    let content: CGRect
    let backdrop: CIImage
    let mask: CIImage?
    private let cursor: CIImage?
    private let ring: CIImage?
    private let glow: CIImage?
    private let titles: [UUID: CIImage]
    private let pictures: [UUID: CIImage]
    private static let black = CIImage(color: CIColor.black)

    init(project: MovieProject, pointer: PointerTrack, originalSize: CGSize, transform: CGAffineTransform,
         output: CGSize, extraTransforms: [UUID: CGAffineTransform] = [:], overlayImages: [UUID: CGImage] = [:]) {
        self.originalSize = originalSize
        self.extraTransforms = extraTransforms
        pictures = overlayImages.mapValues { CIImage(cgImage: $0) }
        self.project = project
        self.pointer = pointer
        self.transform = transform
        self.size = output
        clicks = pointer.clicks
        let layout = project.frame.layout(project.sourceSize(originalSize))
        let factor = output.width / layout.canvas.width
        let top = CGRect(x: layout.content.minX * factor, y: layout.content.minY * output.height / layout.canvas.height,
                         width: layout.content.width * factor, height: layout.content.height * output.height / layout.canvas.height)
        content = top.flipped(in: output.height)
        let black = Self.black.cropped(to: output.rect)
        if project.frame.background != .none || project.frame.shadow > 0,
           let image = Bitmap.draw(output, body: { c in project.frame.paint(c, canvas: output.rect, content: top) }) {
            backdrop = CIImage(cgImage: image).composited(over: black)
        } else { backdrop = black }
        let radius = project.frame.corner * top.size.longest / 100
        if radius > 0, let alpha = Bitmap.draw(output, body: { c in
            c.setFillColor(Ink.white.cg)
            c.rounded(top, radius)
            c.fillPath()
        }) { mask = CIImage(cgImage: alpha) } else { mask = nil }
        cursor = Self.pointerGlyph(project.cursor)
        ring = Self.circle(project.cursor.tint, filled: false)
        glow = Self.circle(project.cursor.tint, filled: true)
        var labels: [UUID: CIImage] = [:]
        for overlay in project.overlays where overlay.kind == .title {
            let letter = (overlay.font / 100 * top.size.longest).clamped(9, 720)
            var text = Mark(tool: .text, start: .zero, end: .zero)
            text.style.fontSize = letter
            text.style.caption = overlay.caption
            text.style.ink = overlay.color
            text.text = String(overlay.text.prefix(320))
            if let placeholder = Bitmap.draw(.init(width: 1, height: 1), body: { _ in }),
               let image = Bitmap.draw(text.textSize, body: { text.paint($0, original: placeholder) }) {
                labels[overlay.id] = CIImage(cgImage: image)
            }
        }
        titles = labels
    }

    private static func pointerGlyph(_ style: CursorStyle) -> CIImage? {
        pointerBitmap(style).map { CIImage(cgImage: $0) }
    }

    static func pointerBitmap(_ style: CursorStyle) -> CGImage? {
        Bitmap.draw(CGSize(width: 120, height: 144)) { c in
            let dark = style.shape == .black
            c.setFillColor(style.shape == .tinted || style.shape == .dot ? style.tint.cg : (dark ? Ink.black.cg : Ink.white.cg))
            c.setStrokeColor(dark || style.shape == .dot ? Ink.white.cg : Ink.black.opacity(0.85))
            c.setLineWidth(6)
            c.setLineJoin(.round)
            c.setShadow(offset: .init(width: 0, height: -5), blur: 6, color: Ink.black.opacity(0.42))
            if style.shape == .dot {
                c.addEllipse(in: CGRect(x: 27, y: 39, width: 66, height: 66))
            } else {
                c.move(to: .init(x: 16, y: 12))
                for p in [CGPoint(x: 17, y: 110), CGPoint(x: 42, y: 86), CGPoint(x: 61, y: 127),
                          CGPoint(x: 81, y: 117), CGPoint(x: 61, y: 78), CGPoint(x: 97, y: 77)] { c.addLine(to: p) }
                c.closePath()
            }
            c.drawPath(using: .fillStroke)
        }
    }

    private static func circle(_ ink: Ink, filled: Bool) -> CIImage? {
        Bitmap.draw(CGSize(width: 160, height: 160)) { c in
            c.setStrokeColor(ink.cg)
            c.setFillColor(ink.opacity(filled ? 0.3 : 0.12))
            c.setLineWidth(8)
            c.addEllipse(in: CGRect(x: 5, y: 5, width: 150, height: 150))
            c.drawPath(using: filled ? .fill : .fillStroke)
        }.map { CIImage(cgImage: $0) }
    }

    private func position(_ point: CGPoint, in region: CGRect) -> CGPoint {
        CGPoint(x: content.minX + (point.x - region.minX) / region.width * content.width,
                y: content.maxY - (point.y - region.minY) / region.height * content.height)
    }
    private func rectangle(_ area: CGRect, in region: CGRect) -> CGRect {
        CGRect(position(area.origin, in: region), position(area.end, in: region))
    }

    private func drawPointer(over input: CIImage, time: Double, region: CGRect) -> CIImage {
        let style = project.cursor
        var image = input
        let base = content.size.longest / 1440
        if style.clicks, let ring {
            let index = PointerTrack.lastIndex(clicks, by: time)
            if index >= 0 {
                let tap = clicks[index]
                let life = (time - tap.time) / 0.53
                if life < 1 {
                    let p = position(tap.point, in: region)
                    let radius = (12 + 40 * (1 - pow(1 - life, 2))) * style.clickSize * base
                    image = ring.located(CGRect(origin: p, size: .zero).inset(-radius)).opacity(1 - life * life).composited(over: image)
                }
            }
        }
        if style.show, let cursor, let sample = pointer.position(time, smoothing: style.smoothing) {
            let p = position(sample.point, in: region)
            let k = base * style.scale * (sample.pressed ? 0.86 : 1) / 4
            if style.halo, let glow {
                image = glow.located(CGRect(origin: p, size: .zero).inset(-k * 110)).composited(over: image)
            }
            let anchor = style.shape == .dot ? CGPoint(x: 60, y: 72) : CGPoint(x: 16, y: 132)
            let r = CGRect(origin: p - anchor * k, size: cursor.extent.size * k)
            image = cursor.located(r).composited(over: image)
        }
        return image
    }

    private func overlays(over input: CIImage, time: Double, region: CGRect) -> CIImage {
        var image = input
        let active = project.overlays.filter { time >= $0.start && time < $0.end }
        for cue in active {
            let r = rectangle(cue.rectangle, in: region).integral
            switch cue.kind {
            case .image:
                guard let id = cue.imageID, let picture = pictures[id], r.intersects(content) else { continue }
                image = picture.located(r.fitted(picture.extent.size)).opacity(cue.opacity ?? 1).composited(over: image)
            case .blur:
                guard r.intersects(content) else { continue }
                let filter = image.clampedToExtent().applyingGaussianBlur(sigma: max(5, content.width / 105))
                image = filter.cropped(to: r.intersection(content)).composited(over: image)
            case .outline, .spotlight:
                let color = cue.kind == .outline ? CIColor(cgColor: cue.color.cg) : CIColor(red: 0, green: 0, blue: 0, alpha: 0.56)
                let outer = cue.kind == .outline ? r.inset(-max(2, content.size.longest / 360)) : content
                let solid = CIImage(color: color).cropped(to: outer)
                let cut = CIImage(color: .white).cropped(to: r)
                let frame = solid.applyingFilter("CISourceOutCompositing", parameters: [kCIInputBackgroundImageKey: cut])
                image = frame.composited(over: image)
            case .title:
                guard let text = titles[cue.id] else { continue }
                let k = min(1, text.extent.size.fit(in: content.size * 0.94))
                let size = text.extent.size * k
                let center = position(cue.center, in: region)
                let rect = CGRect(x: center.x - size.width / 2, y: center.y - size.height / 2, width: size.width, height: size.height)
                let opacity = (min(time - cue.start, cue.end - time) * 7).clamped(0, 1)
                image = text.located(rect).opacity(opacity).composited(over: image)
            case .mask: break
            }
        }
        for cue in active where cue.kind == .mask {
            let black = Self.black.cropped(to: rectangle(cue.rectangle, in: region).integral)
            image = black.composited(over: image)
        }
        return image
    }

    func render(_ raw: CIImage, at timelineTime: Double) -> CIImage {
        let (index, t) = project.map(timelineTime)
        let file = project.input(at: t)
        let oriented = raw.oriented(file.flatMap { extraTransforms[$0.id] } ?? transform)
        let source: CIImage
        if file != nil, oriented.extent.size != originalSize {
            let canvas = originalSize.rect
            source = oriented.located(canvas.fitted(oriented.extent.size)).composited(over: Self.black.cropped(to: canvas)).cropped(to: canvas)
        } else {
            source = oriented
        }
        let region = project.region(at: t, pointer: pointer)
        let sx = content.width / (region.width * source.extent.width)
        let sy = content.height / (region.height * source.extent.height)
        let matrix = CGAffineTransform(a: sx, b: 0, c: 0, d: sy,
                                       tx: content.minX - region.minX * source.extent.width * sx,
                                       ty: content.minY - (1 - region.maxY) * source.extent.height * sy)
        // Mask before filtering too. A zoom in motion must not spread covered
        // source pixels into the blur kernel around the redaction.
        var masked = source
        for cue in project.overlays where cue.kind == .mask && cue.start <= t && t < cue.end {
            let box = cue.rectangle
            let pixels = CGRect(x: box.minX * source.extent.width, y: (1 - box.maxY) * source.extent.height,
                                width: box.width * source.extent.width, height: box.height * source.extent.height)
            let area = pixels.integral.intersection(source.extent)
            if !area.isEmpty { masked = Self.black.cropped(to: area).composited(over: masked) }
        }
        // Separate the mask pass from any resampling. Without this boundary
        // Core Image can interpolate the raw frame before compositing the mask.
        if masked !== source { masked = masked.insertingIntermediate() }
        var image = masked.clampedToExtent().transformed(by: matrix)
        if project.motionBlur > 0 && !project.zooms.isEmpty {
            let last = project.region(at: max(0, t - 1 / 60), pointer: pointer)
            let motion = position(CGPoint(x: 0.25, y: 0.25), in: last) - position(CGPoint(x: 0.25, y: 0.25), in: region)
            let radius = min(28, hypot(motion.x, motion.y) * project.motionBlur * 0.6)
            if radius > 0.25 {
                image = image.applyingFilter("CIMotionBlur", parameters: [kCIInputRadiusKey: radius, kCIInputAngleKey: atan2(motion.y, motion.x)])
            }
        }
        image = image.cropped(to: content)
        if file == nil && !pointer.samples.isEmpty { image = drawPointer(over: image, time: t, region: region) }
        if !project.overlays.isEmpty { image = overlays(over: image, time: t, region: region) }
        image = image.cropped(to: content)
        if let mask {
            image = image.applyingFilter("CIBlendWithAlphaMask", parameters: [kCIInputBackgroundImageKey: backdrop, kCIInputMaskImageKey: mask])
        } else { image = image.composited(over: backdrop) }
        let clip = project.clips[index]
        if let fades = clip.fades {
            let alpha = fades.amount(at: (t - clip.start) / clip.rate, duration: clip.duration)
            if alpha < 1 {
                image = Self.black.cropped(to: size.rect).opacity(1 - alpha).composited(over: image)
            }
        }
        return image.cropped(to: size.rect)
    }
}

final class MovieInstruction: NSObject, AVVideoCompositionInstructionProtocol, @unchecked Sendable {
    let timeRange: CMTimeRange
    let enablePostProcessing = false
    let containsTweening = true
    let passthroughTrackID = kCMPersistentTrackID_Invalid
    let trackID: CMPersistentTrackID
    let renderer: MovieRenderer
    var requiredSourceTrackIDs: [NSValue]? { [NSNumber(value: trackID)] }
    init(duration: CMTime, trackID: CMPersistentTrackID, renderer: MovieRenderer) {
        self.timeRange = CMTimeRange(start: .zero, duration: duration)
        self.trackID = trackID
        self.renderer = renderer
    }
}

final class MovieCompositor: NSObject, AVVideoCompositing, @unchecked Sendable {
    var sourcePixelBufferAttributes: [String: any Sendable]? {
        [kCVPixelBufferPixelFormatTypeKey as String: [kCVPixelFormatType_32BGRA, kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, kCVPixelFormatType_420YpCbCr8BiPlanarFullRange],
         kCVPixelBufferMetalCompatibilityKey as String: true]
    }
    var requiredPixelBufferAttributesForRenderContext: [String: any Sendable] {
        [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
         kCVPixelBufferMetalCompatibilityKey as String: true]
    }
    func renderContextChanged(_ newRenderContext: AVVideoCompositionRenderContext) {}

    func startRequest(_ request: AVAsynchronousVideoCompositionRequest) {
        autoreleasepool {
            guard let recipe = request.videoCompositionInstruction as? MovieInstruction,
                  let frame = request.sourceFrame(byTrackID: recipe.trackID),
                  let output = request.renderContext.newPixelBuffer() else {
                request.finish(with: UserFailure("A frame was missing while rendering the video."))
                return
            }
            let image = recipe.renderer.render(CIImage(cvPixelBuffer: frame), at: request.compositionTime.seconds)
            Bitmap.ci.render(image, to: output, bounds: recipe.renderer.size.rect, colorSpace: Bitmap.space)
            request.finish(withComposedVideoFrame: output)
        }
    }
}
