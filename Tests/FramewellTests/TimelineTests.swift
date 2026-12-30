import XCTest
@testable import Framewell

final class TimelineTests: XCTestCase {
    func testEffectDragRespectsSpeedAndSourceEdges() {
        var movie = MovieProject(duration: 10)
        movie.clips = [Clip(start: 0, end: 5, rate: 2), Clip(start: 5, end: 10)]
        let span = EffectSpan(project: movie, visible: 1...2, start: 2, end: 4)
        XCTAssertTrue(span.showsStart && span.showsEnd)
        XCTAssertEqual(span.adjusted(.move, timelineDelta: 0.5), 3...5)
        XCTAssertEqual(span.adjusted(.move, timelineDelta: -6), 0...2)
        XCTAssertEqual(span.adjusted(.end, timelineDelta: 1), 2...6)
        XCTAssertEqual(span.adjusted(.start, timelineDelta: -1), 0...4)
        let left = EffectSpan(project: movie, visible: 1...2.5, start: 2, end: 6)
        let right = EffectSpan(project: movie, visible: 2.5...3.5, start: 2, end: 6)
        XCTAssertTrue(left.showsStart && !left.showsEnd)
        XCTAssertTrue(right.showsEnd && !right.showsStart)
        XCTAssertEqual(right.adjusted(.end, timelineDelta: 7), 2...10)
    }

    func testSplitReorderDeleteAndRate() throws {
        var movie = MovieProject(duration: 10)
        XCTAssertNil(movie.split(at: 0.01))
        let right = try XCTUnwrap(movie.split(at: 4))
        XCTAssertEqual(movie.map(4).index, 1)
        movie.clips[1].rate = 2
        XCTAssertEqual(movie.duration, 7)
        XCTAssertEqual(movie.map(5).source, 6)
        movie.clips.swapAt(0, 1)
        XCTAssertEqual(movie.map(1).source, 6)
        XCTAssertEqual(movie.map(3).source, 0)
        XCTAssertEqual(movie.timelineRanges(start: 3, end: 6), [0...1, 6...7])
        let clone = try XCTUnwrap(movie.duplicate(right))
        XCTAssertNotEqual(clone, right)
        XCTAssertEqual(movie.duration, 10)
        movie.remove(right)
        movie.remove(clone)
        movie.remove(movie.clips[0].id)
        XCTAssertEqual(movie.duration, 4)
        XCTAssertTrue(movie.valid)
        XCTAssertEqual(try JSONDecoder().decode(MovieProject.self, from: JSONEncoder().encode(movie)), movie)
    }

    func testClicksAndZoom() throws {
        let a = CGPoint(x: 0.9, y: 0.1)
        let path = PointerTrack(samples: [
            .init(time: 0, point: CGPoint(x: 0.1, y: 0.9)), .init(time: 1, point: a, pressed: true),
            .init(time: 1.1, point: a, pressed: true), .init(time: 1.2, point: a),
            .init(time: 1.4, point: a, pressed: true), .init(time: 1.5, point: a),
            .init(time: 2, point: a, visible: false)
        ])
        XCTAssertEqual(path.clicks.count, 2)
        XCTAssertEqual(path.at(0.5)?.point, CGPoint(x: 0.5, y: 0.5))
        XCTAssertNil(path.at(2.1))
        let movie = MovieProject(duration: 5, pointer: path, options: RecordingOptions())
        XCTAssertEqual(movie.zooms.count, 1)
        XCTAssertEqual(movie.viewport(at: 1, pointer: path).zoom, 1.75)
        let region = movie.region(at: 1, pointer: path)
        XCTAssertEqual(region.maxX, 1, accuracy: 0.0001)
        XCTAssertEqual(region.minY, 0, accuracy: 0.0001)
        XCTAssertTrue(region.contains(a))
        XCTAssertEqual(movie.viewport(at: 4, pointer: path).zoom, 1)
    }
}
