import XCTest
import AVFoundation
import ImageIO
@testable import Framewell

#if DEBUG || FRAMEWELL_TEST_MEDIA
final class MovieTests: XCTestCase {
    func testMaskedPixelsCannotLeakThroughAnAnimatedZoomOrBlur() throws {
        let size = CGSize(width: 600, height: 360)
        let base = CIImage(color: .white).cropped(to: size.rect)
        let secret = CGRect(x: 390, y: 180, width: 60, height: 36)
        let content = CIImage(color: .red).cropped(to: secret).composited(over: base)
        var project = MovieProject(duration: 1)
        project.zooms = [ZoomCue(start: 0, end: 1, center: CGPoint(x: 0.74, y: 0.45), factor: 3, ease: 0.48)]
        project.motionBlur = 1
        project.overlays = [
            VideoOverlay(kind: .mask, start: 0, end: 1, center: CGPoint(x: 0.70, y: 0.45), width: 0.10, height: 0.10),
            VideoOverlay(kind: .blur, start: 0, end: 1, center: CGPoint(x: 0.63, y: 0.43), width: 0.45, height: 0.40)
        ]
        let renderer = MovieRenderer(project: project, pointer: .init(), originalSize: size, transform: .identity, output: size)
        for time in [0, 0.1, 0.25, 0.4, 0.79] {
            let a = try XCTUnwrap(Bitmap.ci.createCGImage(renderer.render(content, at: time), from: size.rect))
            let b = try XCTUnwrap(Bitmap.ci.createCGImage(renderer.render(base, at: time), from: size.rect))
            XCTAssertEqual(try Bitmap.encode(a), try Bitmap.encode(b), "Unredacted content influenced a pixel at \(time)")
        }
    }

    @MainActor func testVideoImageLayerEditingAndReopen() async throws {
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        let files = LibraryFiles(root: root.appendingPathComponent("Library"))
        try files.prepare()
        defer { try? FileManager.default.removeItem(at: root) }
        let input = root.appendingPathComponent("Base.mp4")
        let destination = root.appendingPathComponent("Overlay.framewell", isDirectory: true)
        let size = CGSize(width: 480, height: 270)
        try await Fixture.movie(input, size: size) { c, _ in c.setFillColor(Ink.black.cg); c.fill(size.rect) }
        let item = try await files.saveMovie(input)
        let source = try await VideoAsset.open(files.source(item))
        let model = StudioModel(item: item, files: files, source: source, pointer: .init(), project: MovieProject(duration: 2),
                                notice: { _ in }, still: { _ in })
        let picture = try XCTUnwrap(Bitmap.draw(CGSize(width: 140, height: 70)) { c in
            c.setFillColor(Ink.white.cg)
            c.fill(.init(x: 0, y: 0, width: 140, height: 70))
        })
        try model.insertOverlay(picture, name: "Example")
        model.resizeOverlay(CGSize(width: 0.25, height: 0.5))
        model.place(CGPoint(x: 0.25, y: 0.5))
        let layer = try XCTUnwrap(model.overlay)
        XCTAssertEqual(layer.width * size.width / (layer.height * size.height), 2, accuracy: 0.001)
        model.duplicate()
        XCTAssertEqual(model.project.overlays.count, 2)
        XCTAssertEqual(model.project.placedImages.count, 1)
        model.undo()
        model.retime(id: layer.id, panel: .overlay, range: 0.2...1.2)
        let packager = ProjectFiles(library: files)
        try packager.save(item, snapshot: .movie(model.project), at: destination)
        model.close()
        try files.remove(item)
        let opened = try await packager.open(destination)
        var restored = try await VideoAsset.open(files.source(opened))
        let project = try XCTUnwrap(files.loadEdits(MovieProject.self, for: opened))
        try await restored.restoreInputs(project, folder: files.folder(opened))
        let pipeline = try await MoviePipeline.make(source: restored, project: project, pointer: .init(), edge: 480, fps: 30)
        let during = try await pipeline.still(at: 0.6)
        let after = try await pipeline.still(at: 1.6)
        XCTAssertGreaterThan(try ArtworkTests().pixel(during, x: 120, y: 135)[0], 240)
        XCTAssertLessThan(try ArtworkTests().pixel(during, x: 300, y: 135)[0], 30)
        XCTAssertLessThan(try ArtworkTests().pixel(after, x: 120, y: 135)[0], 30)
    }

    func testExportDecodesWithEditsAndAudio() async throws {
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let footage = root.appendingPathComponent("Original.mp4")
        let input = root.appendingPathComponent("Source.mp4")
        let mp4 = root.appendingPathComponent("Export.mp4")
        let gif = root.appendingPathComponent("Preview.gif")
        let size = CGSize(width: 480, height: 270)
        try await Fixture.movie(footage, size: size) { c, t in
            c.setFillColor(Ink(0x114A58).cg)
            c.fill(size.rect)
            c.setFillColor(Ink(0xFA9429).cg)
            c.fill(CGRect(x: 5 + t * 360, y: 28, width: 83, height: 63))
            c.label("Stage \(t < 0.5 ? 1 : 2)", at: .init(x: 32, y: 120), size: 28, color: Ink.white.cg)
        }
        try await Fixture.withAudio(footage, destination: input, duration: 2)
        let source = try await VideoAsset.open(input)
        XCTAssertEqual(source.audio.count, 1)
        let pointer = PointerTrack(samples: [
            PointerSample(time: 0, point: .init(x: 0.2, y: 0.3)),
            PointerSample(time: 0.3, point: .init(x: 0.3, y: 0.32), pressed: true),
            PointerSample(time: 0.6, point: .init(x: 0.36, y: 0.32)),
            PointerSample(time: 2, point: .init(x: 0.8, y: 0.62))
        ])
        var project = MovieProject(duration: 2, pointer: pointer, options: RecordingOptions())
        project.frame.set(.dawn)
        project.frame.format = .square
        project.clips = [Clip(start: 0.15, end: 0.95), Clip(start: 1.1, end: 1.9, rate: 2)]
        project.overlays = [VideoOverlay(kind: .title, start: 0.2, end: 0.85, text: "Ready"),
                            VideoOverlay(kind: .mask, start: 0, end: 1.8, center: .init(x: 0.34, y: 0.30))]
        var options = VideoExportOptions()
        options.maximum = 480
        let movie = try await MoviePipeline.make(source: source, project: project, pointer: pointer, edge: options.edge, fps: 30)
        XCTAssertEqual(movie.duration, 1.2, accuracy: 0.001)
        let reference = try await movie.still(at: 0.3)
        XCTAssertEqual(reference.size, CGSize(width: 480, height: 480))
        try Data("previous".utf8).write(to: mp4)
        try await movie.export(to: mp4, options: options) { _ in }
        let out = try await VideoAsset.open(mp4)
        XCTAssertEqual(out.size, reference.size)
        XCTAssertEqual(out.audio.count, 1)
        XCTAssertEqual(out.duration, movie.duration, accuracy: 0.04)
        let reader = try AVAssetReader(asset: out.asset)
        let frames = AVAssetReaderTrackOutput(track: out.track, outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
        let audio = AVAssetReaderTrackOutput(track: out.audio[0], outputSettings: [AVFormatIDKey: kAudioFormatLinearPCM])
        reader.add(frames)
        reader.add(audio)
        XCTAssertTrue(reader.startReading())
        var n = 0
        while let sample = frames.copyNextSampleBuffer() {
            XCTAssertNotNil(sample.imageBuffer)
            n += 1
        }
        var sound = 0
        while let sample = audio.copyNextSampleBuffer() { sound += sample.numSamples }
        XCTAssertEqual(reader.status, .completed)
        XCTAssertEqual(n, 36, accuracy: 1)
        XCTAssertGreaterThan(sound, 48_000)
        options.format = .gif
        options.gifFPS = 10
        options.gifSize = 320
        let silent = try await MoviePipeline.make(source: source, project: project, pointer: pointer, edge: options.edge, fps: 10, sound: false)
        try await silent.export(to: gif, options: options) { _ in }
        let decoded = try XCTUnwrap(CGImageSourceCreateWithURL(gif as CFURL, nil))
        XCTAssertEqual(CGImageSourceGetCount(decoded), 12)
        let start = try XCTUnwrap(CGImageSourceCreateImageAtIndex(decoded, 0, nil))
        let end = try XCTUnwrap(CGImageSourceCreateImageAtIndex(decoded, 11, nil))
        XCTAssertEqual(start.size, .init(width: 320, height: 320))
        XCTAssertNotEqual(try Bitmap.encode(start), try Bitmap.encode(end))
    }

    func testZoomAndPointerPixels() throws {
        let size = CGSize(width: 960, height: 540)
        let white = CIImage(color: .white).cropped(to: size.rect)
        let point = CGPoint(x: 0.25, y: 0.4)
        let track = PointerTrack(samples: [.init(time: 0, point: point), .init(time: 0.7, point: point, pressed: true)])
        var project = MovieProject(duration: 2)
        project.zooms = [.init(start: 0, end: 2, center: point, factor: 2)]
        project.overlays = [.init(kind: .mask, start: 1.1, end: 2, center: point)]
        let render = MovieRenderer(project: project, pointer: track, originalSize: size, transform: .identity, output: size)
        func sample(_ t: Double, _ x: Int, _ y: Int) throws -> [UInt8] {
            let image = try XCTUnwrap(Bitmap.ci.createCGImage(render.render(white, at: t), from: size.rect))
            return try ArtworkTests().pixel(image, x: x, y: y)
        }
        let atRest = try sample(0, 245, 224)
        XCTAssertLessThan(atRest[0], 100)
        let zoomed = try sample(0.64, 485, 278)
        XCTAssertLessThan(zoomed[0], 100)
        XCTAssertEqual(try sample(1.2, 480, 270), [0, 0, 0, 255])
    }
}
#endif
