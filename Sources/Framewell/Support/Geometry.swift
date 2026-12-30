import Foundation
import CoreGraphics

extension Comparable {
    func clamped(_ lower: Self, _ upper: Self) -> Self { min(max(self, lower), upper) }
}

extension CGPoint {
    var isNormalized: Bool { (0...1).contains(x) && (0...1).contains(y) }
    static func + (_ a: CGPoint, _ b: CGPoint) -> CGPoint { .init(x: a.x + b.x, y: a.y + b.y) }
    static func - (_ a: CGPoint, _ b: CGPoint) -> CGPoint { .init(x: a.x - b.x, y: a.y - b.y) }
    static func * (_ p: CGPoint, _ k: CGFloat) -> CGPoint { .init(x: p.x * k, y: p.y * k) }
    func clamped(to rect: CGRect) -> CGPoint {
        .init(x: x.clamped(rect.minX, rect.maxX), y: y.clamped(rect.minY, rect.maxY))
    }
    func distance(_ p: CGPoint) -> CGFloat { hypot(x - p.x, y - p.y) }
    func scaled(to size: CGSize) -> CGPoint { .init(x: x * size.width, y: y * size.height) }
    func normalized(in rect: CGRect) -> CGPoint {
        .init(x: (x - rect.minX) / max(1, rect.width), y: (y - rect.minY) / max(1, rect.height))
    }
}

extension CGSize {
    static func * (_ s: CGSize, _ k: CGFloat) -> CGSize { .init(width: s.width * k, height: s.height * k) }
    var rect: CGRect { CGRect(origin: .zero, size: self) }
    var longest: CGFloat { max(width, height) }
    var aspect: CGFloat { width / max(height, 1) }
    var pixels: String { "\(Int(width.rounded())) × \(Int(height.rounded()))" }
    func fit(in size: CGSize) -> CGFloat { min(size.width / max(1, width), size.height / max(1, height)) }
    func even(maximum: CGFloat) -> CGSize {
        let k = min(1, maximum / max(1, longest))
        return CGSize(width: max(2, (width * k / 2).rounded() * 2), height: max(2, (height * k / 2).rounded() * 2))
    }
}

extension CGRect {
    init(_ a: CGPoint, _ b: CGPoint) {
        self.init(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
    }
    var center: CGPoint { .init(x: midX, y: midY) }
    var end: CGPoint { .init(x: maxX, y: maxY) }
    func inset(_ v: CGFloat) -> CGRect { insetBy(dx: v, dy: v) }
    func fitted(_ child: CGSize) -> CGRect {
        let s = child * child.fit(in: size)
        return CGRect(x: midX - s.width / 2, y: midY - s.height / 2, width: s.width, height: s.height)
    }
    func flipped(in height: CGFloat) -> CGRect {
        CGRect(x: minX, y: height - maxY, width: width, height: self.height)
    }
    func scaled(_ scalar: CGFloat) -> CGRect {
        CGRect(origin: origin * scalar, size: size * scalar)
    }
    // AppKit screen coordinates have a bottom-left origin. ScreenCaptureKit
    // and the selection canvas use the top left of the selected display.
    func localCaptureRect(on display: CGRect) -> CGRect {
        intersection(display).offsetBy(dx: -display.minX, dy: -display.minY).flipped(in: display.height)
    }
}

struct UserFailure: LocalizedError {
    var errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

extension TimeInterval {
    func clock(fraction: Bool = false) -> String {
        guard isFinite else { return "0:00" }
        let t = Int((max(0, self) * 100 + 0.000001).rounded(.down))
        let s = t / 100
        let prefix = s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, (s / 60) % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
        return fraction ? prefix + String(format: ".%02d", t % 100) : prefix
    }
}

struct UndoStack<Value: Equatable> {
    private var past: [Value] = []
    private var future: [Value] = []
    private var last: (label: String, time: TimeInterval)?
    var canUndo: Bool { !past.isEmpty }
    var canRedo: Bool { !future.isEmpty }

    mutating func push(_ old: Value, replacing new: Value, combining label: String? = nil) {
        guard old != new else { return }
        let now = ProcessInfo.processInfo.systemUptime
        if label == nil || label != last?.label || now - (last?.time ?? 0) > 0.45 {
            past.append(old)
            if past.count > 100 { past.removeFirst() }
        }
        last = label.map { ($0, now) }
        future.removeAll()
    }

    mutating func undo(_ value: Value) -> Value {
        guard let old = past.popLast() else { return value }
        future.append(value)
        last = nil
        return old
    }

    mutating func redo(_ value: Value) -> Value {
        guard let next = future.popLast() else { return value }
        past.append(value)
        last = nil
        return next
    }
}
