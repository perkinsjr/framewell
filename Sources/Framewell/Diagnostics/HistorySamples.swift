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
        let poster = Bitmap.draw(.init(width: 1520, height: 960)) { c in
            let black = Ink(0x161410).cg
            c.setFillColor(Ink(0xFF6235).cg)
            c.fill(.init(x: 0, y: 0, width: 1520, height: 960))
            c.label("Forma", at: .init(x: 55, y: 26), size: 244, color: black)
            c.label("S O U N D    /    2 6", at: .init(x: 72, y: 318), size: 30, color: black)
            c.translateBy(x: 1240, y: 753)
            c.setFillColor(black)
            for _ in 0..<27 {
                c.rotate(by: 2 * .pi / 27)
                c.fillEllipse(in: CGRect(x: -45, y: -666, width: 92, height: 514))
            }
        }!
        let study = Bitmap.draw(.init(width: 3200, height: 2000)) { c in
            c.setFillColor(Ink(0x173FEA).cg)
            c.fill(.init(x: 0, y: 0, width: 3200, height: 2000))
            c.translateBy(x: 1600, y: 1000)
            c.setStrokeColor(Ink(0xF7F6F1).cg)
            c.setLineWidth(23)
            for i in 0..<28 {
                c.rotate(by: .pi / 28)
                let radius = 540 + CGFloat(i) * 9
                c.strokeEllipse(in: .init(x: -1440, y: -radius, width: 2880, height: 2 * radius))
            }
        }!
        let code = Bitmap.draw(.init(width: 1280, height: 800)) { c in
            c.setFillColor(Ink(0x191B26).cg)
            c.fill(CGRect(x: 0, y: 0, width: 1280, height: 800))
            c.setFillColor(Ink(0x282B37).cg)
            c.fill(CGRect(x: 0, y: 0, width: 1280, height: 77))
            for (i, color) in [0xFC665D, 0xFFBA41, 0x4CD16F].enumerated() {
                c.setFillColor(Ink(color).cg)
                c.fillEllipse(in: CGRect(x: 34 + i * 36, y: 28, width: 22, height: 22))
            }
            c.label("MapView.swift", at: .init(x: 640, y: 38), size: 26, color: Ink(0xE0E3EA).cg, centered: true)
            let rows = ["import SwiftUI", "import MapKit", "", "struct MapView: View {", "    var body: some View {",
                        "        Map {", "            Marker(\"Cove\", coordinate: bay)", "        }", "        .mapStyle(.imagery)", "    }", "}"]
            let inks = [0xE494CD, 0xE494CD, 0, 0x79C7EF, 0xE4E0FC, 0xADAEFF, 0xEEC090, 0xE4E0FC, 0x98BAFF, 0xE4E0FC, 0xE4E0FC]
            for (i, line) in rows.enumerated() {
                c.label("\(i+1)", at: .init(x: 46, y: 126 + 58 * i), size: 29, color: Ink(0x777C9B).cg, bold: false)
                c.label(line, at: .init(x: 144, y: 118 + 58 * i), size: 37, color: Ink(inks[i]).cg, bold: false)
            }
        }!
        let swatch = Bitmap.draw(.init(width: 1440, height: 900)) { c in
            c.setFillColor(Ink(0xF7F2E8).cg)
            c.fill(CGRect(x: 0, y: 0, width: 1440, height: 900))
            c.label("Studio   /   Color", at: .init(x: 84, y: 72), size: 31, color: Ink(0x544943).cg)
            c.label("05", at: .init(x: 1290, y: 72), size: 31, color: Ink(0x544943).cg)
            c.label("Studio palette", at: .init(x: 75, y: 194), size: 120, color: Ink(0x443833).cg)
            for (i, color) in [0x171B3B,0x254CEC,0xF5B5B8,0xFF6634,0xF0C540].enumerated() {
                let x: CGFloat = 84 + 257 * CGFloat(i)
                c.setFillColor(Ink(color).cg)
                c.rounded(CGRect(x: x, y: 410, width: 239, height: 302), 22)
                c.fillPath()
                c.label(["Midnight","Cobalt","Rose","Flame","Saffron"][i], at: .init(x: x, y: 745), size: 33, color: Ink(0x544943).cg)
            }
        }!
        let scrolling = Bitmap.draw(.init(width: 1440, height: 3010)) { c in
            c.paint(poster, in: .init(x: 0, y: 0, width: 1440, height: 910))
            c.paint(swatch, in: .init(x: 0, y: 910, width: 1440, height: 900))
            c.paint(study, in: .init(x: 0, y: 1810, width: 1440, height: 1200))
        }!
        try add(annotated, .window, "Folia", date(11, 42))
        library.add(try await library.files.saveMovie(video, title: "Folia walkthrough", date: date(10, 17)))
        try add(code, .area, "Map view", date(9, 26))
        try add(swatch, .area, "Color study", date(17, 27, yesterday: true))
        try add(BrandAssets.iris ?? study, .screen, "Bearded iris", date(16, 58, yesterday: true))
        try add(poster, .window, "Forma poster", date(15, 11, yesterday: true))
        try add(scrolling, .scrolling, "Studio archive", date(14, 0, yesterday: true))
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
