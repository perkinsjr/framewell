import XCTest
import AVFoundation
@testable import Framewell

final class SoundTests: XCTestCase {
    func testSoundSplitTrimAndLinkedMedia() throws {
        let voice = SoundFile(id: UUID(), name: "Talk", fileExtension: "wav", duration: 4.2)
        let clip = SoundClip(file: voice, offset: 0.4, start: 1.2, end: 3.6, fades: Fades(fadeIn: 0.3, fadeOut: 0.5))
        var movie = MovieProject(duration: 5)
        movie.sounds = [clip]
        let id = try XCTUnwrap(movie.splitSound(clip.id, at: 1.4))
        XCTAssertTrue(movie.valid)
        XCTAssertEqual(movie.uniqueSounds.count, 1)
        XCTAssertEqual(movie.sounds[0].duration, 1, accuracy: 0.00001)
        XCTAssertEqual(movie.sounds[0].fades.fadeOut, 0)
        XCTAssertEqual(movie.sounds[1].id, id)
        XCTAssertEqual(movie.sounds[1].start, 2.2, accuracy: 0.00001)
        XCTAssertEqual(movie.sounds[1].offset, 1.4, accuracy: 0.00001)
        XCTAssertEqual(movie.sounds[1].fades.fadeIn, 0)
        XCTAssertEqual(movie.sounds[1].fades.fadeOut, 0.5)
        movie.sounds[1].trim(leading: true, by: 0.3)
        XCTAssertEqual(movie.sounds[1].offset, 1.7, accuracy: 0.00001)
        XCTAssertEqual(movie.sounds[1].start, 2.5, accuracy: 0.00001)
        movie.sounds[1].trim(leading: false, by: 90)
        XCTAssertEqual(movie.sounds[1].end, 4.2)
        movie.sounds[0].start = -0.1
        XCTAssertFalse(movie.valid)
    }

    func testFadeCalculationsAndPixels() throws {
        let fades = Fades(fadeIn: 0.75, fadeOut: 0.75)
        XCTAssertEqual(fades.amount(at: 0.25, duration: 1), 0.5)
        XCTAssertEqual(fades.amount(at: 0.75, duration: 1), 0.5)
        var project = MovieProject(duration: 2)
        project.clips[0].fades = fades
        _ = project.split(at: 1.1)
        XCTAssertEqual(project.clips[0].fades?.fadeOut, 0)
        XCTAssertEqual(project.clips[1].fades?.fadeIn, 0)
        let size = CGSize(width: 120, height: 80)
        let renderer = MovieRenderer(project: project, pointer: PointerTrack(), originalSize: size, transform: .identity, output: size)
        let white = CIImage(color: .white).cropped(to: size.rect)
        for (t, expected) in [(0.0, 0), (1.0, 255), (1.1, 255), (2.0, 0)] {
            let image = try XCTUnwrap(Bitmap.ci.createCGImage(renderer.render(white, at: t), from: size.rect))
            XCTAssertEqual(Int(try ArtworkTests().pixel(image, x: 60, y: 40)[0]), expected, accuracy: 1)
        }
    }

    #if DEBUG || FRAMEWELL_TEST_MEDIA
    func testWaveformProjectAndExportedAudioEnvelope() async throws {
        let root = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let files = LibraryFiles(root: root.appendingPathComponent("Library"))
        let package = ProjectFiles(library: files)
        let projectURL = root.appendingPathComponent("Narrated.framewell")
        let input = root.appendingPathComponent("Silent.mp4")
        let published = root.appendingPathComponent("Rendered.mp4")
        try files.prepare()
        defer { try? FileManager.default.removeItem(at: root) }
        let size = CGSize(width: 320, height: 180)
        try await Fixture.movie(input, size: size, count: 90) { c, _ in c.setFillColor(Ink.coral.cg); c.fill(size.rect) }
        let item = try await files.saveMovie(input)
        let file = SoundFile(id: UUID(), name: "Signal", fileExtension: "wav", duration: 3)
        let clip = SoundClip(file: file, offset: 0.5, start: 0.15, end: 2.15, fades: Fades(fadeIn: 0.5, fadeOut: 0.5))
        let path = files.folder(item).appendingPathComponent(file.fileName)
        try Fixture.testSignal(path, duration: 3)
        let inputSound = try await SoundSource.open(path)
        let waveform = try await inputSound.waveform(bins: 60)
        XCTAssertEqual(waveform.count, 60)
        XCTAssertGreaterThan(waveform.min() ?? 0, 0.9)
        var p = MovieProject(duration: 3)
        p.sounds = [clip]
        XCTAssertTrue(p.valid)
        try package.save(item, snapshot: .movie(p), at: projectURL)
        try files.remove(item)
        let copy = try await package.open(projectURL)
        let restored = try XCTUnwrap(files.loadEdits(MovieProject.self, for: copy))
        XCTAssertEqual(restored, p)
        var source = try await VideoAsset.open(files.source(copy))
        try await source.restoreInputs(restored, folder: files.folder(copy))
        let mix = try await MoviePipeline.make(source: source, project: restored, pointer: PointerTrack(), edge: 320, fps: 30)
        XCTAssertEqual(mix.mix?.inputParameters.count, 1)
        try await mix.export(to: published, options: VideoExportOptions()) { _ in }
        let output = try await VideoAsset.open(published)
        XCTAssertEqual(output.duration, 3, accuracy: 0.04)
        XCTAssertEqual(output.audio.count, 1)
        let peaks = try amplitudes(output)
        XCTAssertGreaterThan(peaks[15], 0.005)
        XCTAssertLessThan(peaks[1], 0.0004)
        XCTAssertLessThan(peaks[5], peaks[15] * 0.32)
        XCTAssertGreaterThan(peaks[7], peaks[5])
        XCTAssertGreaterThan(peaks[20], peaks[23])
        XCTAssertLessThan(peaks[24], peaks[15] * 0.32)
        XCTAssertLessThan(peaks[28], 0.0004)
        let silent = try await MoviePipeline.make(source: source, project: restored, pointer: PointerTrack(), edge: 320, fps: 30, sound: false)
        XCTAssertNil(silent.mix)
        let omitted = try await silent.composition.loadTracks(withMediaType: .audio)
        XCTAssertTrue(omitted.isEmpty)
    }

    private func amplitudes(_ video: VideoAsset) throws -> [Float] {
        let reader = try AVAssetReader(asset: video.asset)
        let output = AVAssetReaderTrackOutput(track: try XCTUnwrap(video.audio.first), outputSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVLinearPCMIsFloatKey: true, AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsNonInterleaved: false
        ])
        reader.add(output)
        XCTAssertTrue(reader.startReading())
        var peaks = [Float](repeating: 0, count: 30)
        while let sample = output.copyNextSampleBuffer() {
            guard let block = sample.dataBuffer, let fmt = sample.formatDescription,
                  let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(fmt)?.pointee else { continue }
            var result = [Float](repeating: 0, count: block.dataLength / 4)
            let count = block.dataLength
            let status = result.withUnsafeMutableBytes { bytes in
                CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: count, destination: bytes.baseAddress!)
            }
            XCTAssertEqual(status, noErr)
            for (index, value) in result.enumerated() {
                let t = sample.presentationTimeStamp.seconds + Double(index / Int(asbd.mChannelsPerFrame)) / asbd.mSampleRate
                let bucket = Int(t * 10)
                if peaks.indices.contains(bucket) { peaks[bucket] = max(peaks[bucket], abs(value)) }
            }
        }
        XCTAssertEqual(reader.status, .completed)
        return peaks
    }
    #endif
}
