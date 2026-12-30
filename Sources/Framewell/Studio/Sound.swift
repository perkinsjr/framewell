import AVFoundation
import UniformTypeIdentifiers

struct Fades: Codable, Equatable {
    var fadeIn = 0.0
    var fadeOut = 0.0

    func fitted(to length: Double) -> Fades {
        let total = fadeIn + fadeOut
        let fraction = total > 0 ? min(1, max(0, length) / total) : 1
        return Fades(fadeIn: fadeIn * fraction, fadeOut: fadeOut * fraction)
    }

    func amount(at time: Double, duration: Double) -> Double {
        let fit = fitted(to: duration)
        let start = fit.fadeIn > 0 ? time / fit.fadeIn : 1
        let end = fit.fadeOut > 0 ? (duration - time) / fit.fadeOut : 1
        return min(start, end).clamped(0, 1)
    }
    var valid: Bool { (0...60).contains(fadeIn) && (0...60).contains(fadeOut) }

    func apply(to mix: AVMutableAudioMixInputParameters, level: Float, at start: CMTime, length: CMTime) {
        let fit = fitted(to: length.seconds)
        let up = min(.framewell(fit.fadeIn), length)
        let down = min(.framewell(fit.fadeOut), length - up)
        if up > .zero {
            mix.setVolumeRamp(fromStartVolume: 0, toEndVolume: level, timeRange: .init(start: start, duration: up))
        } else { mix.setVolume(level, at: start) }
        if down > .zero {
            mix.setVolumeRamp(fromStartVolume: level, toEndVolume: 0, timeRange: .init(start: start + length - down, duration: down))
        }
    }
}

struct SoundFile: Codable, Equatable, Identifiable {
    let id: UUID
    let name: String
    let fileExtension: String
    let duration: Double
    var fileName: String { "Sound-" + id.uuidString + "." + fileExtension }
    var valid: Bool {
        (0.01...7_776_000).contains(duration) && !fileExtension.isEmpty && fileExtension.count < 16 &&
        fileExtension.allSatisfy { $0.isLetter || $0.isNumber } && UTType(filenameExtension: fileExtension)?.conforms(to: .audio) == true
    }
}

// A sound is anchored to the edited timeline. Duplicates and splits share the
// underlying file. Shortening the video only hides audio past its new end.
struct SoundClip: Codable, Equatable, Identifiable {
    var id = UUID()
    let file: SoundFile
    var offset: Double
    var start: Double
    var end: Double
    var volume = 1.0
    var fades = Fades()
    var duration: Double { end - start }
    var valid: Bool {
        file.valid && offset >= 0 && offset.isFinite && start >= 0 && end <= file.duration &&
        end - start >= 0.00001 && (0...2).contains(volume) && fades.valid
    }

    mutating func trim(leading: Bool, by seconds: Double) {
        if leading {
            let move = seconds.clamped(-min(start, offset), max(0, duration - 0.04))
            start += move
            offset += move
        } else {
            end = (end + seconds).clamped(min(start + 0.04, file.duration), file.duration)
        }
    }
}

extension MovieProject {
    var sounds: [SoundClip] {
        get { addedAudio ?? [] }
        set { addedAudio = newValue.isEmpty ? nil : newValue }
    }
    var uniqueSounds: [SoundFile] {
        var seen = Set<UUID>()
        return sounds.compactMap { seen.insert($0.file.id).inserted ? $0.file : nil }
    }
    var hasValidSounds: Bool {
        var media: [UUID: SoundFile] = [:]
        var ids = Set<UUID>()
        for clip in sounds {
            guard clip.valid, ids.insert(clip.id).inserted else { return false }
            if let known = media[clip.file.id], known != clip.file { return false }
            media[clip.file.id] = clip.file
        }
        return true
    }
    mutating func splitSound(_ id: UUID, at time: Double) -> UUID? {
        guard let i = sounds.firstIndex(where: { $0.id == id }) else { return nil }
        var right = sounds[i]
        let delta = time - right.offset
        guard delta >= 0.04, right.duration - delta >= 0.04 else { return nil }
        right.id = UUID()
        right.start += delta
        right.offset = time
        right.fades.fadeIn = 0
        sounds[i].end = right.start
        sounds[i].fades.fadeOut = 0
        sounds.insert(right, at: i + 1)
        return right.id
    }
}

struct SoundSource {
    let asset: AVURLAsset
    let track: AVAssetTrack
    let timeRange: CMTimeRange
    var duration: Double { timeRange.duration.seconds }

    static func open(_ url: URL) async throws -> Self {
        let asset = AVURLAsset(url: url)
        guard let track = try await asset.loadTracks(withMediaType: .audio).first else { throw UserFailure("This file has no audio track.") }
        let range = try await track.load(.timeRange)
        guard range.isValid, range.duration.seconds.isFinite, range.duration.seconds >= 0.01 else { throw UserFailure("The audio has no playable samples.") }
        return SoundSource(asset: asset, track: track, timeRange: range)
    }

    // Decoding uses a bounded buffer. The waveform is an editor aid and never
    // affects the samples or the original file used by the export pipeline.
    func waveform(bins: Int = 1200) async throws -> [Float] {
        let file = try AVAudioFile(forReading: asset.url)
        let length = max(1, file.length)
        guard bins > 0, let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 16384) else { return [] }
        var result = [Float](repeating: 0, count: bins)
        let step = max(1, Int(file.processingFormat.sampleRate / 6000))
        while file.framePosition < length {
            try Task.checkCancellation()
            let base = file.framePosition
            try file.read(into: buffer)
            guard let data = buffer.floatChannelData, buffer.frameLength > 0 else { break }
            for j in stride(from: 0, to: Int(buffer.frameLength), by: step) {
                let index = min(bins - 1, Int((base + Int64(j)) * Int64(bins) / length))
                for channel in 0..<Int(buffer.format.channelCount) {
                    let sample = abs(data[channel][j])
                    if sample.isFinite { result[index] = max(sample, result[index]) }
                }
            }
        }
        let peak = max(0.0001, result.max() ?? 0)
        return result.map { sqrt($0 / peak) }
    }
}

extension VideoAsset {
    func addSoundClips(_ sounds: [SoundClip], to composition: AVMutableComposition, duration: CMTime) throws -> [AVMutableAudioMixInputParameters] {
        var mixes = [AVMutableAudioMixInputParameters]()
        for clip in sounds where clip.offset < duration.seconds && clip.volume > 0 {
            try Task.checkCancellation()
            guard let source = soundFiles[clip.file.id],
                  let output = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) else {
                throw UserFailure("An audio clip is unavailable.")
            }
            let start = CMTime.framewell(clip.offset)
            let sourceStart = source.timeRange.start + .framewell(clip.start)
            let length = min(.framewell(clip.duration), duration - start, source.timeRange.end - sourceStart)
            guard length > .zero else { composition.removeTrack(output); continue }
            try output.insertTimeRange(.init(start: sourceStart, duration: length), of: source.track, at: start)
            let mix = AVMutableAudioMixInputParameters(track: output)
            // Prime the silent lead-in, including the decode block that straddles
            // the insertion point. Otherwise that block starts at unity gain.
            if start > .zero { mix.setVolume(clip.fades.fadeIn > 0 ? 0 : Float(clip.volume), at: .zero) }
            clip.fades.apply(to: mix, level: Float(clip.volume), at: start, length: length)
            mixes.append(mix)
        }
        return mixes
    }
}
