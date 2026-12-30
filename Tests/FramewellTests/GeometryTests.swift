import XCTest
@testable import Framewell

final class GeometryTests: XCTestCase {
    func testCoordinates() {
        let display = CGRect(x: -1920, y: -120, width: 1920, height: 1080)
        let selection = CGRect(x: -1820, y: 200, width: 310, height: 160)
        XCTAssertEqual(selection.localCaptureRect(on: display), CGRect(x: 100, y: 600, width: 310, height: 160))
        XCTAssertEqual(display.localCaptureRect(on: display), display.size.rect)
    }
}
