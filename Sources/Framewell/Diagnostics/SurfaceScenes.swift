#if DEBUG
import AppKit
import SwiftUI

/// These views exercise the shipping components against synthetic content
/// without requiring the screen recorder, microphone, or the real clipboard.
private struct SelectorScene: NSViewRepresentable {
    let overlay: CaptureOverlay

    final class Sample: NSView {
        let overlay: CaptureOverlay
        override var isFlipped: Bool { true }
        init(_ overlay: CaptureOverlay) {
            self.overlay = overlay
            super.init(frame: .zero)
        }
        required init?(coder: NSCoder) { nil }
        override func draw(_ dirtyRect: NSRect) {
            if let c = NSGraphicsContext.current?.cgContext { overlay.draw(in: c, bounds: bounds) }
        }
    }
    func makeNSView(context: Context) -> Sample { Sample(overlay) }
    func updateNSView(_ nsView: Sample, context: Context) { nsView.needsDisplay = true }
}

private struct PanelSamples: View {
    var body: some View {
        ZStack {
            Backdrop()
            VStack(spacing: 19) {
                HStack(spacing: 18) {
                    RecordingBar(phase: .running, elapsed: 72, toggle: {}, stop: {})
                    RecordingBar(phase: .paused, elapsed: 4321, toggle: {}, stop: {})
                }
                ScrollingBar(message: "Keep scrolling or finish", dimensions: "1440 × 2332", warning: false, advanced: true,
                             finishing: false, axis: .constant(.down), finish: {}, cancel: {})
                ScrollingBar(message: "Back up a little to match", dimensions: "2612 × 900", warning: true, advanced: false,
                             finishing: false, axis: .constant(.right), finish: {}, cancel: {})
                NoticeBanner(title: "Screenshot copied", icon: "checkmark.circle.fill")
            }.shadow(color: .black.opacity(0.18), radius: 12, y: 5)
        }
    }
}

extension Inspection {
    static func surfaces(sample: CGImage, folder: URL) async throws {
        let rect = CGRect(x: 211, y: 82, width: 660, height: 355)
        let area = CaptureOverlay(preview: sample, mode: .area, magnifier: true, title: "", selection: rect,
                                  current: rect.end, dragging: true)
        try await snapshot(SelectorScene(overlay: area), "Selection", 900, 563, folder)
        let recording = CaptureOverlay(preview: sample, mode: .record(.window), magnifier: false, title: "Northstar",
                                       selection: CGRect(x: 50, y: 71, width: 800, height: 430), current: rect.center, dragging: false)
        try await snapshot(SelectorScene(overlay: recording), "Recording-Selection", 900, 563, folder)
        let preflight = CaptureOverlay(preview: sample, mode: .area, magnifier: true, title: "", selection: nil,
                                       current: CGPoint(x: 766, y: 131), dragging: false)
        try await snapshot(SelectorScene(overlay: preflight), "Magnifier", 900, 563, folder)
        try await snapshot(PanelSamples(), "Panels-Light", 610, 366, folder)
        try await snapshot(PanelSamples(), "Panels", 610, 366, folder, dark: true)
    }
}
#endif
