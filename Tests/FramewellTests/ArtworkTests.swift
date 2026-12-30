import AppKit
import XCTest
@testable import Framewell

final class ArtworkTests: XCTestCase {
    let size = CGSize(width: 240, height: 160)
    func sample() throws -> CGImage {
        try XCTUnwrap(Bitmap.draw(size) { c in
            c.setFillColor(Ink.white.cg)
            c.fill(size.rect)
            c.setFillColor(Ink.coral.cg)
            c.fill(CGRect(x: 0, y: 0, width: 120, height: 80))
        })
    }
    func pixel(_ image: CGImage, x: Int, y: Int) throws -> [UInt8] {
        let crop = try XCTUnwrap(image.cropping(to: CGRect(x: x, y: y, width: 1, height: 1)))
        let normalized = try XCTUnwrap(Bitmap.draw(.init(width: 1, height: 1)) { $0.paint(crop, in: crop.size.rect) })
        let data = try XCTUnwrap(normalized.dataProvider?.data)
        return Array((data as Data).prefix(4))
    }

    func testRedactionPaintsLastAndFullyOpaque() throws {
        var doc = Artwork()
        doc.marks = [Mark(tool: .redact, start: .init(x: 11.5, y: 13.4), end: .init(x: 130, y: 90)),
                     Mark(tool: .blur, start: .zero, end: .init(x: 150, y: 120)),
                     Mark(tool: .pixelate, start: .zero, end: .init(x: 150, y: 120))]
        let rendered = try doc.render(sample())
        XCTAssertEqual(try pixel(rendered, x: 11, y: 13), [0, 0, 0, 255])
        XCTAssertEqual(try pixel(rendered, x: 55, y: 54), [0, 0, 0, 255])
        XCTAssertEqual(try pixel(rendered, x: 180, y: 150), [255, 255, 255, 255])
    }

    func testRedactionPrecedesBlurPixelationAndResize() throws {
        let privateArea = CGRect(x: 80, y: 60, width: 60, height: 30)
        func input(_ color: Ink) throws -> CGImage {
            try XCTUnwrap(Bitmap.draw(size) { c in
                c.setFillColor(Ink.white.cg)
                c.fill(size.rect)
                c.setFillColor(color.cg)
                c.fill(privateArea)
            })
        }
        let first = try input(.coral), second = try input(.teal)
        for tool in [Tool.pixelate, .blur, .highlight] {
            var art = Artwork()
            art.targetWidth = 187
            art.turns = 1
            art.marks = [Mark(tool: tool, start: CGPoint(x: 50, y: 40), end: CGPoint(x: 160, y: 110)),
                         Mark(tool: .redact, start: privateArea.origin, end: privateArea.end)]
            XCTAssertEqual(try Bitmap.encode(art.render(first)), try Bitmap.encode(art.render(second)), tool.rawValue)
        }
    }

    func testCropRotationFlipAndResize() throws {
        let input = try sample()
        var doc = Artwork()
        XCTAssertEqual(try Bitmap.encode(doc.render(input)), try Bitmap.encode(input))
        doc.crop = .init(x: 0, y: 0, width: 160, height: 100)
        doc.turns = 1
        let rotated = try doc.render(input)
        XCTAssertEqual(rotated.size, CGSize(width: 100, height: 160))
        XCTAssertEqual(try pixel(rotated, x: 90, y: 10), try pixel(input, x: 10, y: 10))
        doc.flip = true
        doc.targetWidth = 50
        let result = try doc.render(input)
        XCTAssertEqual(result.size, CGSize(width: 50, height: 80))
        XCTAssertEqual(try pixel(result, x: 4, y: 4), try pixel(input, x: 10, y: 10))
    }

    func testEveryMarkRoundTrips() throws {
        var art = Artwork()
        for (i, tool) in Tool.allCases.enumerated() where tool != .select && tool != .crop {
            let start = CGPoint(x: i * 5, y: i * 4)
            art.marks.append(Mark(tool: tool, start: start, end: start + CGPoint(x: 40, y: 30), text: "Note", trail: [start]))
        }
        art.style.set(.lagoon)
        art.style.format = .landscape
        let saved = try JSONEncoder().encode(art)
        let decoded = try JSONDecoder().decode(Artwork.self, from: saved)
        XCTAssertEqual(decoded, art)
        XCTAssertEqual(try decoded.render(sample()).size.aspect, 16.0 / 9, accuracy: 0.01)
    }

    func testUndoRedoBranching() {
        var stack = UndoStack<Int>()
        stack.push(0, replacing: 1)
        stack.push(1, replacing: 2)
        XCTAssertEqual(stack.undo(2), 1)
        XCTAssertEqual(stack.redo(1), 2)
        XCTAssertEqual(stack.undo(2), 1)
        stack.push(1, replacing: 3)
        XCTAssertFalse(stack.canRedo)
    }
}
