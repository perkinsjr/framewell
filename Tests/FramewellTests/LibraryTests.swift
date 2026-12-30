import XCTest
@testable import Framewell

final class LibraryTests: XCTestCase {
    @MainActor func testRetentionAndSeparateCopies() async throws {
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let files = LibraryFiles(root: root.appending(path: "Private"))
        let image = try XCTUnwrap(Bitmap.draw(.init(width: 32, height: 24)) { $0.fill(.init(x: 0, y: 0, width: 10, height: 10)) })
        let now = Date()
        let old = try files.saveImage(image, kind: .area, date: now.addingTimeInterval(-7 * 86400)).0
        let new = try files.saveImage(image, kind: .window, date: now.addingTimeInterval(-7 * 86400 + 1)).0
        let copy = try files.autoSave(old, in: root)
        let another = try files.autoSave(old, in: root)
        XCTAssertNotEqual(another, copy)
        let library = Library(files)
        library.retain(old)
        try library.load(days: 7, now: now)
        XCTAssertEqual(library.items, [new, old])
        XCTAssertThrowsError(try library.remove(old))
        library.release(old)
        try library.prune(days: 7, now: now)
        XCTAssertEqual(library.items, [new])
        XCTAssertFalse(FileManager.default.fileExists(atPath: files.folder(old).path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: copy.path))
        try library.rename(new, to: "Reference")
        XCTAssertEqual(try files.read().first?.title, "Reference")
        let size = try Bitmap.load(files.source(new)).size
        XCTAssertEqual(size, image.size)
    }

    func testPreferences() {
        let prefs = Preferences()
        XCTAssertTrue(prefs.copy && prefs.preview)
        XCTAssertEqual(prefs.days, 7)
        XCTAssertFalse(prefs.autoSave || prefs.record.mic || prefs.record.macAudio)
        let keys = CaptureAction.allCases.map { prefs.shortcut($0).display }
        XCTAssertEqual(Set(keys).count, keys.count)
        XCTAssertTrue(keys.allSatisfy { $0.hasPrefix("⌃⌥") })
    }
}
