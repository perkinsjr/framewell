import XCTest
import CoreGraphics
@testable import Framewell

final class ScrollTests: XCTestCase {
    private func stripes(_ axis: ScrollAxis, start: Int, length: Int, sticky: Bool = false) -> CGImage {
        Bitmap.draw(axis.rect(from: 0, length: length, cross: 240).size) { c in
            for i in 0..<length {
                let y = start + i
                let v = CGFloat(((y * 117 + y * y * 17) % 2591) % 197) / 200
                c.setFillColor(gray: (sticky && (i < 22 || i >= length - 15)) ? 0.5 : v, alpha: 1)
                c.fill(axis.rect(from: i, length: 1, cross: 240))
            }
        }!
    }
    func testVerticalAndHorizontal() throws {
        for axis in ScrollAxis.allCases {
            let first = stripes(axis, start: 0, length: 320)
            var stitch = try ScrollJoiner(first, axis: axis)
            XCTAssertEqual(stitch.append(first), .same)
            XCTAssertEqual(stitch.append(stripes(axis, start: 43, length: 320)), .added(43))
            XCTAssertEqual(stitch.append(stripes(axis, start: 197, length: 320)), .added(154))
            XCTAssertEqual(stitch.append(stripes(axis, start: 240, length: 320)), .added(43))
            XCTAssertEqual(stitch.append(stripes(axis, start: 800, length: 320)), .lost)
            let image = try stitch.finish()
            let expected = stripes(axis, start: 0, length: 560)
            XCTAssertEqual(image.size, expected.size)
            XCTAssertEqual(try Bitmap.encode(image), try Bitmap.encode(expected))
        }
    }
    func testStickyHeaderAndFooter() throws {
        var s = try ScrollJoiner(stripes(.down, start: 0, length: 360, sticky: true))
        XCTAssertEqual(s.append(stripes(.down, start: 100, length: 360, sticky: true)), .added(100))
        XCTAssertEqual(try Bitmap.encode(s.finish()), try Bitmap.encode(stripes(.down, start: 0, length: 460, sticky: true)))
    }
}
