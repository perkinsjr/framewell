#if DEBUG
import AppKit
import SwiftUI

/// Pictures and films of the real app for the website and README. Run
/// --inspect <folder> --with-windows --active --site --screens Video-Editor.
extension Inspection {
    /// Offscreen windows are never key, so paint the window buttons the way
    /// they look in front.
    static func lightButtons(_ image: CGImage, scale: CGFloat) -> CGImage? {
        Bitmap.draw(image.size) { c in
            c.paint(image, in: image.size.rect)
            for (i, color) in [0xFF5F57, 0xFEBC2E, 0x28C840].enumerated() {
                c.setFillColor(Ink(color).cg)
                c.fillEllipse(in: CGRect(x: (26 + CGFloat(i) * 20 - 6.5) * scale, y: (26 - 6.5) * scale, width: 13 * scale, height: 13 * scale))
            }
        }
    }

    static func siteAssets(studio: StudioModel, recipe: MoviePipeline, folder: URL) async throws {
        let order = try SamplePages.order(), chart = try SamplePages.chart()
        var marked = Artwork()
        marked.marks = SamplePages.marks()
        var launch = Artwork()
        launch.style.set(.dawn)
        launch.style.padding = 9
        launch.style.corner = 1.2
        for (name, image) in [("plain", order), ("order", try marked.render(order)), ("chart", chart), ("launch", try launch.render(chart)),
                              ("closed", try SamplePages.calendar(.closed)), ("open", try SamplePages.calendar(.open))] {
            try Bitmap.encode(image).write(to: folder.appendingPathComponent("site-\(name).png"))
        }

        // The same recording exported twice: untouched, then with its zooms.
        for zoomed in [false, true] {
            var project = studio.project
            project.overlays = []
            if !zoomed { project.zooms = [] }
            let movie = try await MoviePipeline.make(source: studio.source, project: project, pointer: studio.pointer, edge: 1600, fps: 30)
            try await movie.export(to: folder.appendingPathComponent(zoomed ? "site-zoomed.mp4" : "site-raw.mp4"), options: VideoExportOptions()) { _ in }
        }
        if CommandLine.arguments.contains("--no-film") { return }

        // Step the real editor through its own preview, a frame at a time.
        let size = CGSize(width: 1210, height: 756)
        let window = WindowHub.makeWindow(id: "edit-movie", title: "Launch week", size: size, resizable: true, body: StudioView(model: studio))
        window.appearance = NSAppearance(named: .darkAqua)
        window.setFrameOrigin(CGPoint(x: -25000, y: -25000))
        window.orderBack(nil)
        defer { window.close() }
        guard let frame = window.contentView?.superview else { throw UserFailure("No native window frame") }
        let parts = folder.appendingPathComponent("frames")
        try FileManager.default.createDirectory(at: parts, withIntermediateDirectories: true)
        let count = Int(SamplePages.duration * 30)
        for i in 0..<count {
            let time = Double(i) / 30
            studio.previewImage = try await recipe.still(at: time)
            studio.position = time
            try await Task.sleep(for: .milliseconds(i == 0 ? 500 : 12))
            window.displayIfNeeded()
            guard let rep = frame.bitmapImageRepForCachingDisplay(in: frame.bounds) else { throw UserFailure("No frame \(i)") }
            frame.cacheDisplay(in: frame.bounds, to: rep)
            guard let shot = rep.cgImage, let lit = lightButtons(shot, scale: CGFloat(shot.width) / size.width) else { throw UserFailure("No frame \(i)") }
            try Bitmap.encode(lit, type: .jpeg).write(to: parts.appendingPathComponent(String(format: "%04d.jpg", i)))
        }
        log("\(count) editor frames")
    }
}
#endif
