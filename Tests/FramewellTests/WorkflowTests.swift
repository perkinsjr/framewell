import XCTest
import AppKit
import CoreImage
import Vision
@testable import Framewell

final class WorkflowTests: XCTestCase {
    func testScrollingDocumentWithWhiteSpaceAndSidebar() throws {
        let size = CGSize(width: 764, height: 1580)
        let source = try XCTUnwrap(Bitmap.draw(size) { c in
            c.setFillColor(Ink.white.cg)
            c.fill(size.rect)
            c.setFillColor(Ink(0xEDF0F4).cg)
            c.fill(CGRect(x: 0, y: 0, width: 135, height: size.height))
            for row in 0..<34 {
                let labels = ["A folder of screenshots", "Write the release notes", "Upload code examples", "Review layout on the Mac", "Download testing builds"]
                let caption = "\(row + 1). " + labels[(row * 11 + row / 4) % labels.count]
                let y = CGFloat(23 + row * 46)
                c.label(caption, at: CGPoint(x: 185, y: y), size: 16, color: Ink.black.cg, bold: false)
                c.setFillColor(Ink.teal.cg)
                c.fillEllipse(in: .init(x: 151, y: y + 4, width: 12, height: 12))
            }
        })
        func frame(_ y: Int) -> CGImage { source.cropping(to: CGRect(x: 0, y: y, width: 764, height: 540))! }
        var joiner = try ScrollJoiner(frame(0))
        var current = 0
        for advance in [12, 31, 123, 216, 200, 51, 9, 112, 186, 100] {
            current += advance
            XCTAssertEqual(joiner.append(frame(current)), .added(advance))
        }
        XCTAssertEqual(current, 1040)
        XCTAssertEqual(try Bitmap.encode(joiner.finish()), try Bitmap.encode(source))
    }

    func testEmptyPageIsNotAppended() throws {
        let white = try XCTUnwrap(Bitmap.draw(.init(width: 340, height: 220)) { c in c.setFillColor(Ink.white.cg); c.fill(CGRect(x: 0, y: 0, width: 340, height: 220)) })
        var stitch = try ScrollJoiner(white)
        XCTAssertEqual(stitch.append(white), .same)
        XCTAssertFalse(stitch.hasSteps)
        XCTAssertEqual(stitch.size, white.size)
    }

    func testQRCodeAndText() async throws {
        let phrase = "Framewell local test"
        let qr = try XCTUnwrap(CIFilter(name: "CIQRCodeGenerator", parameters: ["inputMessage": Data(phrase.utf8), "inputCorrectionLevel": "Q"])?.outputImage)
        let enlarged = qr.transformed(by: CGAffineTransform(scaleX: 10, y: 10))
        let symbol = try XCTUnwrap(Bitmap.ci.createCGImage(enlarged, from: enlarged.extent))
        let image = try XCTUnwrap(Bitmap.draw(.init(width: 930, height: 480)) { c in
            c.setFillColor(Ink.white.cg)
            c.fill(CGRect(x: 0, y: 0, width: 930, height: 480))
            c.label("Northstar Project", at: .init(x: 55, y: 135), size: 46, color: Ink.black.cg)
            c.paint(symbol, in: CGRect(origin: CGPoint(x: 555, y: 72), size: symbol.size))
        })
        let result = try await Task.detached { try Bitmap.text(in: image) }.value
        XCTAssertTrue(result.localizedCaseInsensitiveContains("Northstar Project"))
        XCTAssertTrue(result.contains(phrase))
    }

    @MainActor func testSettingsRoundTrip() async throws {
        let name = "app.framewell.tests." + UUID().uuidString
        let prefs = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { prefs.removePersistentDomain(forName: name) }
        let first = Settings(store: prefs)
        first.value.shortcuts["area"] = Shortcut(code: 6, modifiers: 256, key: "Z")
        first.lastArea = LastArea(displayID: 10, rectangle: CGRect(x: 55, y: 10, width: 100, height: 324))
        first.value.previewTime = 20
        first.value.record.maxSize = 1920
        let second = Settings(store: prefs)
        XCTAssertEqual(first.value, second.value)
        XCTAssertEqual(first.lastArea, second.lastArea)
        XCTAssertEqual(second.value.shortcut(.area).display, "⌘Z")
    }

    @MainActor func testMoveResizeAndUndoStayEditableAfterReopen() async throws {
        let files = LibraryFiles(root: URL.temporaryDirectory.appending(path: UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: files.root) }
        let source = try ArtworkTests().sample()
        let item = try files.saveImage(source, kind: .image).0
        let editor = ImageModel(original: source, item: item, files: files, document: Artwork(), pin: { _ in }, recognize: { _ in }, notice: { _ in })
        var mark = Mark(tool: .box, start: .init(x: 10, y: 16), end: .init(x: 20, y: 40))
        mark.resize(handle: 2, to: CGPoint(x: 54, y: 50))
        XCTAssertEqual(mark.rect.width, 44)
        editor.commit { $0.marks.append(mark) }
        editor.selected = mark.id
        editor.move(.init(x: 30, y: 30))
        editor.duplicate()
        XCTAssertEqual(editor.document.marks.count, 2)
        editor.undo()
        let restored = try XCTUnwrap(files.loadEdits(Artwork.self, for: item))
        XCTAssertEqual(restored.marks.first?.rect.origin, .init(x: 40, y: 46))
        editor.redo()
        XCTAssertEqual(editor.document.marks.count, 2)
        XCTAssertEqual(try Bitmap.encode(Bitmap.load(files.source(item))), try Bitmap.encode(source))
    }
}

extension WorkflowTests {
    @MainActor func testLayerRoundTripAndUnusedCleanup() async throws {
        let path = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: path) }
        let files = LibraryFiles(root: path)
        let source = try ArtworkTests().sample()
        let item = try files.saveImage(source, kind: .area).0
        let editor = ImageModel(original: source, item: item, files: files, document: Artwork(), pin: { _ in }, recognize: { _ in }, notice: { _ in })
        let sticker = try XCTUnwrap(Bitmap.draw(CGSize(width: 80, height: 60)) { c in
            c.setFillColor(Ink.teal.cg)
            c.fill(.init(x: 0, y: 0, width: 80, height: 60))
        })
        editor.insert(sticker)
        let id = try XCTUnwrap(editor.mark?.placed?.id)
        editor.duplicate()
        editor.remove()
        let current = try files.artwork(for: item)
        XCTAssertEqual(current.marks.count, 1)
        XCTAssertNotNil(current.marks[0].placed?.pixels)
        let rendered = try current.render(source)
        XCTAssertEqual(try ArtworkTests().pixel(rendered, x: 120, y: 80), try ArtworkTests().pixel(sticker, x: 1, y: 1))
        editor.selected = current.marks[0].id
        editor.remove()
        editor.close()
        XCTAssertFalse(FileManager.default.fileExists(atPath: files.placedImage(id, in: item).path))
    }
}
