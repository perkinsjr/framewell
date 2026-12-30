import AVFoundation
import AppKit
import ImageIO
import UniformTypeIdentifiers

extension CMTime {
    static func framewell(_ seconds: Double) -> CMTime { CMTime(seconds: max(0, seconds), preferredTimescale: 60_000) }
}

enum MovieFormat: String, CaseIterable {
    case mp4 = "MP4", gif = "GIF"
    var fileType: UTType { self == .mp4 ? .mpeg4Movie : .gif }
}

struct VideoExportOptions: Equatable {
    var format: MovieFormat = .mp4
    var maximum = 3840
    var fps = 30
    var gifFPS = 12
    var gifSize = 960
    var edge: CGFloat { CGFloat(format == .mp4 ? maximum : gifSize) }
    var rate: Int { format == .mp4 ? fps : gifFPS }
}

struct VideoAsset {
    let asset: AVURLAsset
    let track: AVAssetTrack
    let transform: CGAffineTransform
    let size: CGSize
    let duration: Double
    let fps: Float
    let audio: [AVAssetTrack]
    var inputs: [UUID: VideoAsset] = [:]
    var soundFiles: [UUID: SoundSource] = [:]
    var overlayImages: [UUID: CGImage] = [:]

    func audioCount(for project: MovieProject) -> Int {
        (project.attachments ?? []).reduce(audio.count) { max($0, inputs[$1.id]?.audio.count ?? 0) }
    }

    mutating func restoreInputs(_ project: MovieProject, folder: URL) async throws {
        guard project.valid, abs(duration - project.firstDuration) < 0.05 else { throw UserFailure("The source and timeline have different durations.") }
        for info in project.attachments ?? [] {
            let video = try await Self.open(folder.appendingPathComponent(info.fileName))
            guard abs(video.duration - info.duration) < 0.05 else { throw UserFailure("A video in this project has changed.") }
            inputs[info.id] = video
        }
        for info in project.uniqueSounds {
            let file = try await SoundSource.open(folder.appendingPathComponent(info.fileName))
            guard abs(file.duration - info.duration) < 0.05 else { throw UserFailure("An audio file in this project has changed.") }
            soundFiles[info.id] = file
        }
        for id in project.placedImages {
            overlayImages[id] = try Bitmap.load(folder.appendingPathComponent("Layer-\(id.uuidString).png"))
        }
    }

    static func open(_ url: URL) async throws -> VideoAsset {
        let asset = AVURLAsset(url: url)
        guard let video = try await asset.loadTracks(withMediaType: .video).first else { throw UserFailure("This file has no video track.") }
        let (natural, transform, fps, range) = try await video.load(.naturalSize, .preferredTransform, .nominalFrameRate, .timeRange)
        let duration = min(try await asset.load(.duration).seconds, range.end.seconds)
        guard duration.isFinite, duration > 0, natural.width > 0, natural.height > 0 else { throw UserFailure("The video has an invalid size or duration.") }
        let size = natural.rect.applying(transform).standardized.size
        return VideoAsset(asset: asset, track: video, transform: transform, size: size, duration: duration, fps: fps,
                          audio: try await asset.loadTracks(withMediaType: .audio))
    }

    func thumbnails(count: Int, maxSize: CGFloat = 200) async throws -> [CGImage] {
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: maxSize, height: maxSize)
        generator.requestedTimeToleranceBefore = .framewell(0.4)
        generator.requestedTimeToleranceAfter = .framewell(0.4)
        var result: [CGImage] = []
        for i in 0..<count {
            try Task.checkCancellation()
            let t = (Double(i) + 0.25) * duration / Double(count)
            if let image = try? await generator.image(at: .framewell(t)).image { result.append(image) }
            else if let last = result.last { result.append(last) }
        }
        return result
    }
}

struct MoviePipeline {
    let composition: AVComposition
    let video: AVVideoComposition
    let mix: AVAudioMix?
    let duration: Double
    let size: CGSize

    static func make(source: VideoAsset, project: MovieProject, pointer: PointerTrack, edge: CGFloat, fps: Int, sound: Bool = true) async throws -> MoviePipeline {
        guard project.valid else { throw UserFailure("The timeline contains an invalid clip.") }
        let composition = AVMutableComposition()
        guard let video = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) else {
            throw UserFailure("Couldn’t create the video track.")
        }
        var audio: [(index: Int, output: AVMutableCompositionTrack, level: Float, mix: AVMutableAudioMixInputParameters)] = []
        if sound {
            for i in 0..<source.audioCount(for: project) {
                let volume = project.audioLevels.indices.contains(i) ? project.audioLevels[i] : 1
                guard volume > 0, let output = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) else { continue }
                let data = AVMutableAudioMixInputParameters(track: output)
                data.audioTimePitchAlgorithm = .timeDomain
                audio.append((i, output, Float(volume), data))
            }
        }
        var at = CMTime.zero
        var startedAudio = Set<Int>()
        for clip in project.clips {
            try Task.checkCancellation()
            let media: VideoAsset
            let origin: Double
            if let info = project.input(at: clip.start) {
                guard let part = source.inputs[info.id] else { throw UserFailure("An added clip is unavailable.") }
                media = part
                origin = info.start
            } else {
                media = source
                origin = 0
            }
            let request = CMTimeRange(start: .framewell(clip.start - origin), end: .framewell(clip.end - origin))
            let length = CMTime.framewell(clip.duration)
            try video.insertTimeRange(request, of: media.track, at: at)
            if request.duration != length { video.scaleTimeRange(.init(start: at, duration: request.duration), toDuration: length) }
            for track in audio where media.audio.indices.contains(track.index) {
                let input = media.audio[track.index]
                let range = CMTimeRangeGetIntersection(request, otherRange: try await input.load(.timeRange))
                if range.isValid && !range.isEmpty {
                    let offset = CMTimeMultiplyByFloat64(range.start - request.start, multiplier: 1 / clip.rate)
                    let start = at + offset
                    try track.output.insertTimeRange(range, of: input, at: start)
                    if clip.rate != 1 {
                        track.output.scaleTimeRange(.init(start: start, duration: range.duration), toDuration: .framewell(range.duration.seconds / clip.rate))
                    }
                    let level = Float(clip.volume) * track.level
                    if startedAudio.insert(track.index).inserted, start > .zero {
                        track.mix.setVolume((clip.fades?.fadeIn ?? 0) > 0 ? 0 : level, at: .zero)
                    }
                    (clip.fades ?? Fades()).apply(to: track.mix, level: level, at: start,
                                                  length: .framewell(range.duration.seconds / clip.rate))
                }
            }
            at = at + length
        }
        let size = project.renderSize(source.size, maxEdge: edge)
        guard project.placedImages.isSubset(of: source.overlayImages.keys) else { throw UserFailure("An image in this project is unavailable.") }
        let renderer = MovieRenderer(project: project, pointer: pointer, originalSize: source.size, transform: source.transform,
                                     output: size, extraTransforms: source.inputs.mapValues(\.transform), overlayImages: source.overlayImages)
        let instruction = MovieInstruction(duration: at, trackID: video.trackID, renderer: renderer)
        let timing = CMTime(value: 1, timescale: CMTimeScale(fps))
        let result: AVVideoComposition
        if #available(macOS 26.0, *) {
            result = AVVideoComposition(configuration: .init(customVideoCompositorClass: MovieCompositor.self,
                                                               frameDuration: timing, instructions: [instruction], renderSize: size))
        } else {
            let legacy = AVMutableVideoComposition()
            legacy.customVideoCompositorClass = MovieCompositor.self
            legacy.frameDuration = timing
            legacy.renderSize = size
            legacy.instructions = [instruction]
            result = legacy
        }
        let extra = sound ? try source.addSoundClips(project.sounds, to: composition, duration: at) : []
        let mix: AVMutableAudioMix? = audio.isEmpty && extra.isEmpty ? nil : AVMutableAudioMix()
        mix?.inputParameters = audio.map(\.mix) + extra
        return MoviePipeline(composition: composition, video: result, mix: mix, duration: at.seconds, size: size)
    }

    func playerItem() -> AVPlayerItem {
        let item = AVPlayerItem(asset: composition)
        item.videoComposition = video
        item.audioMix = mix
        item.audioTimePitchAlgorithm = .timeDomain
        return item
    }

    func still(at time: Double) async throws -> CGImage {
        let generator = generator()
        return try await generator.image(at: .framewell(min(max(0, duration - 0.04), time))).image
    }

    private func generator() -> AVAssetImageGenerator {
        let gen = AVAssetImageGenerator(asset: composition)
        gen.videoComposition = video
        gen.requestedTimeToleranceBefore = .zero
        gen.requestedTimeToleranceAfter = .zero
        return gen
    }

    func export(to url: URL, options: VideoExportOptions, progress: @escaping @Sendable (Double) -> Void) async throws {
        let target = url.deletingLastPathComponent().appendingPathComponent(".framewell-\(UUID().uuidString)").appendingPathExtension(url.pathExtension)
        defer { try? FileManager.default.removeItem(at: target) }
        try Task.checkCancellation()
        if options.format == .mp4 {
            guard let session = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetHighestQuality) else { throw UserFailure("MP4 export isn't available for this recording.") }
            session.videoComposition = video
            session.audioMix = mix
            session.shouldOptimizeForNetworkUse = true
            session.timeRange = CMTimeRange(start: .zero, duration: .framewell(duration))
            let listener = Task {
                for await state in session.states(updateInterval: 0.12) {
                    if case .exporting(let info) = state { progress(info.fractionCompleted * 0.99) }
                }
            }
            defer { listener.cancel() }
            try await session.export(to: target, as: .mp4)
        } else {
            let count = max(1, Int(ceil(duration * Double(options.gifFPS))))
            guard let destination = CGImageDestinationCreateWithURL(target as CFURL, UTType.gif.identifier as CFString, count, nil) else {
                throw UserFailure("Couldn't create the GIF file.")
            }
            CGImageDestinationSetProperties(destination, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
            let generator = generator()
            let rate = Double(options.gifFPS)
            for i in 0..<count {
                try Task.checkCancellation()
                let time = min(Double(i) / rate, max(0, duration - 0.001))
                let image = try await generator.image(at: .framewell(time)).image
                let delay = max(0.02, (round(Double(i + 1) * 100 / rate) - round(Double(i) * 100 / rate)) / 100)
                autoreleasepool {
                    let props = [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: delay, kCGImagePropertyGIFUnclampedDelayTime: delay]]
                    CGImageDestinationAddImage(destination, image, props as CFDictionary)
                }
                progress(0.98 * Double(i + 1) / Double(count))
            }
            guard CGImageDestinationFinalize(destination) else { throw UserFailure("Couldn't finish writing the GIF.") }
        }
        try Task.checkCancellation()
        // A failed or canceled export must leave an existing destination intact.
        if FileManager.default.fileExists(atPath: url.path) {
            _ = try FileManager.default.replaceItemAt(url, withItemAt: target)
        } else { try FileManager.default.moveItem(at: target, to: url) }
        progress(1)
    }
}
