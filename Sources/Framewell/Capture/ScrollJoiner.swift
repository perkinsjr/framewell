import CoreGraphics
import Foundation

enum ScrollAxis: String, CaseIterable {
    case down = "Down", right = "Right"

    func length(_ image: CGImage) -> Int { self == .down ? image.height : image.width }
    func cross(_ image: CGImage) -> Int { self == .down ? image.width : image.height }
    func rect(from start: Int, length: Int, cross: Int) -> CGRect {
        self == .down ? CGRect(x: 0, y: start, width: cross, height: length) : CGRect(x: start, y: 0, width: length, height: cross)
    }
}

// Keep one sample per scan line on the scroll axis. Across the other axis,
// average small bands to reduce the effect of anti-aliasing and blinking carets.
struct ScrollFingerprint {
    let pixels: [UInt8]
    let length: Int
    static let bands = 40

    init?(_ image: CGImage, axis: ScrollAxis) {
        let n = axis.length(image)
        let columns = Self.bands
        var bytes = [UInt8](repeating: 0, count: n * columns)
        let success = bytes.withUnsafeMutableBytes { raw -> Bool in
            guard let c = CGContext(data: raw.baseAddress, width: columns, height: n, bitsPerComponent: 8, bytesPerRow: columns, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            c.interpolationQuality = .medium
            if axis == .right {
                c.translateBy(x: 0, y: CGFloat(n))
                c.rotate(by: -.pi / 2)
                c.draw(image, in: CGRect(x: 0, y: 0, width: n, height: columns))
            } else {
                c.draw(image, in: CGRect(x: 0, y: 0, width: columns, height: n))
            }
            return true
        }
        guard success else { return nil }
        pixels = bytes
        length = n
    }

    // A match must cover textured rows in several places. Flat margins, sticky
    // headers and a scrollbar must not win a match on their own.
    func offset(to next: Self) -> Int? {
        let n = length, bands = Self.bands
        guard next.length == n, n >= 48 else { return nil }
        return pixels.withUnsafeBufferPointer { prev in
            next.pixels.withUnsafeBufferPointer { cur -> Int? in
                func difference(_ a: Int, _ b: Int) -> Int {
                    var total = 0
                    for x in 1..<(bands - 1) {
                        total += min(42, abs(Int(prev[a * bands + x]) - Int(cur[b * bands + x])))
                    }
                    return total
                }
                let threshold = (bands - 2) * 2
                let margin = max(1, n / 20)
                var changed = 0
                var rows = [Int]()
                for y in margin..<(n - margin) where difference(y, y) > threshold {
                    changed += 1
                    rows.append(y)
                }
                if changed < max(4, n / 130) { return 0 }
                let step = max(1, rows.count / 110)
                let probes = stride(from: 0, to: rows.count, by: step).map { rows[$0] }
                var best = -1.0
                var answer: Int?
                var second = -1.0
                for delta in 1...Int(Double(n) * 0.78) {
                    let end = n - margin - delta
                    var eligible = 0, matches = 0, cost = 0, exact = 0
                    var first = n, last = 0
                    for y in probes {
                        if y >= end { break }
                        let d = difference(y + delta, y)
                        eligible += 1
                        if d <= threshold {
                            matches += 1
                            cost += d
                            if d <= 1 { exact += 1 }
                            first = min(first, y)
                            last = max(last, y)
                        }
                    }
                    guard matches >= max(4, probes.count / 8), matches * 10 >= eligible * 6, last - first >= n / 14 else { continue }
                    // Rank by the quality of the overlap, not its length. A repeated
                    // list row can produce a longer, slightly incorrect alignment.
                    let confidence = Double(matches) / Double(eligible)
                    let precision = Double(exact) / Double(eligible)
                    let error = Double(cost) / Double(threshold * eligible)
                    let coverage = Double(eligible) / Double(probes.count)
                    let score = (0.68 * confidence + 0.32 * precision - 0.45 * error) * (0.985 + 0.015 * coverage)
                    if score > best {
                        if abs((answer ?? 0) - delta) > 2 { second = best }
                        best = score
                        answer = delta
                    } else if abs((answer ?? 0) - delta) > 2 { second = max(second, score) }
                }
                guard best > 0, second < best * 0.992 else { return nil }
                return answer
            }
        }
    }
}

struct ScrollJoiner {
    enum Change: Equatable { case same, added(Int), lost, limit }
    private(set) var axis: ScrollAxis
    private var last: CGImage
    private var fingerprint: ScrollFingerprint
    private var pieces: [(image: CGImage, origin: Int)] = []
    private(set) var advance = 0
    var length: Int { axis.length(last) + advance }
    var size: CGSize { axis.rect(from: 0, length: length, cross: axis.cross(last)).size }
    var hasSteps: Bool { !pieces.isEmpty }

    init(_ first: CGImage, axis: ScrollAxis = .down) throws {
        guard let fingerprint = ScrollFingerprint(first, axis: axis), fingerprint.length >= 48 else {
            throw UserFailure("Choose a larger scrolling region, at least 48 pixels in the scroll direction.")
        }
        self.axis = axis
        last = first
        self.fingerprint = fingerprint
    }

    mutating func append(_ image: CGImage) -> Change {
        guard last.size == image.size, let next = ScrollFingerprint(image, axis: axis),
              let delta = fingerprint.offset(to: next) else { return .lost }
        if delta == 0 { return .same }
        guard length + delta <= 65_530, (length + delta) * axis.cross(image) <= 100_000_000 else { return .limit }
        let seam = advance + (axis.length(last) + delta) / 2
        let previous = pieces.last.map { $0.origin + axis.length($0.image) } ?? 0
        let rect = axis.rect(from: previous - advance, length: seam - previous, cross: axis.cross(last))
        guard let cropped = last.cropping(to: rect),
              let strip = Bitmap.draw(rect.size, body: { $0.paint(cropped, in: rect.size.rect) }) else { return .lost }
        pieces.append((strip, previous))
        advance += delta
        last = image
        fingerprint = next
        return .added(delta)
    }

    func finish() throws -> CGImage {
        if pieces.isEmpty { return last }
        let cross = axis.cross(last)
        let start = pieces.last.map { $0.origin + axis.length($0.image) } ?? 0
        guard let tail = last.cropping(to: axis.rect(from: start - advance, length: length - start, cross: cross)),
              let image = Bitmap.draw(size, body: { c in
                for (strip, offset) in pieces {
                    c.paint(strip, in: axis.rect(from: offset, length: axis.length(strip), cross: cross))
                }
                c.paint(tail, in: axis.rect(from: start, length: length - start, cross: cross))
              }) else { throw UserFailure("The scrolling image is too large. Try capturing it in two parts.") }
        return image
    }
}
