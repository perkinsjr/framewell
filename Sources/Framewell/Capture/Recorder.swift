import AppKit
import ScreenCaptureKit
import AVFoundation
import SwiftUI

struct RecordingResult {
    var url: URL
    var pointer: PointerTrack
    var options: RecordingOptions
}

@MainActor
final class Recorder: NSObject, SegmentWriter, SCStreamDelegate, SCRecordingOutputDelegate {
    enum Phase { case starting, running, stopping, finished }
    private(set) var phase = Phase.starting
    private(set) var elapsed: TimeInterval = 0
    private let target: CaptureSource
    private let options: RecordingOptions
    let url: URL
    private var stream: SCStream?
    private var output: SCRecordingOutput?
    private var frame: CGRect
    weak var control: NSPanel?
    private var monitor: Any?
    private var timer: Timer?
    private var origin: TimeInterval?
    private var lastUpdate: TimeInterval = -1
    private var pointer = PointerTrack()
    private var finish: ((Result<RecordingResult, Error>) -> Void)?
    private var timeout: Task<Void, Never>?
    var ready: (() -> Void)?
    var change: ((TimeInterval) -> Void)?
    private var stopRequested = false

    init(target: CaptureSource, options: RecordingOptions, directory: URL) throws {
        self.target = target
        self.options = options
        frame = target.desktopRect
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        url = directory.appendingPathComponent(UUID().uuidString).appendingPathExtension("mp4")
        super.init()
    }

    func run() async throws -> RecordingResult {
        if options.mic {
            guard await AVCaptureDevice.requestAccess(for: .audio) else {
                throw UserFailure("Microphone access is off. Enable it in System Settings → Privacy & Security → Microphone, or turn off the microphone for this recording.")
            }
        }
        if stopRequested { throw CancellationError() }
        let config = SCStreamConfiguration()
        let original = target.size
        let maxEdge = min(CGFloat(options.maxSize), 4096)
        let scale = min(1, maxEdge / original.longest, 9_216_000.0.squareRoot() / sqrt(original.width * original.height))
        let dimensions = (original * scale).even(maximum: maxEdge)
        guard dimensions.width >= 16, dimensions.height >= 16 else { throw UserFailure("Select a recording area of at least 16 × 16 pixels.") }
        target.configure(config, cursor: !options.trackPointer && options.cursor, size: dimensions)
        config.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(options.fps))
        config.queueDepth = 5
        config.capturesAudio = options.macAudio
        config.captureMicrophone = options.mic
        config.excludesCurrentProcessAudio = true
        config.shouldBeOpaque = true
        config.sampleRate = 48000
        config.channelCount = 2
        let settings = SCRecordingOutputConfiguration()
        settings.outputURL = url
        settings.outputFileType = .mp4
        settings.videoCodecType = .h264
        if #available(macOS 27.0, *) { settings.mixesAudioWithMicrophone = false }
        let writer = SCRecordingOutput(configuration: settings, delegate: self)
        let stream = SCStream(filter: target.filter, configuration: config, delegate: self)
        try stream.addRecordingOutput(writer)
        self.output = writer
        self.stream = stream
        return try await withCheckedThrowingContinuation { continuation in
            finish = { continuation.resume(with: $0) }
            Task {
                do {
                    try await stream.startCapture()
                    if stopRequested { stop() }
                } catch { complete(.failure(error)) }
            }
            timeout = Task { [weak self] in
                try? await Task.sleep(for: .seconds(15))
                guard !Task.isCancelled, let self, self.phase == .starting else { return }
                self.complete(.failure(UserFailure("The recording didn't start. Check screen recording permission and try again.")))
            }
        }
    }

    func stop() {
        if phase == .starting { stopRequested = true; return }
        guard phase == .running, let stream else { return }
        phase = .stopping
        stopTracking()
        Task {
            do { try await stream.stopCapture() }
            catch {
                if phase != .finished { complete(.failure(error)) }
            }
        }
        timeout = Task { [weak self] in
            try? await Task.sleep(for: .seconds(30))
            guard !Task.isCancelled, let self, self.phase == .stopping else { return }
            self.complete(.failure(UserFailure("The recording did not finish writing. Any recoverable video remains in the Framewell recording folder.")))
        }
    }

    private func started(_ time: TimeInterval) {
        guard phase == .starting else { return }
        timeout?.cancel()
        phase = .running
        ready?()
        origin = time
        if options.trackPointer {
            // Mouse buttons only. Never observe key events from other apps.
            monitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown, .leftMouseUp, .rightMouseUp, .otherMouseUp]) { [weak self] event in
                self?.sample(forced: [.leftMouseDown, .rightMouseDown, .otherMouseDown].contains(event.type))
            }
        }
        let timer = Timer(timeInterval: options.trackPointer ? 1.0 / 60.0 : 0.25, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.sample() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        sample()
        if stopRequested { stop() }
    }

    private func sample(forced: Bool? = nil) {
        guard let origin, phase == .running else { return }
        let t = max(0, ProcessInfo.processInfo.systemUptime - origin)
        if floor(t) != floor(elapsed) {
            elapsed = t
            change?(t)
        }
        guard options.trackPointer else { return }
        if let window = target.window, t - lastUpdate >= 0.1 {
            lastUpdate = t
            if let dictionaries = CGWindowListCopyWindowInfo([.optionIncludingWindow], window.windowID) as? [[String: Any]],
               let box = dictionaries.first?[kCGWindowBounds as String] as? NSDictionary,
               let r = CGRect(dictionaryRepresentation: box) { frame = r }
        }
        let cursor = NSEvent.mouseLocation
        let p = CGPoint(x: cursor.x, y: NSScreen.mainHeight - cursor.y)
        let visible = frame.contains(p) && !(control?.frame.contains(cursor) ?? false)
        let now = PointerSample(time: t, point: visible ? p.normalized(in: frame) : .zero,
                                visible: visible, pressed: visible && (forced ?? (NSEvent.pressedMouseButtons != 0)))
        if let last = pointer.samples.last {
            if last.point == now.point && last.visible == now.visible && last.pressed == now.pressed { return }
            if t - last.time > 0.035 {
                pointer.samples.append(PointerSample(time: t - 1.0 / 60.0, point: last.point, visible: last.visible, pressed: last.pressed))
            }
        } else if t > 0 {
            pointer.samples.append(PointerSample(time: 0, point: now.point, visible: visible, pressed: now.pressed))
        }
        pointer.samples.append(now)
    }

    private func stopTracking() {
        timer?.invalidate()
        timer = nil
        if let monitor { NSEvent.removeMonitor(monitor); self.monitor = nil }
    }

    private func complete(_ result: Result<RecordingResult, Error>) {
        guard phase != .finished else { return }
        phase = .finished
        timeout?.cancel()
        timeout = nil
        stopTracking()
        if case .failure = result, let stream { Task { try? await stream.stopCapture() } }
        output = nil
        stream = nil
        let handler = finish
        finish = nil
        handler?(result)
    }

    nonisolated func recordingOutputDidStartRecording(_ recordingOutput: SCRecordingOutput) {
        let time = ProcessInfo.processInfo.systemUptime
        Task { @MainActor in self.started(time) }
    }
    nonisolated func recordingOutput(_ recordingOutput: SCRecordingOutput, didFailWithError error: Error) {
        Task { @MainActor in self.complete(.failure(error)) }
    }
    nonisolated func recordingOutputDidFinishRecording(_ recordingOutput: SCRecordingOutput) {
        Task { @MainActor in
            self.complete(.success(RecordingResult(url: self.url, pointer: self.pointer, options: self.options)))
        }
    }
    nonisolated func stream(_ stream: SCStream, didStopWithError error: Error) {
        Task { @MainActor in
            guard self.phase != .finished else { return }
            self.stopTracking()
            // ScreenCaptureKit may finalize an interrupted file after the stream stops.
            try? await Task.sleep(for: .seconds(1))
            if self.phase != .finished { self.complete(.failure(error)) }
        }
    }
}
