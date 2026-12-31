#if DEBUG
import AppKit

extension Inspection {
    /// This gallery exists only below the private, disposable diagnostics URL.
    static func historySamples(at folder: URL, output: URL, settings: Settings, annotated: CGImage) async throws {
        let library = Library(LibraryFiles(root: folder.appendingPathComponent("Gallery")))
        guard let video = Bundle.main.url(forResource: "Walkthrough", withExtension: "framewell")?.appendingPathComponent("Source.mp4")
        else { throw UserFailure("Missing gallery resources") }
        func date(_ hour: Int, _ minute: Int, yesterday: Bool = false) -> Date {
            let calendar = Calendar.current
            let today = calendar.startOfDay(for: Date())
            let day = calendar.date(byAdding: .day, value: yesterday ? -1 : 0, to: today)!
            return calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day)!
        }
        func add(_ image: CGImage, _ kind: CaptureKind, _ title: String, _ time: Date) throws {
            let (item, _) = try library.files.saveImage(image, kind: kind, title: title, date: time)
            library.add(item)
        }
        let code = Bitmap.draw(.init(width: 1280, height: 800)) { c in
            c.setFillColor(Ink(0x191B26).cg)
            c.fill(CGRect(x: 0, y: 0, width: 1280, height: 800))
            c.setFillColor(Ink(0x282B37).cg)
            c.fill(CGRect(x: 0, y: 0, width: 1280, height: 77))
            for (i, color) in [0xFC665D, 0xFFBA41, 0x4CD16F].enumerated() {
                c.setFillColor(Ink(color).cg)
                c.fillEllipse(in: CGRect(x: 34 + i * 36, y: 28, width: 22, height: 22))
            }
            c.label("Launch.swift", at: .init(x: 640, y: 38), size: 26, color: Ink(0xE0E3EA).cg, centered: true)
            let rows = ["import SwiftUI", "", "struct Launch: View {", "    let friday: Date", "    var body: some View {",
                        "        VStack {", "            Countdown(to: friday)", "            InviteButton()", "        }", "    }", "}"]
            let inks = [0xE494CD, 0, 0x79C7EF, 0xE4E0FC, 0xE4E0FC, 0xADAEFF, 0xEEC090, 0x98BAFF, 0xE4E0FC, 0xE4E0FC, 0xE4E0FC]
            for (i, line) in rows.enumerated() {
                c.label("\(i+1)", at: .init(x: 46, y: 126 + 58 * i), size: 29, color: Ink(0x777C9B).cg, bold: false)
                c.label(line, at: .init(x: 144, y: 118 + 58 * i), size: 37, color: Ink(inks[i]).cg, bold: false)
            }
        }!
        let chart = try SamplePages.chart(), poster = try SamplePages.poster(), order = try SamplePages.order()
        var launch = Artwork()
        launch.style.set(.dawn)
        launch.style.padding = 9
        launch.style.corner = 1.2
        let detail = chart.cropping(to: CGRect(x: 700, y: 180, width: 900, height: 562))!
        let scrolling = Bitmap.draw(.init(width: 1440, height: 2700)) { c in
            for (i, page) in [order, chart, try! SamplePages.calendar(.closed)].enumerated() {
                c.paint(page, in: .init(x: 0, y: 900 * i, width: 1440, height: 900))
            }
        }!
        library.add(try await library.files.saveMovie(video, title: "Launch week", date: date(11, 42)))
        try add(launch.render(chart), .window, "Listeners", date(10, 17))
        try add(annotated, .window, "Order 20418", date(9, 26))
        try add(poster, .area, "Poster for the door", date(17, 27, yesterday: true))
        try add(detail, .area, "Chart detail", date(16, 58, yesterday: true))
        try add(code, .area, "Launch.swift", date(15, 11, yesterday: true))
        try add(scrolling, .scrolling, "Weekly report", date(14, 0, yesterday: true))
        try await snapshot(HistoryView(library: library, settings: settings, actions: noActions, capture: {}, record: {}, open: {}, preferences: {}),
                           "History", HistoryView.size.width, HistoryView.size.height, output)
        try await snapshot(HistoryView(library: library, settings: settings, actions: noActions, capture: {}, record: {}, open: {}, preferences: {}),
                           "History-Dark", HistoryView.size.width, HistoryView.size.height, output, dark: true)
        try await snapshot(HistoryView(library: library, settings: settings, actions: noActions, capture: {}, record: {}, open: {}, preferences: {}, layout: .list),
                           "History-Compact", 690, 430, output)
        try await snapshot(HistoryView(library: library, settings: settings, actions: noActions, capture: {}, record: {}, open: {}, preferences: {}),
                           "History-Short", 865, 430, output, dark: true)
    }
}
#endif
