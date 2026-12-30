import Foundation
import CoreGraphics

struct PointerSample: Codable, Equatable {
    let time: Double
    let point: CGPoint
    var visible = true
    var pressed = false
}

struct PointerTrack: Codable, Equatable {
    var samples: [PointerSample] = []
    var clicks: [PointerSample] {
        var held = false
        return samples.filter { sample in
            defer { held = sample.pressed }
            return sample.visible && sample.pressed && !held
        }
    }

    static func lastIndex(_ values: [PointerSample], by time: Double) -> Int {
        var lower = 0, upper = values.count
        while lower < upper {
            let m = (lower + upper) / 2
            if values[m].time <= time { lower = m + 1 } else { upper = m }
        }
        return lower - 1
    }

    func at(_ time: Double) -> PointerSample? {
        let index = Self.lastIndex(samples, by: time)
        guard index >= 0, samples[index].visible else { return nil }
        let left = samples[index]
        guard index + 1 < samples.count, samples[index + 1].visible else { return left }
        let right = samples[index + 1]
        let f = ((time - left.time) / max(0.00001, right.time - left.time)).clamped(0, 1)
        return PointerSample(time: time, point: left.point + (right.point - left.point) * f, pressed: left.pressed)
    }

    func position(_ time: Double, smoothing: Double) -> PointerSample? {
        guard let here = at(time) else { return nil }
        if smoothing <= 0 || here.pressed { return here }
        var result = here.point * 5
        var total: CGFloat = 5
        for offset in [-4, -3, -2, -1, 1, 2, 3, 4] {
            let distance = Double(offset) * 0.046 * smoothing
            if let sample = at(time + distance), sample.point.distance(here.point) < 0.4 {
                let weight = CGFloat(5 - abs(offset))
                result = result + sample.point * weight
                total += weight
            }
        }
        return PointerSample(time: time, point: result * (1 / total))
    }
}

enum CursorShape: String, Codable, CaseIterable {
    case black = "Black arrow", white = "White arrow", tinted = "Color arrow", dot = "Dot"
}

struct CursorStyle: Codable, Equatable {
    var show = true
    var clicks = true
    var shape: CursorShape = .black
    var scale: Double = 1.15
    var smoothing: Double = 0.55
    var clickSize: Double = 1
    var tint = Ink.cobalt
    var halo = false
}

struct Clip: Identifiable, Equatable, Codable {
    var id = UUID()
    var start: Double
    var end: Double
    var rate: Double = 1
    var volume: Double = 1
    var fades: Fades?
    var duration: Double { max(0, end - start) / rate }
}

struct ZoomCue: Identifiable, Equatable, Codable {
    var id = UUID()
    var start: Double
    var end: Double
    var center: CGPoint
    var factor: Double = 1.75
    var ease: Double = 0.42
    var followsPointer = false
    var automatic = false

    func amount(at time: Double) -> Double {
        guard time >= start, time < end else { return 0 }
        let ramp = min((end - start) / 2, max(0, ease))
        if ramp <= 0 { return 1 }
        let p = (min(time - start, end - time) / ramp).clamped(0, 1)
        return p * p * (3 - 2 * p)
    }

    static func smart(clicks: [PointerSample], duration: Double) -> [ZoomCue] {
        var result = [ZoomCue]()
        for tap in clicks where tap.time >= 0 && tap.time < duration {
            let start = max(0, tap.time - 0.57)
            let end = min(duration, tap.time + 1.74)
            if var last = result.last, start < last.end + 0.25 {
                let near = last.center.distance(tap.point) < 0.22
                if near || tap.time - last.start < 1.0 {
                    last.end = max(end, last.end)
                    if !near { last.followsPointer = true }
                    result[result.count - 1] = last
                    continue
                }
                last.end = max(last.start + 0.4, start)
                result[result.count - 1] = last
            }
            if end - start > 0.32 {
                result.append(ZoomCue(start: start, end: end, center: tap.point, automatic: true))
            }
        }
        return result
    }
}

enum OverlayType: String, Codable, CaseIterable {
    case title = "Text", image = "Image", mask = "Redact", blur = "Blur", outline = "Outline", spotlight = "Spotlight"
    var icon: String {
        switch self {
        case .title: return "textformat"
        case .image: return "photo.badge.plus"
        case .mask: return "rectangle.fill"
        case .blur: return "drop.halffull"
        case .outline: return "rectangle"
        case .spotlight: return "scope"
        }
    }
}

struct VideoOverlay: Identifiable, Equatable, Codable {
    var id = UUID()
    var kind: OverlayType
    var start: Double
    var end: Double
    var center = CGPoint(x: 0.5, y: 0.5)
    var width: Double = 0.32
    var height: Double = 0.16
    var text = "Add a title"
    var color = Ink.white
    var font: Double = 4
    var caption = true
    var imageID: UUID?
    var opacity: Double?
    var rectangle: CGRect {
        CGRect(x: center.x - width / 2, y: center.y - height / 2, width: width, height: height)
    }
}

struct Viewport: Equatable {
    var zoom: CGFloat
    var center: CGPoint
    var box: CGRect {
        let len: CGFloat = 1 / zoom
        return CGRect(x: (center.x - len / 2).clamped(0, 1 - len),
                      y: (center.y - len / 2).clamped(0, 1 - len), width: len, height: len)
    }
    func inFrame(_ point: CGPoint) -> CGPoint {
        let b = box
        return CGPoint(x: (point.x - b.minX) / b.width, y: (point.y - b.minY) / b.height)
    }
}

struct VideoAttachment: Codable, Equatable, Identifiable {
    let id: UUID
    let name: String
    let start: Double
    let duration: Double
    let fileExtension: String
    var fileName: String { id.uuidString + "." + fileExtension }
    var end: Double { start + duration }
}

struct MovieProject: Equatable, Codable {
    var sourceDuration: Double
    var attachments: [VideoAttachment]?
    var clips: [Clip]
    var zooms: [ZoomCue] = []
    var overlays: [VideoOverlay] = []
    var cursor = CursorStyle()
    var frame = FrameStyle()
    var audioLevels: [Double] = []
    var addedAudio: [SoundClip]?
    var motionBlur: Double = 0.18
    var crop = CGRect(x: 0, y: 0, width: 1, height: 1)

    init(duration: Double, pointer: PointerTrack = PointerTrack(), options: RecordingOptions? = nil) {
        sourceDuration = duration
        clips = [Clip(start: 0, end: duration)]
        cursor.show = options?.cursor ?? true
        cursor.clicks = options?.clicks ?? true
        if options?.zoom == true { zooms = ZoomCue.smart(clicks: pointer.clicks, duration: duration) }
    }

    var duration: Double { clips.reduce(0) { $0 + $1.duration } }
    var firstDuration: Double { attachments?.first?.start ?? sourceDuration }
    var placedImages: Set<UUID> { Set(overlays.compactMap(\.imageID)) }
    var mediaFiles: [String] {
        let videos = (attachments ?? []).map(\.fileName)
        return videos + uniqueSounds.map(\.fileName) + placedImages.map { "Layer-" + $0.uuidString + ".png" }
    }

    func input(at time: Double) -> VideoAttachment? {
        attachments?.last { $0.start <= time }
    }

    func bounds(at time: Double) -> ClosedRange<Double> {
        if let file = input(at: time) { return file.start...file.end }
        return 0...max(0, firstDuration)
    }

    var valid: Bool {
        guard sourceDuration.isFinite, firstDuration.isFinite, firstDuration > 0, !clips.isEmpty else { return false }
        var previous = firstDuration
        for extra in attachments ?? [] {
            guard extra.start == previous, extra.duration.isFinite, extra.duration > 0, !extra.fileExtension.isEmpty,
                  extra.fileExtension.allSatisfy({ $0.isLetter || $0.isNumber }) else { return false }
            previous = extra.end
        }
        guard previous == sourceDuration, hasValidSounds, frame.valid, (0...1).contains(motionBlur),
              audioLevels.allSatisfy({ (0...2).contains($0) }),
              (0.1...6).contains(cursor.scale), (0.1...5).contains(cursor.clickSize),
              (0...1).contains(cursor.smoothing), Set(clips.map(\.id)).count == clips.count,
              Set(zooms.map(\.id)).count == zooms.count, Set(overlays.map(\.id)).count == overlays.count,
              zooms.allSatisfy({ $0.start >= 0 && $0.end > $0.start && $0.end <= sourceDuration + 0.001 &&
                  (1...5).contains($0.factor) && (0...10).contains($0.ease) && $0.center.isNormalized }),
              overlays.allSatisfy({ $0.start >= 0 && $0.end > $0.start && $0.end <= sourceDuration + 0.001 &&
                  ($0.kind == .image) == ($0.imageID != nil) && (0...1).contains($0.opacity ?? 1) &&
                  (0.000001...1).contains($0.width) && (0.000001...1).contains($0.height) &&
                  (0.1...20).contains($0.font) && $0.center.isNormalized }) else { return false }
        return clips.allSatisfy {
            $0.start >= 0 && $0.end <= bounds(at: $0.start).upperBound + 0.00001 && $0.end > $0.start &&
            (0.1...8).contains($0.rate) && (0...2).contains($0.volume) && ($0.fades?.valid ?? true)
        } && crop.width >= 0.05 && crop.height >= 0.05 && crop.minX >= 0 && crop.minY >= 0 && crop.maxX <= 1.0001 && crop.maxY <= 1.0001
    }

    mutating func append(_ file: VideoAttachment) {
        guard file.start == sourceDuration else { return }
        attachments = (attachments ?? []) + [file]
        clips.append(Clip(start: file.start, end: file.end))
        sourceDuration = file.end
    }

    mutating func resetClips() {
        clips = [Clip(start: 0, end: firstDuration)] + (attachments ?? []).map { Clip(start: $0.start, end: $0.end) }
    }

    func offset(of index: Int) -> Double { clips.prefix(index).reduce(0) { $0 + $1.duration } }

    func map(_ time: Double) -> (index: Int, source: Double) {
        var cursor = max(time, 0)
        for (index, part) in clips.enumerated() {
            if cursor < part.duration || index == clips.count - 1 {
                return (index, min(part.end, part.start + cursor * part.rate))
            }
            cursor -= part.duration
        }
        return (0, 0)
    }

    func timelineRanges(start: Double, end: Double) -> [ClosedRange<Double>] {
        var ranges: [ClosedRange<Double>] = []
        var cursor: Double = 0
        for clip in clips {
            let a = max(start, clip.start), b = min(end, clip.end)
            if b > a {
                let lo = cursor + (a - clip.start) / clip.rate
                let hi = cursor + (b - clip.start) / clip.rate
                ranges.append(lo...hi)
            }
            cursor += clip.duration
        }
        return ranges
    }

    mutating func split(at time: Double) -> UUID? {
        let (i, t) = map(time)
        guard clips.indices.contains(i), t - clips[i].start >= 0.04, clips[i].end - t >= 0.04 else { return nil }
        var right = clips[i]
        right.id = UUID()
        right.start = t
        clips[i].end = t
        right.fades?.fadeIn = 0
        clips[i].fades?.fadeOut = 0
        clips.insert(right, at: i + 1)
        return right.id
    }

    mutating func remove(_ id: UUID) {
        if clips.count > 1 { clips.removeAll { $0.id == id } }
    }

    mutating func duplicate(_ id: UUID) -> UUID? {
        guard let i = clips.firstIndex(where: { $0.id == id }) else { return nil }
        var new = clips[i]
        new.id = UUID()
        clips.insert(new, at: i + 1)
        return new.id
    }

    func viewport(at time: Double, pointer: PointerTrack) -> Viewport {
        let active = zooms.last(where: { $0.start <= time && time < $0.end && !$0.automatic })
                  ?? zooms.last(where: { $0.start <= time && time < $0.end })
        guard let cue = active else { return Viewport(zoom: 1, center: .init(x: 0.5, y: 0.5)) }
        let t = cue.amount(at: time)
        let target = cue.followsPointer ? pointer.position(time, smoothing: 1)?.point ?? cue.center : cue.center
        let normalized = CGPoint(x: (target.x - crop.minX) / crop.width, y: (target.y - crop.minY) / crop.height)
        let center = CGPoint(x: 0.5, y: 0.5)
        return Viewport(zoom: 1 + (cue.factor.clamped(1, 5) - 1) * t,
                        center: center + (normalized - center) * t)
    }

    func region(at time: Double, pointer: PointerTrack) -> CGRect {
        let b = viewport(at: time, pointer: pointer).box
        return CGRect(x: crop.minX + b.minX * crop.width, y: crop.minY + b.minY * crop.height,
                      width: b.width * crop.width, height: b.height * crop.height)
    }

    func sourceSize(_ original: CGSize) -> CGSize {
        CGSize(width: original.width * crop.width, height: original.height * crop.height)
    }
    func renderSize(_ original: CGSize, maxEdge: CGFloat) -> CGSize {
        frame.layout(sourceSize(original)).canvas.even(maximum: maxEdge)
    }
}
