#if DEBUG || FRAMEWELL_TEST_MEDIA
import XCTest
import AVFoundation
@testable import Framewell

final class MultiSourceTests: XCTestCase {
    private func movie(at url: URL, size: CGSize, color: Ink) async throws {
        try await Fixture.movie(url, size: size, count: 30) { ctx, t in
            ctx.setFillColor(color.cg)
            ctx.fill(size.rect)
            ctx.setFillColor(Ink.white.cg)
            ctx.fill(CGRect(x: t * size.width, y: 4, width: 6, height: 12))
        }
    }
    func testMixedAspectTimelineRestoresAndExports() async throws {
        let folder = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let mainURL = folder.appendingPathComponent("Main.mp4")
        let extraURL = folder.appendingPathComponent("Tall.mp4")
        let dest = folder.appendingPathComponent("Both.mp4")
        let mainSize = CGSize(width: 640, height: 360)
        try await movie(at: mainURL, size: mainSize, color: Ink(0xE72218))
        try await movie(at: extraURL, size: .init(width: 180, height: 320), color: Ink(0x1739E9))
        let extra = VideoAttachment(id: UUID(), name: "Tall", start: 1, duration: 1, fileExtension: "mp4")
        try await Fixture.withAudio(extraURL, destination: folder.appendingPathComponent(extra.fileName), duration: 1)
        var project = MovieProject(duration: 1)
        project.append(extra)
        XCTAssertTrue(project.valid)
        XCTAssertEqual(project.bounds(at: 1), 1...2)
        project.clips.swapAt(0, 1)
        project.clips[0].start = 1.15
        project.clips[0].end = 1.85
        project.clips[1].rate = 2
        let restored = try JSONDecoder().decode(MovieProject.self, from: JSONEncoder().encode(project))
        var source = try await VideoAsset.open(mainURL)
        try await source.restoreInputs(restored, folder: folder)
        XCTAssertEqual(source.audioCount(for: restored), 1)
        let pipeline = try await MoviePipeline.make(source: source, project: restored, pointer: PointerTrack(), edge: 640, fps: 30)
        try await pipeline.export(to: dest, options: VideoExportOptions()) { _ in }
        let published = try await VideoAsset.open(dest)
        XCTAssertEqual(published.duration, 1.2, accuracy: 0.04)
        XCTAssertEqual(published.audio.count, 1)
        let gen = AVAssetImageGenerator(asset: published.asset)
        gen.requestedTimeToleranceBefore = .zero
        gen.requestedTimeToleranceAfter = .zero
        let first = try await gen.image(at: .framewell(0.2)).image
        let second = try await gen.image(at: .framewell(1.0)).image
        XCTAssertEqual(first.size, mainSize)
        XCTAssertGreaterThan(try ArtworkTests().pixel(first, x: 320, y: 180)[2], 170)
        XCTAssertLessThan(try ArtworkTests().pixel(first, x: 22, y: 180)[2], 30)
        XCTAssertGreaterThan(try ArtworkTests().pixel(second, x: 320, y: 180)[0], 180)
        project.resetClips()
        XCTAssertEqual(project.duration, 2)
        project.clips[0].end = 1.2
        XCTAssertFalse(project.valid)
    }

    func testCancelPreservesDestination() async throws {
        let folder = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("In.mp4")
        let out = folder.appendingPathComponent("Saved.gif")
        try await movie(at: url, size: .init(width: 300, height: 300), color: .white)
        let source = try await VideoAsset.open(url)
        let pipeline = try await MoviePipeline.make(source: source, project: MovieProject(duration: source.duration), pointer: PointerTrack(), edge: 300, fps: 12)
        let original = Data("Preserve me".utf8)
        try original.write(to: out)
        let job = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            try await pipeline.export(to: out, options: VideoExportOptions(format: .gif)) { _ in }
        }
        do { try await job.value; XCTFail("Canceled export should fail") } catch is CancellationError { }
        XCTAssertEqual(try Data(contentsOf: out), original)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path).count, 2)
    }
}
#endif
