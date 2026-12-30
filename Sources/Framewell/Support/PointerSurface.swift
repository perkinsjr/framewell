import SwiftUI

/// Small direct-manipulation controls in a scroll view need to receive the
/// initial click and the last mouse-up, including releases outside the view.
/// Keep the SwiftUI labels and accessibility actions on the control itself.
struct PointerSurface: NSViewRepresentable {
    struct Sample {
        let start: CGPoint
        let position: CGPoint
        let finished: Bool
    }

    var crosshair = false
    let action: (Sample) -> Void

    func makeNSView(context: Context) -> Pad {
        let view = Pad()
        view.crosshair = crosshair
        view.setAccessibilityElement(false)
        return view
    }

    func updateNSView(_ view: Pad, context: Context) {
        view.action = context.environment.isEnabled ? action : nil
    }

    final class Pad: NSView {
        var crosshair = false
        var action: ((Sample) -> Void)?
        private var start: CGPoint?
        override var isFlipped: Bool { true }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func resetCursorRects() {
            if crosshair { addCursorRect(bounds, cursor: .crosshair) }
        }
        override func mouseDown(with event: NSEvent) {
            start = convert(event.locationInWindow, from: nil)
            send(event, finished: false)
        }
        override func mouseDragged(with event: NSEvent) {
            send(event, finished: false)
        }
        override func mouseUp(with event: NSEvent) {
            send(event, finished: true)
            start = nil
        }
        private func send(_ event: NSEvent, finished: Bool) {
            guard let start else { return }
            action?(Sample(start: start, position: convert(event.locationInWindow, from: nil), finished: finished))
        }
    }
}
