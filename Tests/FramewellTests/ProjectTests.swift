import XCTest
import UniformTypeIdentifiers
@testable import Framewell

final class ProjectTests: XCTestCase {
    let folder = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    var files: LibraryFiles { LibraryFiles(root: folder.appendingPathComponent("Library", isDirectory: true)) }
    var package: ProjectFiles { ProjectFiles(library: files) }
    var destination: URL { folder.appendingPathComponent("Sample.framewell", isDirectory: true) }

    override func setUpWithError() throws {
        try files.prepare()
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: folder)
    }

    @MainActor func testEditableLayersAfterHistoryExpiry() async throws {
        let input = try ArtworkTests().sample()
        let item = try files.saveImage(input, kind: .window, title: "Window", date: Date().addingTimeInterval(-8 * 86_400)).0
        let id = UUID()
        try Bitmap.encode(input).write(to: files.placedImage(id, in: item))
        let layer = Mark(tool: .image, start: CGPoint(x: 12, y: 10), end: CGPoint(x: 102, y: 70),
                         placed: PlacedImage(id: id, pixels: input))
        var doc = Artwork()
        doc.marks = [layer, layer]
        doc.marks[1].id = UUID()
        try package.save(item, snapshot: .artwork(doc), at: destination)
        doc.marks.append(Mark(tool: .redact, start: CGPoint(x: 5, y: 5), end: CGPoint(x: 100, y: 80)))
        doc.style.set(.lagoon)
        try package.save(item, snapshot: .artwork(doc), at: destination)
        let library = Library(files)
        try library.load(days: 7)
        XCTAssertTrue(library.items.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: files.folder(item).path))
        let opened = try await package.open(destination)
        XCTAssertNotEqual(opened.id, item.id)
        XCTAssertEqual(opened.kind, .window)
        XCTAssertEqual(opened.title, "Window")
        let restored = try files.artwork(for: opened)
        XCTAssertEqual(restored, doc)
        XCTAssertEqual(restored.marks.first?.placed?.pixels?.size, input.size)
        XCTAssertEqual(try Bitmap.encode(restored.render(Bitmap.load(files.source(opened)))), try Bitmap.encode(doc.render(input)))
        try files.saveEdits(Artwork(), for: opened)
        let second = try await package.open(destination)
        XCTAssertEqual(try files.artwork(for: second), doc)
    }

    func testProtectsUnrelatedDestinationsAndIgnoresUnreferencedFiles() async throws {
        let item = try files.saveImage(ArtworkTests().sample(), kind: .area).0
        let fm = FileManager.default
        try fm.createDirectory(at: destination, withIntermediateDirectories: false)
        let keep = destination.appendingPathComponent("Unrelated.txt")
        try Data("preserve".utf8).write(to: keep)
        XCTAssertThrowsError(try package.save(item, snapshot: .artwork(Artwork()), at: destination))
        XCTAssertEqual(try String(contentsOf: keep, encoding: .utf8), "preserve")
        XCTAssertThrowsError(try package.save(item, snapshot: .artwork(Artwork()), at: files.root.appendingPathComponent("Inside.framewell")))
        let safe = folder.appendingPathComponent("Safe.framewell")
        try Data("private".utf8).write(to: files.placedImage(UUID(), in: item))
        try package.save(item, snapshot: .artwork(Artwork()), at: safe)
        XCTAssertEqual(Set(try fm.contentsOfDirectory(atPath: safe.path)), Set(["Project.json", "Edits.json", "Source.png"]))
        let source = safe.appendingPathComponent("Source.png")
        try fm.removeItem(at: source)
        try fm.createSymbolicLink(at: source, withDestinationURL: files.source(item))
        do {
            _ = try await package.open(safe)
            XCTFail("A symlink is not a project asset")
        } catch {}
        XCTAssertEqual(try files.read().map(\.id), [item.id])
    }

    func testMissingLayerDoesNotLeaveAHistoryEntry() async throws {
        let input = try ArtworkTests().sample()
        let item = try files.saveImage(input, kind: .image).0
        let id = UUID()
        let layerURL = files.placedImage(id, in: item)
        try Bitmap.encode(input).write(to: layerURL)
        var doc = Artwork()
        doc.marks = [Mark(tool: .image, start: .zero, end: .init(x: 120, y: 80), placed: .init(id: id, pixels: input))]
        try package.save(item, snapshot: .artwork(doc), at: destination)
        try FileManager.default.removeItem(at: destination.appendingPathComponent(layerURL.lastPathComponent))
        do {
            _ = try await package.open(destination)
            XCTFail("A missing layer must not be silently dropped")
        } catch {}
        XCTAssertEqual(try files.read().map(\.id), [item.id])
    }

    func testMissingEditsCannotOpenAsAnUnredactedOriginal() async throws {
        let item = try files.saveImage(ArtworkTests().sample(), kind: .area).0
        var doc = Artwork()
        doc.marks.append(Mark(tool: .redact, start: .zero, end: CGPoint(x: 100, y: 50)))
        try package.save(item, snapshot: .artwork(doc), at: destination)
        try FileManager.default.removeItem(at: destination.appendingPathComponent("Edits.json"))
        do {
            _ = try await package.open(destination)
            XCTFail("Missing redactions must not be silently discarded")
        } catch {}
        XCTAssertEqual(try files.read().map(\.id), [item.id])
    }

    #if DEBUG || FRAMEWELL_TEST_MEDIA
    func testMediaZoomCursorAudioAndClipsRoundTrip() async throws {
        let raw = folder.appendingPathComponent("Raw.mp4")
        let original = folder.appendingPathComponent("Input.mp4")
        let size = CGSize(width: 320, height: 180)
        try await Fixture.movie(raw, size: size, count: 45) { context, _ in
            context.setFillColor(Ink.coral.cg)
            context.fill(size.rect)
        }
        try await Fixture.withAudio(raw, destination: original, duration: 1.5)
        let track = PointerTrack(samples: [
            PointerSample(time: 0.1, point: CGPoint(x: 0.1, y: 0.6)),
            PointerSample(time: 0.5, point: CGPoint(x: 0.4, y: 0.3), pressed: true)
        ])
        var options = RecordingOptions()
        options.macAudio = true
        let item = try await files.saveMovie(original, pointerData: JSONEncoder().encode(track), options: options)
        var timeline = MovieProject(duration: 1.5, pointer: track, options: options)
        let additional = VideoAttachment(id: UUID(), name: "Extra", start: 1.5, duration: 1.5, fileExtension: "mp4")
        try FileManager.default.copyItem(at: raw, to: files.folder(item).appendingPathComponent(additional.fileName))
        timeline.append(additional)
        timeline.cursor.halo = true
        timeline.clips[1].rate = 1.6
        timeline.overlays.append(VideoOverlay(kind: .title, start: 0.5, end: 2.0))
        try package.save(item, snapshot: .movie(timeline), at: destination)
        for file in [original, raw] { try FileManager.default.removeItem(at: file) }
        try files.remove(item)
        let copy = try await package.open(destination)
        let restored = try XCTUnwrap(files.loadEdits(MovieProject.self, for: copy))
        XCTAssertEqual(restored, timeline)
        XCTAssertTrue(restored.cursor.halo)
        XCTAssertEqual(restored.zooms.count, 1)
        XCTAssertEqual(files.recordingOptions(copy), options)
        XCTAssertEqual(try JSONDecoder().decode(PointerTrack.self, from: Data(contentsOf: files.pointer(copy))), track)
        var video = try await VideoAsset.open(files.source(copy))
        try await video.restoreInputs(restored, folder: files.folder(copy))
        XCTAssertEqual(video.audio.count, 1)
        XCTAssertEqual(video.inputs[additional.id]?.size, size)
        let pipeline = try await MoviePipeline.make(source: video, project: restored, pointer: track, edge: 640, fps: 30)
        XCTAssertEqual(pipeline.duration, 1.5 + 1.5 / 1.6, accuracy: 0.01)
    }
    #endif
}
