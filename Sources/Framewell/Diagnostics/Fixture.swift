#if DEBUG || FRAMEWELL_TEST_MEDIA
import AVFoundation
import AppKit

enum Fixture {
    static func movie(_ url: URL, size: CGSize, count: Int = 60, fps: Int32 = 30,
                      draw: (CGContext, CGFloat) -> Void) async throws {
        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        let options: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: Int(size.width), AVVideoHeightKey: Int(size.height),
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 6_000_000, AVVideoMaxKeyFrameIntervalKey: Int(fps)]
        ]
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: options)
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: Int(size.width), kCVPixelBufferHeightKey as String: Int(size.height),
            kCVPixelBufferCGImageCompatibilityKey as String: true, kCVPixelBufferCGBitmapContextCompatibilityKey as String: true
        ])
        writer.add(input)
        guard writer.startWriting(), let pool = adaptor.pixelBufferPool else { throw writer.error ?? UserFailure("Fixture setup failed.") }
        writer.startSession(atSourceTime: .zero)
        for i in 0..<count {
            var retries = 0
            while !input.isReadyForMoreMediaData {
                guard writer.status == .writing && retries < 5000 else { throw writer.error ?? UserFailure("Fixture timed out.") }
                try await Task.sleep(for: .milliseconds(1))
                retries += 1
            }
            try autoreleasepool {
                var buffer: CVPixelBuffer?
                CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer)
                guard let buffer else { throw UserFailure("Fixture buffer allocation failed.") }
                CVPixelBufferLockBaseAddress(buffer, [])
                guard let ctx = CGContext(data: CVPixelBufferGetBaseAddress(buffer), width: Int(size.width), height: Int(size.height),
                                          bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(buffer), space: Bitmap.space,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else {
                    CVPixelBufferUnlockBaseAddress(buffer, [])
                    throw UserFailure("Fixture image allocation failed.")
                }
                ctx.translateBy(x: 0, y: size.height)
                ctx.scaleBy(x: 1, y: -1)
                draw(ctx, CGFloat(i) / CGFloat(count))
                CVPixelBufferUnlockBaseAddress(buffer, [])
                if !adaptor.append(buffer, withPresentationTime: CMTime(value: Int64(i), timescale: fps)) {
                    throw writer.error ?? UserFailure("Fixture append failed.")
                }
            }
        }
        writer.endSession(atSourceTime: .init(value: Int64(count), timescale: fps))
        input.markAsFinished()
        await writer.finishWriting()
        if let error = writer.error { throw error }
    }

    static func testSignal(_ testAudio: URL, duration: Double, varyingAmplitude: Bool = false) throws {
        try autoreleasepool {
            let format = AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 1)!
            let file = try AVAudioFile(forWriting: testAudio, settings: format.settings)
            let frames = AVAudioFrameCount(48000 * duration)
            let data = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames)!
            data.frameLength = frames
            // A quiet, single-frequency test signal. No microphone or device audio.
            for i in 0..<Int(frames) {
                let seconds = Double(i) / 48000
                let gain = varyingAmplitude ? pow(abs(sin(seconds * 6.7) * cos(seconds * 3.1)), 1.7) : 1
                data.floatChannelData![0][i] = Float(sin(seconds * 2 * .pi * 880) * gain) * 0.012
            }
            try file.write(from: data)
        }
    }

    static func withAudio(_ original: URL, destination: URL, duration: Double) async throws {
        let testAudio = original.deletingPathExtension().appendingPathExtension("caf")
        defer { try? FileManager.default.removeItem(at: testAudio) }
        try testSignal(testAudio, duration: duration)
        let asset = AVURLAsset(url: original)
        let audio = AVURLAsset(url: testAudio)
        let composition = AVMutableComposition()
        let time = CMTimeRange(start: .zero, duration: .framewell(duration))
        try composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid)!.insertTimeRange(time, of: try await asset.loadTracks(withMediaType: .video)[0], at: .zero)
        try composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)!.insertTimeRange(time, of: try await audio.loadTracks(withMediaType: .audio)[0], at: .zero)
        let exporter = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetHighestQuality)!
        try await exporter.export(to: destination, as: .mp4)
    }
}
#endif
