import AppKit
import AVFoundation
import UniformTypeIdentifiers

enum CaptureKind: String, Codable, CaseIterable {
    case area = "Area", window = "Window", screen = "Display", scrolling = "Scrolling", image = "Image", movie = "Recording"
    var icon: String {
        switch self {
        case .area: return "viewfinder"
        case .window: return "macwindow"
        case .screen: return "display"
        case .scrolling: return "arrow.up.and.down.square"
        case .image: return "photo"
        case .movie: return "film"
        }
    }
}

struct Capture: Identifiable, Codable, Equatable, Hashable {
    let id: UUID
    let date: Date
    var title: String
    let kind: CaptureKind
    let width: Int
    let height: Int
    let duration: Double
    let fileName: String
    var isVideo: Bool { kind == .movie }
    var dimensions: String { "\(width) × \(height)" }

    init(id: UUID = UUID(), date: Date = Date(), title: String? = nil, kind: CaptureKind, size: CGSize, duration: Double = 0, ext: String = "png") {
        self.id = id
        self.date = date
        self.kind = kind
        width = Int(size.width)
        height = Int(size.height)
        self.duration = duration
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        let name = "\(kind == .movie ? "Recording" : "Screenshot") \(formatter.string(from: date))"
        self.title = title?.isEmpty == false ? title! : name
        fileName = name + "." + ext
    }
}

struct LibraryFiles {
    let root: URL
    static var standard: LibraryFiles {
        LibraryFiles(root: URL.applicationSupportDirectory.appending(path: "Framewell/Library", directoryHint: .isDirectory))
    }
    func folder(_ capture: Capture) -> URL { root.appendingPathComponent(capture.id.uuidString, isDirectory: true) }
    func source(_ capture: Capture) -> URL { folder(capture).appendingPathComponent(capture.fileName) }
    func thumbnail(_ capture: Capture) -> URL { folder(capture).appendingPathComponent("Preview.jpg") }
    func edits(_ capture: Capture) -> URL { folder(capture).appendingPathComponent("Edits.json") }
    func pointer(_ capture: Capture) -> URL { folder(capture).appendingPathComponent("Pointer.json") }
    func manifest(_ capture: Capture) -> URL { folder(capture).appendingPathComponent("Info.json") }
    private var fm: FileManager { .default }

    func prepare() throws {
        try fm.createDirectory(at: root, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        var url = root
        var options = URLResourceValues()
        options.isExcludedFromBackup = true
        try? url.setResourceValues(options)
    }

    func read() throws -> [Capture] {
        try prepare()
        let entries = try fm.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey], options: [.skipsHiddenFiles])
        return entries.compactMap { url -> Capture? in
            guard let id = UUID(uuidString: url.lastPathComponent),
                  let keys = try? url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey]),
                  keys.isDirectory == true, keys.isSymbolicLink != true,
                  let data = try? Data(contentsOf: url.appendingPathComponent("Info.json")),
                  let capture = try? JSONDecoder().decode(Capture.self, from: data), capture.id == id,
                  capture.fileName == (capture.fileName as NSString).lastPathComponent, !capture.fileName.hasPrefix("."),
                  fm.fileExists(atPath: source(capture).path) else { return nil }
            return capture
        }.sorted { $0.date > $1.date }
    }

    func rename(_ capture: Capture) throws {
        try JSONEncoder().encode(capture).write(to: manifest(capture), options: .atomic)
    }

    func saveImage(_ image: CGImage, kind: CaptureKind, title: String? = nil, date: Date = Date()) throws -> (Capture, Data) {
        let capture = Capture(date: date, title: title, kind: kind, size: image.size)
        let data = try Bitmap.encode(image)
        try write(capture, preview: image) { try data.write(to: source(capture), options: .atomic) }
        return (capture, data)
    }

    func saveMovie(_ url: URL, title: String? = nil, pointerData: Data? = nil, options: RecordingOptions? = nil, id: UUID = UUID(), date: Date = Date()) async throws -> Capture {
        let asset = AVURLAsset(url: url)
        let duration = try await asset.load(.duration).seconds
        guard duration.isFinite, duration > 0, let track = try await asset.loadTracks(withMediaType: .video).first else {
            throw UserFailure("This file has no playable video track.")
        }
        let size = try await track.load(.naturalSize)
        let transform = try await track.load(.preferredTransform)
        let visible = size.rect.applying(transform).standardized.size
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = .init(width: 720, height: 720)
        let preview = try await generator.image(at: .zero).image
        let item = Capture(id: id, date: date, title: title, kind: .movie, size: visible, duration: duration, ext: url.pathExtension)
        try write(item, preview: preview) {
            try fm.copyItem(at: url, to: source(item))
            if let pointerData { try pointerData.write(to: pointer(item), options: .atomic) }
            if let options {
                try JSONEncoder().encode(options).write(to: folder(item).appendingPathComponent("Recording.json"), options: .atomic)
            }
        }
        return item
    }

    func recordingOptions(_ item: Capture) -> RecordingOptions? {
        try? JSONDecoder().decode(RecordingOptions.self, from: Data(contentsOf: folder(item).appendingPathComponent("Recording.json")))
    }

    private func write(_ item: Capture, preview: CGImage, source: () throws -> Void) throws {
        try prepare()
        try fm.createDirectory(at: folder(item), withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        do {
            try source()
            try Bitmap.encode(Bitmap.thumbnail(preview), type: .jpeg).write(to: thumbnail(item), options: .atomic)
            try rename(item)
        } catch {
            try? fm.removeItem(at: folder(item))
            throw error
        }
    }

    func saveEdits<T: Encodable>(_ value: T, for capture: Capture) throws {
        try JSONEncoder().encode(value).write(to: edits(capture), options: .atomic)
    }
    func loadEdits<T: Decodable>(_ type: T.Type, for capture: Capture) throws -> T? {
        guard fm.fileExists(atPath: edits(capture).path) else { return nil }
        return try JSONDecoder().decode(type, from: Data(contentsOf: edits(capture)))
    }

    func placedImage(_ id: UUID, in capture: Capture) -> URL {
        folder(capture).appendingPathComponent("Layer-" + id.uuidString + ".png")
    }

    func artwork(for capture: Capture) throws -> Artwork {
        var doc = try loadEdits(Artwork.self, for: capture) ?? Artwork()
        for i in doc.marks.indices {
            if let id = doc.marks[i].placed?.id {
                let image = try Bitmap.load(placedImage(id, in: capture))
                doc.marks[i].placed?.pixels = image
            }
        }
        return doc
    }

    func remove(_ capture: Capture) throws {
        if fm.fileExists(atPath: folder(capture).path) { try fm.removeItem(at: folder(capture)) }
    }

    func autoSave(_ capture: Capture, in directory: URL) throws -> URL {
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent(capture.fileName)
        var target = url
        var n = 2
        while fm.fileExists(atPath: target.path) {
            target = directory.appendingPathComponent(url.deletingPathExtension().lastPathComponent + " \(n)").appendingPathExtension(url.pathExtension)
            n += 1
        }
        try fm.copyItem(at: source(capture), to: target)
        return target
    }
}

@MainActor
final class Library: ObservableObject {
    let files: LibraryFiles
    @Published private(set) var items: [Capture] = []
    private var pins = [UUID: Int]()

    init(_ files: LibraryFiles = .standard) { self.files = files }

    func load(days: Int, now: Date = Date()) throws {
        items = try files.read()
        try prune(days: days, now: now)
    }

    func add(_ item: Capture) {
        let index = items.firstIndex { $0.date < item.date } ?? items.count
        items.insert(item, at: index)
    }

    func rename(_ item: Capture, to name: String) throws {
        guard let i = items.firstIndex(where: { $0.id == item.id }) else { return }
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        var row = items[i]
        row.title = name
        try files.rename(row)
        items[i] = row
    }

    // An editor or a running export owns a temporary lease on its original.
    func retain(_ item: Capture) { pins[item.id, default: 0] += 1 }
    func release(_ item: Capture) { pins[item.id] = max((pins[item.id] ?? 0) - 1, 0) }
    func isInUse(_ item: Capture) -> Bool { (pins[item.id] ?? 0) > 0 }

    func prune(days: Int, now: Date = Date()) throws {
        let cutoff = now.addingTimeInterval(-Double(max(1, days)) * 86400)
        for item in items where item.date <= cutoff && !isInUse(item) {
            try remove(item)
        }
    }

    func remove(_ capture: Capture) throws {
        guard !isInUse(capture) else { throw UserFailure("Close the editor for this capture before removing it.") }
        try files.remove(capture)
        pins[capture.id] = nil
        items.removeAll { $0.id == capture.id }
    }
}
