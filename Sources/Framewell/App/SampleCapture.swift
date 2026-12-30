import SwiftUI

/// All measurements are in pixels of the bundled sample. The same rect drives
/// the display, clipboard and the original saved in history for editing.
struct SampleCrop: Equatable {
    static let photo = CGSize(width: 1536, height: 1024)
    static let limits = CGRect(x: 500, y: 91, width: 958, height: 657)
    static let initial = CGRect(x: 614, y: 125, width: 800, height: 564)
    static let minimum = CGSize(width: 260, height: 185)
    var rect = initial

    func adjusted(from start: CGPoint, by delta: CGPoint, radius: CGFloat) -> SampleCrop {
        let bounds = Self.limits
        let dx = delta.x.rounded(), dy = delta.y.rounded()
        let left = abs(start.x - rect.minX) < radius
        let right = abs(start.x - rect.maxX) < radius
        let top = abs(start.y - rect.minY) < radius
        let bottom = abs(start.y - rect.maxY) < radius
        if !left && !right && !top && !bottom {
            let origin = CGPoint(x: (rect.minX + dx).clamped(bounds.minX, bounds.maxX - rect.width),
                                 y: (rect.minY + dy).clamped(bounds.minY, bounds.maxY - rect.height))
            return SampleCrop(rect: CGRect(origin: origin, size: rect.size))
        }
        var a = rect.origin, b = rect.end
        if left { a.x = (a.x + dx).clamped(bounds.minX, b.x - Self.minimum.width) }
        if top { a.y = (a.y + dy).clamped(bounds.minY, b.y - Self.minimum.height) }
        if right { b.x = (b.x + dx).clamped(a.x + Self.minimum.width, bounds.maxX) }
        if bottom { b.y = (b.y + dy).clamped(a.y + Self.minimum.height, bounds.maxY) }
        return SampleCrop(rect: CGRect(a, b))
    }

    func crop(_ image: CGImage) -> CGImage? {
        guard image.size == Self.photo, Self.limits.contains(rect) else { return nil }
        return image.cropping(to: rect)
    }
}

struct SampleCapture: View {
    var edit: (CGImage) -> Void
    var pasteboard: NSPasteboard
    @State private var selection = SampleCrop()
    @State private var drag: SampleCrop?
    @State private var hovering = false
    @State private var copied = false
    @State private var feedback: Task<Void, Never>?
    @FocusState private var focused: Bool
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduce
    @Environment(\.accessibilityReduceTransparency) private var opaque

    var body: some View {
        GeometryReader { proxy in
            let scale = proxy.size.width / SampleCrop.photo.width
            let box = selection.rect.scaled(scale)
            ZStack(alignment: .topLeading) {
                BotanicalImage()
                    .mask(LinearGradient(stops: [
                        .init(color: .clear, location: 0),
                        .init(color: .black.opacity(scheme == .dark ? 0.08 : 0.17), location: 0.085),
                        .init(color: .black.opacity(scheme == .dark ? 0.28 : 0.51), location: 0.164),
                        .init(color: .black.opacity(0.78), location: 0.267),
                        .init(color: .black, location: 0.324)
                    ], startPoint: .leading, endPoint: .trailing))
                if BrandAssets.poppy != nil {
                    outline(box: box, scale: scale)
                    controls
                        .position(x: proxy.size.width * 0.66, y: proxy.size.height * 0.854)
                }
            }
        }.onDisappear { feedback?.cancel() }
    }

    private func outline(box: CGRect, scale: CGFloat) -> some View {
        let bounds = box.inset(-10)
        return ZStack {
            Rectangle().stroke(.black.opacity(0.24), lineWidth: 2.5)
            Rectangle().stroke(focused ? Color.cobalt : .white, lineWidth: focused ? 2.5 : 1.25)
            ForEach(0..<9, id: \.self) { i in
                if i != 4 {
                    Circle().fill(.white).frame(width: 7.5, height: 7.5)
                        .shadow(color: .black.opacity(0.33), radius: 1.8, y: 0.8)
                        .position(x: CGFloat(i % 3) * box.width / 2, y: CGFloat(i / 3) * box.height / 2)
                }
            }
        }
        .frame(width: box.width, height: box.height)
        .overlay(alignment: .top) {
            Text(selection.rect.size.pixels)
                .font(.system(size: 10.5, weight: .medium)).monospacedDigit()
                .foregroundStyle(.white).padding(.horizontal, 8).frame(height: 22)
                .background(Color.midnight.opacity(0.88), in: RoundedRectangle(cornerRadius: 6))
                .fixedSize().offset(y: -31)
        }
        .overlay(alignment: .bottomTrailing) {
            if !hovering && drag == nil && selection.rect == SampleCrop.initial && !focused {
                Canvas { context, _ in
                    var arrow = Path()
                    arrow.move(to: CGPoint(x: 2, y: 2))
                    for point in [CGPoint(x: 2, y: 24), CGPoint(x: 8.3, y: 18), CGPoint(x: 13, y: 28),
                                  CGPoint(x: 17.6, y: 26), CGPoint(x: 13, y: 16), CGPoint(x: 22, y: 16)] {
                        arrow.addLine(to: point)
                    }
                    arrow.closeSubpath()
                    context.fill(arrow, with: .color(.midnight))
                    context.stroke(arrow, with: .color(.white), style: StrokeStyle(lineWidth: 1.6, lineJoin: .round))
                }
                    .frame(width: 25, height: 30).rotationEffect(.degrees(-8))
                    .shadow(color: .black.opacity(0.29), radius: 1.7, y: 1.8)
                    .offset(x: 25, y: 29)
                    .allowsHitTesting(false)
            }
        }
        .padding(10)
        .contentShape(Rectangle())
        .overlay {
            // AppKit supplies the final mouse-up even outside the sample.
            SamplePad(scale: scale, selection: $selection, drag: $drag)
        }
        .onHover { hovering = $0 }
        .focusable(true, interactions: .activate).focused($focused).focusEffectDisabled()
        .onKeyPress(keys: [.leftArrow, .rightArrow, .upArrow, .downArrow]) { press in
            let x: CGFloat = press.key == .leftArrow ? -8 : press.key == .rightArrow ? 8 : 0
            let y: CGFloat = press.key == .upArrow ? -8 : press.key == .downArrow ? 8 : 0
            let anchor = press.modifiers.contains(.shift) ? selection.rect.end : selection.rect.center
            selection = selection.adjusted(from: anchor, by: CGPoint(x: x, y: y), radius: 1)
            return .handled
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Sample screenshot of an Iceland poppy")
        .accessibilityValue(selection.rect.size.pixels)
        .accessibilityHint("Use arrow keys to move the selection. Hold Shift and use arrow keys to resize.")
        .help("Drag to move, or resize with a handle")
        .position(bounds.center)
    }

    private var controls: some View {
        HStack(spacing: 3) {
            Button {
                withAnimation(reduce ? nil : .easeOut(duration: 0.18)) { selection = SampleCrop() }
            } label: {
                Image(systemName: "arrow.counterclockwise").font(.system(size: 14, weight: .medium)).frame(width: 29, height: 30)
            }.buttonStyle(RowStyle(radius: 9)).accessibilityLabel("Reset selection")
                .help("Reset selection").disabled(selection.rect == SampleCrop.initial)
                .opacity(selection.rect == SampleCrop.initial ? 0.45 : 1)
            Rectangle().fill(Color.midnight.opacity(0.16)).frame(width: 0.7, height: 18).padding(.horizontal, 4)
            Button {
                if let image = sample { edit(image) }
            } label: {
                IconGroupLabel(symbol: "pencil.tip", title: "Edit", size: 14).padding(.horizontal, 9).frame(height: 30)
            }.buttonStyle(RowStyle(radius: 9)).help("Open the selection in the image editor")
            Button(action: copy) {
                IconGroupLabel(symbol: copied ? "checkmark" : "doc.on.doc", title: copied ? "Copied" : "Copy")
                    .foregroundStyle(.white).frame(width: 84, height: 31)
                    .background(Color.cobalt, in: Capsule(style: .circular))
            }.buttonStyle(.plain).help("Copy the selected part of this sample")
        }.font(.system(size: 12.5, weight: .semibold)).padding(5).padding(.leading, 2)
            .foregroundStyle(Color.midnight)
            .background(.white.opacity(opaque ? 1 : 0.91), in: Capsule(style: .circular))
            .overlay(Capsule(style: .circular).strokeBorder(.white.opacity(0.65), lineWidth: 0.7))
            .shadow(color: Color.midnight.opacity(0.14), radius: 13, y: 7)
            .shadow(color: Color.midnight.opacity(0.10), radius: 2, y: 1)
            .fixedSize()
    }

    private var sample: CGImage? { BrandAssets.poppy.flatMap(selection.crop) }

    private func copy() {
        guard let image = sample else { return }
        do {
            try Clipboard.copy(image, to: pasteboard)
            copied = true
            feedback?.cancel()
            feedback = Task { @MainActor in
                try? await Task.sleep(for: .seconds(1.6))
                if !Task.isCancelled { copied = false }
            }
        } catch { showError(error, title: "Couldn’t copy selection") }
    }
}

private struct SamplePad: NSViewRepresentable {
    let scale: CGFloat
    @Binding var selection: SampleCrop
    @Binding var drag: SampleCrop?

    func makeNSView(context: Context) -> Pad {
        let view = Pad()
        view.setAccessibilityElement(false)
        return view
    }

    func updateNSView(_ view: Pad, context: Context) {
        view.onStart = { drag = selection }
        view.update = { start, translation, finished in
            guard let drag, scale > 0 else { return }
            let anchor = drag.rect.origin + (start - CGPoint(x: 10, y: 10)) * (1 / scale)
            selection = drag.adjusted(from: anchor, by: translation * (1 / scale), radius: 10 / scale)
            if finished { self.drag = nil }
        }
    }

    final class Pad: NSView {
        var onStart: (() -> Void)?
        var update: ((CGPoint, CGPoint, Bool) -> Void)?
        private var local = CGPoint.zero
        private var start = CGPoint.zero
        override var isFlipped: Bool { true }
        override var mouseDownCanMoveWindow: Bool { false }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func resetCursorRects() {
            addCursorRect(bounds, cursor: .crosshair)
            addCursorRect(bounds.inset(20), cursor: .openHand)
            for x in [bounds.minX, bounds.maxX - 20] {
                addCursorRect(CGRect(x: x, y: 20, width: 20, height: bounds.height - 40), cursor: .resizeLeftRight)
            }
            for y in [bounds.minY, bounds.maxY - 20] {
                addCursorRect(CGRect(x: 20, y: y, width: bounds.width - 40, height: 20), cursor: .resizeUpDown)
            }
        }
        override func mouseDown(with event: NSEvent) {
            local = convert(event.locationInWindow, from: nil)
            start = event.locationInWindow
            onStart?()
        }
        override func mouseDragged(with event: NSEvent) { send(event, finished: false) }
        override func mouseUp(with event: NSEvent) { send(event, finished: true) }
        private func send(_ event: NSEvent, finished: Bool) {
            let d = event.locationInWindow - start
            update?(local, CGPoint(x: d.x, y: -d.y), finished)
        }
    }
}
