import SwiftUI
import AVFoundation

@MainActor
protocol SegmentWriter: AnyObject {
    var control: NSPanel? { get set }
    var ready: (() -> Void)? { get set }
    var change: ((TimeInterval) -> Void)? { get set }
    func run() async throws -> RecordingResult
    func stop()
}

// Stop the entire capture stream when pausing. No audio, frames or pointer
// samples are collected until a new stream starts on resume.
@MainActor
final class RecordingSession: ObservableObject {
    enum Phase { case starting, running, pausing, paused, finishing, finished }
    @Published private(set) var phase = Phase.starting
    @Published private(set) var elapsed: TimeInterval = 0
    private let make: () throws -> SegmentWriter
    private let screen: NSScreen?
    private var control: NSPanel?
    private var writer: SegmentWriter?
    private var resumePoint: CheckedContinuation<Void, Never>?
    private var stopping = false
    var change: ((TimeInterval) -> Void)?

    init(screen: NSScreen?, make: @escaping () throws -> SegmentWriter) {
        self.screen = screen
        self.make = make
    }

    func run() async throws -> RecordingResult {
        if let visible = screen?.visibleFrame {
            let size = RecordingBar.size
            let rect = CGRect(x: visible.midX - size.width / 2, y: visible.maxY - size.height - 10, width: size.width, height: size.height)
            control = floatingPanel(view: RecordingHUD(session: self), frame: rect, level: .statusBar, movable: true)
        }
        defer {
            control?.orderOut(nil)
            control = nil
            phase = .finished
            writer = nil
        }
        var parts = [RecordingResult]()
        var recorded: TimeInterval = 0
        repeat {
            let next = try make()
            writer = next
            phase = .starting
            next.control = control
            next.ready = { [weak self] in
                guard let self, !self.stopping else { return }
                self.phase = .running
                self.change?(self.elapsed)
            }
            next.change = { [weak self, recorded] t in
                self?.elapsed = recorded + t
                self?.change?(recorded + t)
            }
            let part = try await next.run()
            parts.append(part)
            writer = nil
            guard phase == .pausing && !stopping else { break }
            recorded += try await VideoAsset.open(part.url).duration
            if stopping { break }
            elapsed = recorded
            await withCheckedContinuation { continuation in
                resumePoint = continuation
                phase = .paused
                change?(elapsed)
            }
        } while !stopping
        phase = .finishing
        return try await RecordingJoin.combine(parts)
    }

    func pause() {
        guard phase == .running, !stopping else { return }
        phase = .pausing
        writer?.stop()
    }

    func resume() {
        guard phase == .paused && !stopping else { return }
        phase = .starting
        let waiting = resumePoint
        resumePoint = nil
        waiting?.resume()
    }

    func stop() {
        guard !stopping, phase != .finished else { return }
        stopping = true
        phase = .finishing
        let waiting = resumePoint
        resumePoint = nil
        waiting?.resume()
        writer?.stop()
    }
}

enum RecordingJoin {
    static func combine(_ parts: [RecordingResult]) async throws -> RecordingResult {
        guard let first = parts.first else { throw UserFailure("The recording is empty.") }
        if parts.count == 1 { return first }
        let composition = AVMutableComposition()
        guard let track = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) else {
            throw UserFailure("Couldn’t join the recording sections.")
        }
        var audioTracks = [AVMutableCompositionTrack]()
        var time = CMTime.zero
        var path = PointerTrack()
        for part in parts {
            let source = try await VideoAsset.open(part.url)
            let range = try await source.track.load(.timeRange)
            try track.insertTimeRange(range, of: source.track, at: time)
            for (i, input) in source.audio.enumerated() {
                if i >= audioTracks.count {
                    guard let audio = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) else {
                        throw UserFailure("Couldn’t add the recording audio.")
                    }
                    audioTracks.append(audio)
                }
                let available = CMTimeRangeGetIntersection(range, otherRange: try await input.load(.timeRange))
                if available.isValid && !available.isEmpty {
                    try audioTracks[i].insertTimeRange(available, of: input, at: time + (available.start - range.start))
                }
            }
            if !path.samples.isEmpty {
                path.samples.append(PointerSample(time: time.seconds, point: .zero, visible: false))
            }
            for sample in part.pointer.samples where sample.time < range.duration.seconds {
                path.samples.append(PointerSample(time: time.seconds + sample.time, point: sample.point, visible: sample.visible, pressed: sample.pressed))
            }
            time = time + range.duration
        }
        let url = first.url.deletingLastPathComponent().appendingPathComponent(UUID().uuidString).appendingPathExtension("mp4")
        guard let exporter = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetPassthrough) else {
            throw UserFailure("Couldn’t combine the recording. The individual files are still available on this Mac.")
        }
        do {
            try await exporter.export(to: url, as: .mp4)
            let joined = try await VideoAsset.open(url)
            guard abs(joined.duration - time.seconds) < 0.15 && joined.audio.count == audioTracks.count else {
                throw UserFailure("The recording sections didn’t join cleanly. The source files were kept.")
            }
        } catch {
            try? FileManager.default.removeItem(at: url)
            throw error
        }
        for part in parts { try? FileManager.default.removeItem(at: part.url) }
        return RecordingResult(url: url, pointer: path, options: first.options)
    }
}

struct RecordingHUD: View {
    @ObservedObject var session: RecordingSession
    var body: some View {
        RecordingBar(phase: session.phase, elapsed: session.elapsed,
                     toggle: session.phase == .paused ? session.resume : session.pause, stop: session.stop)
    }
}
