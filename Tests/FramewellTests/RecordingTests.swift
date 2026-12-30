#if DEBUG || FRAMEWELL_TEST_MEDIA
import XCTest
import AppKit
@testable import Framewell

@MainActor
private final class FixtureWriter: SegmentWriter {
    weak var control: NSPanel?
    var ready: (() -> Void)?
    var change: ((TimeInterval) -> Void)?
    let output: RecordingResult
    var result: CheckedContinuation<RecordingResult, Never>?
    var running: Bool { result != nil }
    init(_ output: RecordingResult) { self.output = output }
    func run() async throws -> RecordingResult {
        await withCheckedContinuation { continuation in
            result = continuation
            ready?()
        }
    }
    func stop() {
        let handle = result
        result = nil
        handle?.resume(returning: output)
    }
}

final class RecordingTests: XCTestCase {
    private func make(_ path: URL, n: Int) async throws -> RecordingResult {
        let raw = path.appendingPathComponent("Raw\(n).mp4")
        let dest = path.appendingPathComponent("Segment\(n).mp4")
        let size = CGSize(width: 480, height: 270)
        try await Fixture.movie(raw, size: size, count: 30) { c, _ in
            c.setFillColor(n == 1 ? Ink.teal.cg : Ink.coral.cg)
            c.fill(size.rect)
        }
        try await Fixture.withAudio(raw, destination: dest, duration: 1)
        let path = PointerTrack(samples: [.init(time: 0, point: CGPoint(x: 0.3, y: 0.4)),
                                         .init(time: 0.3, point: CGPoint(x: 0.6, y: 0.4), pressed: true)])
        return RecordingResult(url: dest, pointer: path, options: RecordingOptions())
    }

    @MainActor private func wait(_ recording: RecordingSession, for phase: RecordingSession.Phase) async throws {
        let deadline = Date().addingTimeInterval(5)
        while Date() < deadline {
            if recording.phase == phase { return }
            try await Task.sleep(for: .milliseconds(15))
        }
        throw UserFailure("Recording never entered \(phase) from \(recording.phase)")
    }

    @MainActor func testPauseStopsWriterAndJoinsWhenResumed() async throws {
        let folder = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let one = FixtureWriter(try await make(folder, n: 1))
        let two = FixtureWriter(try await make(folder, n: 2))
        var n = 0
        let session = RecordingSession(screen: nil) { n += 1; return n == 1 ? one : two }
        let task = Task { try await session.run() }
        try await wait(session, for: .running)
        XCTAssertTrue(one.running)
        session.pause()
        try await wait(session, for: .paused)
        XCTAssertFalse(one.running || two.running)
        XCTAssertEqual(n, 1)
        XCTAssertEqual(session.elapsed, 1, accuracy: 0.04)
        session.resume()
        try await wait(session, for: .running)
        XCTAssertTrue(two.running)
        session.stop()
        let result = try await task.value
        XCTAssertEqual(session.phase, .finished)
        XCTAssertFalse(one.running || two.running)
        XCTAssertEqual(result.pointer.clicks.count, 2)
        XCTAssertEqual(result.pointer.clicks.last?.time ?? 0, 1.3, accuracy: 0.04)
        let file = try await VideoAsset.open(result.url)
        XCTAssertEqual(file.duration, 2, accuracy: 0.04)
        XCTAssertEqual(file.audio.count, 1)
        XCTAssertFalse(FileManager.default.fileExists(atPath: one.output.url.path))
    }

    @MainActor func testStopWhilePausedDoesNotStartANewStream() async throws {
        let folder = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let writer = FixtureWriter(try await make(folder, n: 1))
        var count = 0
        let session = RecordingSession(screen: nil) { count += 1; return writer }
        let task = Task { try await session.run() }
        try await wait(session, for: .running)
        session.pause()
        try await wait(session, for: .paused)
        session.stop()
        let result = try await task.value
        XCTAssertEqual(result.url, writer.output.url)
        XCTAssertEqual(count, 1)
    }
}
#endif
#if DEBUG || FRAMEWELL_TEST_MEDIA
extension RecordingTests {
    func testRecoveryHonorsExpiryAndRestoresCursorSidecar() async throws {
        let root = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let files = LibraryFiles(root: root.appending(path: "Library", directoryHint: .isDirectory))
        let cache = RecordingCache(files: files)
        try FileManager.default.createDirectory(at: cache.folder, withIntermediateDirectories: true)
        var item = try await make(root, n: 1)
        let url = cache.folder.appendingPathComponent(UUID().uuidString).appendingPathExtension("mp4")
        try FileManager.default.moveItem(at: item.url, to: url)
        item.url = url
        try cache.stage(item)
        let expired = cache.folder.appendingPathComponent(UUID().uuidString).appendingPathExtension("mp4")
        try FileManager.default.copyItem(at: url, to: expired)
        try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(-8 * 86400)], ofItemAtPath: expired.path)
        let result = await cache.recover(days: 7, existing: [])
        let capture = try XCTUnwrap(result.saved.first)
        XCTAssertEqual(result.saved.count, 1)
        XCTAssertEqual(result.unreadable, 0)
        XCTAssertEqual(try JSONDecoder().decode(PointerTrack.self, from: Data(contentsOf: files.pointer(capture))), item.pointer)
        XCTAssertEqual(files.recordingOptions(capture), item.options)
        XCTAssertFalse(FileManager.default.fileExists(atPath: expired.path))
        XCTAssertEqual(try files.read(), [capture])
        try FileManager.default.copyItem(at: files.source(capture), to: url)
        let again = await cache.recover(days: 7, existing: [capture.id])
        XCTAssertTrue(again.saved.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
    }
}
#endif
