import XCTest
import AppKit
import SwiftUI
@testable import Framewell

final class InterfaceTests: XCTestCase {
    func testSampleCropMovesWithoutResizingAndAllEightHandlesClamp() {
        let crop = SampleCrop()
        let bounds = SampleCrop.limits
        let origin = crop.rect.origin
        let delta = CGPoint(x: 1_000, y: 1_000)
        let moved = crop.adjusted(from: crop.rect.center, by: delta, radius: 10)
        XCTAssertEqual(moved.rect.size, crop.rect.size)
        XCTAssertEqual(moved.rect.end, bounds.end)
        XCTAssertEqual(moved.adjusted(from: moved.rect.center, by: delta * -1, radius: 10).rect.origin, bounds.origin)
        for x in [origin.x, crop.rect.midX, crop.rect.maxX] {
            for y in [origin.y, crop.rect.midY, crop.rect.maxY] {
                let point = CGPoint(x: x, y: y)
                guard point != crop.rect.center else { continue }
                let inward = CGPoint(x: x == origin.x ? 2_000 : -2_000, y: y == origin.y ? 2_000 : -2_000)
                let small = crop.adjusted(from: point, by: inward, radius: 10).rect
                let large = crop.adjusted(from: point, by: inward * -1, radius: 10).rect
                XCTAssertTrue(bounds.contains(small))
                XCTAssertTrue(bounds.contains(large))
                XCTAssertEqual(small.size.width, x == crop.rect.midX ? crop.rect.width : SampleCrop.minimum.width)
                XCTAssertEqual(small.size.height, y == crop.rect.midY ? crop.rect.height : SampleCrop.minimum.height)
                XCTAssertEqual(large.maxX, x == crop.rect.maxX ? bounds.maxX : crop.rect.maxX)
                XCTAssertEqual(large.maxY, y == crop.rect.maxY ? bounds.maxY : crop.rect.maxY)
                XCTAssertEqual(large.origin.x, x == origin.x ? bounds.minX : origin.x)
                XCTAssertEqual(large.origin.y, y == origin.y ? bounds.minY : origin.y)
            }
        }
    }

    func testSampleCropUsesSourcePixelsAndRejectsAnUnrelatedImage() throws {
        let size = SampleCrop.photo
        let crop = SampleCrop()
        let original = try XCTUnwrap(Bitmap.draw(size) { c in
            c.setFillColor(Ink.white.cg)
            c.fill(size.rect)
            c.setFillColor(Ink.black.cg)
            c.fill(crop.rect)
        })
        let result = try XCTUnwrap(crop.crop(original))
        XCTAssertEqual(result.size, crop.rect.size)
        let pixels = ArtworkTests()
        XCTAssertEqual(try pixels.pixel(result, x: 0, y: 0), try pixels.pixel(original, x: 614, y: 125))
        XCTAssertEqual(try pixels.pixel(result, x: 799, y: 563), try pixels.pixel(original, x: 1413, y: 688))
        XCTAssertNil(crop.crop(result))
        XCTAssertNil(SampleCrop(rect: size.rect).crop(original))
    }

    func testCaptureFiltersKeepTypesAndSearchTermsTogether() {
        let size = CGSize(width: 1440, height: 900)
        let screenshot = Capture(title: "Launch Checklist", kind: .window, size: size)
        let scrolling = Capture(title: "Notes", kind: .scrolling, size: CGSize(width: 1280, height: 3600))
        let movie = Capture(title: "Walkthrough", kind: .movie, size: size, duration: 4.6, ext: "mp4")
        XCTAssertTrue(HistoryFilter.all.matches(screenshot, search: "  CHECKlist\n"))
        XCTAssertTrue(HistoryFilter.shots.matches(screenshot, search: "1440x900"))
        XCTAssertTrue(HistoryFilter.shots.matches(screenshot, search: "1440 × 900"))
        XCTAssertTrue(HistoryFilter.shots.matches(screenshot, search: "1440 X 900"))
        XCTAssertTrue(HistoryFilter.shots.matches(screenshot, search: "1440×900"))
        XCTAssertTrue(HistoryFilter.shots.matches(scrolling, search: "scroll"))
        XCTAssertTrue(HistoryFilter.long.matches(scrolling, search: "3600"))
        XCTAssertFalse(HistoryFilter.long.matches(screenshot, search: "Window"))
        XCTAssertFalse(HistoryFilter.shots.matches(movie, search: "Walkthrough"))
        XCTAssertTrue(HistoryFilter.videos.matches(movie, search: "recording"))
        XCTAssertFalse(HistoryFilter.videos.matches(movie, search: "1920"))
    }

    @MainActor func testMenuNavigationSkipsRepeatUntilThereIsAnArea() async {
        let firstRun = CaptureNavigation(canRepeat: false)
        XCTAssertNil(firstRun.selected)
        XCTAssertFalse(firstRun.actions.contains(.repeatArea))
        firstRun.move(-1)
        XCTAssertEqual(firstRun.selected, .history)
        firstRun.move(1)
        XCTAssertEqual(firstRun.selected, .area)
        let repeatable = CaptureNavigation(canRepeat: true)
        XCTAssertEqual(Set(repeatable.actions), Set(CaptureAction.allCases))
        XCTAssertEqual(repeatable.actions.count, Set(repeatable.actions).count)
        for action in repeatable.actions {
            repeatable.move(1)
            XCTAssertEqual(repeatable.selected, action)
        }
        repeatable.move(-1)
        XCTAssertEqual(repeatable.selected, .repeatArea)
    }

    @MainActor func testPreviewDimensionsPreserveAspectWithinBounds() async {
        let innerWidth = CapturePreview.width - 14
        XCTAssertEqual(CapturePreview.height(for: CGSize(width: 1200, height: 750)), (innerWidth / 1.6).rounded() + 54)
        XCTAssertEqual(CapturePreview.height(for: CGSize(width: 360, height: 24000)), 262)
        XCTAssertEqual(CapturePreview.height(for: CGSize(width: 24000, height: 320)), 163)
    }

    func testSelectionDimensionsDoNotOverlapTheRecordingHint() throws {
        for height in [320, 563, 768, 1080] {
            let bounds = CGRect(x: 0, y: 0, width: 900, height: height)
            for top in [0, 28, 68, 69, 71, 100] {
                for bottom in [0, 45, 60, 62, 101] {
                    let rect = CGRect(x: 50, y: top, width: 800, height: height - top - bottom)
                    for pointer in [rect.origin, rect.center, rect.end] {
                        let positions = CaptureOverlay.badgeCenters(in: bounds, selection: rect, pointer: pointer)
                        let y = try XCTUnwrap(positions.size)
                        XCTAssertGreaterThanOrEqual(abs(positions.hint - y), 44)
                        for center in [positions.hint, y] {
                            XCTAssertGreaterThanOrEqual(center, 50)
                            XCTAssertLessThanOrEqual(center, bounds.height - 26)
                        }
                    }
                }
            }
        }
    }

    func testTimesAcceptDecimalSecondsAndRoundTripClockLabels() throws {
        XCTAssertEqual(TimeEntry.parse(" 5.5 "), 5.5)
        XCTAssertEqual(TimeEntry.parse("0:00,04"), 0.04)
        XCTAssertEqual(TimeEntry.parse("1:03:30.50"), 3810.5)
        XCTAssertEqual(TimeEntry.parse("136:09"), 8169)
        for t in [0.0, 0.01, 0.05, 2.75, 8.25, 59.99, 60, 901.11, 3600, 7262.87] {
            XCTAssertEqual(try XCTUnwrap(TimeEntry.parse(t.clock(fraction: true))), t, accuracy: 0.000001)
        }
        for invalid in ["", "2:", ":1", "1:2:3:4", "1e3", "-1", "+1", "NaN", "1.2:00", "2:60", "1:65:20", "00:10s", "1.5.2"] {
            XCTAssertNil(TimeEntry.parse(invalid), invalid)
        }
    }

    func testTimelineRulerUsesStableIntervalsAndClampsScrollAtBothEnds() {
        let standard = TimelineRuler(duration: 8.5, width: 794)
        XCTAssertEqual(standard.interval, 1)
        XCTAssertEqual(standard.offset(time: 4, viewport: 822), 0)
        let zoom = TimelineRuler(duration: 8.5, width: 3400)
        XCTAssertEqual(zoom.interval, 0.2)
        XCTAssertEqual(zoom.offset(time: 4.25, viewport: 800), 1314)
        XCTAssertEqual(zoom.offset(time: -1, viewport: 800), 0)
        XCTAssertEqual(zoom.offset(time: 20, viewport: 800), 2628)
        for time in [0.034, 0.28, 15, 680, 4532, 50000, 260000] {
            let ruler = TimelineRuler(duration: time, width: 900)
            XCTAssertGreaterThan(ruler.interval, 0)
            XCTAssertGreaterThan(ruler.minorCount, 0)
            XCTAssertGreaterThanOrEqual(ruler.interval / time * ruler.width, 68)
        }
    }

    @MainActor func testFrameArtworkRemainsInsideItsBoundsWhenMoving() async {
        for (width, height, count) in [(23, 18, 3), (35, 25, 4), (55, 39, 6), (74, 48, 7), (267, 169, 15)] {
            let size = CGSize(width: width, height: height)
            let stroke = max(1.65, size.width * 0.01227)
            for lean: CGFloat in [-1, 0, 1] {
                let paths = FrameFan.outlines(size, count: count, lean: lean)
                XCTAssertEqual(paths.count, count)
                for path in paths {
                    let extents = path.boundingBoxOfPath.insetBy(dx: -stroke / 2, dy: -stroke / 2)
                    XCTAssertTrue(size.rect.contains(extents), "Artwork cropped at \(size) and \(lean): \(extents)")
                }
            }
        }
        XCTAssertTrue(FrameFan.statusIcon().isTemplate)
    }

    @MainActor func testInterfaceTextHasContrastInBothAppearances() async {
        for scheme in [ColorScheme.light, .dark] {
            var environment = EnvironmentValues()
            environment.colorScheme = scheme
            func luminance(_ color: Color) -> Float {
                let rgb = color.resolve(in: environment)
                XCTAssertEqual(rgb.opacity, 1)
                return 0.2126 * rgb.linearRed + 0.7152 * rgb.linearGreen + 0.0722 * rgb.linearBlue
            }
            XCTAssertEqual(luminance(.ink) < luminance(.panel), scheme == .light)
            for (text, background) in [(Color.ink, Color.panel), (.quiet, .panel), (.brand, .panel),
                                       (.brand, .surface), (.white, .cobalt), (.ember, .panel), (.iris, .panel)] {
                let a = luminance(text), b = luminance(background)
                let ratio = (max(a, b) + 0.05) / (min(a, b) + 0.05)
                XCTAssertGreaterThanOrEqual(ratio, 4.5, "\(scheme), \(text) on \(background)")
            }
        }
    }

    func testNewCanvasesStartPlainAndKeepLegacyPrintsOutOfThePicker() {
        XCTAssertEqual(Artwork().style.background, .none)
        XCTAssertEqual(MovieProject(duration: 3).frame.background, .none)
        XCTAssertEqual(Background.featured, [.poppy, .iris, .blueprint, .vermilion])
        let presets = Background.featured + Background.swatches
        XCTAssertEqual(presets.count, Set(presets).count)
        XCTAssertEqual(Set(Background.allCases).subtracting(presets), [.headlands, .afterglow])
    }

    func testArtPresetsKeepNamesAndExportAreaInEditableFiles() throws {
        for background in Background.featured + [.headlands, .afterglow] {
            var doc = Artwork()
            doc.style.set(background)
            doc.style.format = .portrait
            let stored = try JSONEncoder().encode(doc)
            let recovered = try JSONDecoder().decode(Artwork.self, from: stored)
            XCTAssertEqual(recovered.style.background, background)
            let image = try ArtworkTests().sample()
            let rendered = try recovered.render(image)
            XCTAssertEqual(rendered.size, doc.outputSize(image.size))
            XCTAssertEqual(try ArtworkTests().pixel(rendered, x: 2, y: 2).last, 255)
        }
    }

    func testCursorChoicesMatchTheRendererAndCustomColorLabel() throws {
        var cursor = CursorStyle()
        cursor.tint = Ink(0x2DBB9F)
        XCTAssertEqual(cursor.tint.hex, "#2DBB9F")
        var rendered = Set<Data>()
        for shape in CursorShape.allCases {
            cursor.shape = shape
            let image = try XCTUnwrap(MovieRenderer.pointerBitmap(cursor))
            XCTAssertEqual(image.size, CGSize(width: 120, height: 144))
            rendered.insert(try Bitmap.encode(image))
        }
        XCTAssertEqual(rendered.count, CursorShape.allCases.count)
    }

    #if DEBUG || FRAMEWELL_TEST_MEDIA
    @MainActor func testMovingFocusVisitsSelectedZoomWithoutLosingCropOrUndo() async throws {
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let files = LibraryFiles(root: root.appendingPathComponent("History"))
        try files.prepare()
        let url = root.appendingPathComponent("Test.mp4")
        let size = CGSize(width: 640, height: 360)
        try await Fixture.movie(url, size: size) { c, _ in c.setFillColor(Ink.teal.cg); c.fill(size.rect) }
        let item = try await files.saveMovie(url)
        let asset = try await VideoAsset.open(files.source(item))
        var project = MovieProject(duration: asset.duration)
        project.crop = .init(x: 0.2, y: 0.1, width: 0.65, height: 0.8)
        project.zooms = [ZoomCue(start: 0.6, end: 1.8, center: .init(x: 0.6, y: 0.44), factor: 2, followsPointer: true)]
        let editor = StudioModel(item: item, files: files, source: asset, pointer: .init(), project: project, notice: { _ in }, still: { _ in })
        defer { editor.close() }
        editor.panel = .zoom
        editor.setZoomFocus(.init(x: 0.36, y: 0.49))
        XCTAssertEqual(editor.position, 1.2, accuracy: 0.00001)
        let cue = try XCTUnwrap(editor.zoom)
        XCTAssertFalse(cue.followsPointer)
        XCTAssertEqual(cue.center, .init(x: 0.36, y: 0.49))
        let region = editor.project.region(at: editor.sourceTime, pointer: .init())
        XCTAssertTrue(project.crop.contains(region))
        XCTAssertEqual(region.width, 0.325, accuracy: 0.00001)
        XCTAssertEqual(try files.loadEdits(MovieProject.self, for: item), editor.project)
        editor.undo()
        XCTAssertEqual(editor.project, project)
        editor.setZoomFocus(.init(x: -0.4, y: 3))
        XCTAssertEqual(editor.zoom?.center, .init(x: 0, y: 1))
    }
    #endif
}
