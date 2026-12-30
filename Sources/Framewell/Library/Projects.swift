import Foundation
import UniformTypeIdentifiers

extension UTType {
    static let framewellProject = UTType(exportedAs: "app.framewell.project", conformingTo: .package)
}

struct ProjectFiles {
    enum Snapshot {
        case artwork(Artwork)
        case movie(MovieProject)
    }
    let library: LibraryFiles
    private let fm = FileManager.default
    private struct Manifest: Codable {
        var version = 1
        let name: String
        let kind: CaptureKind
        let sourceExtension: String
    }

    private func input(_ folder: URL, _ name: String, optional: Bool = false) throws -> URL? {
        guard name == (name as NSString).lastPathComponent, !name.hasPrefix(".") else { throw UserFailure("Invalid project file name.") }
        let file = folder.appendingPathComponent(name)
        if optional && !fm.fileExists(atPath: file.path) { return nil }
        let attrs = try file.resourceValues(forKeys: [.isSymbolicLinkKey, .isRegularFileKey])
        guard attrs.isRegularFile == true && attrs.isSymbolicLink != true else { throw UserFailure("The project contains an invalid media file.") }
        return file
    }

    func save(_ item: Capture, snapshot: Snapshot, at destination: URL) throws {
        let parent = destination.deletingLastPathComponent()
        let archive = parent.appendingPathComponent(".framewell-" + UUID().uuidString, isDirectory: true)
        let ext = library.source(item).pathExtension.lowercased()
        let manifest = Manifest(name: item.title, kind: item.kind, sourceExtension: ext)
        guard destination.pathExtension.lowercased() == "framewell" else { throw UserFailure("Choose a .framewell project file.") }
        let path = destination.resolvingSymlinksInPath().standardizedFileURL.path
        guard !path.hasPrefix(library.root.resolvingSymlinksInPath().standardizedFileURL.path + "/") else {
            throw UserFailure("Choose a location outside the temporary history folder.")
        }
        try fm.createDirectory(at: archive, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? fm.removeItem(at: archive) }
        try JSONEncoder().encode(manifest).write(to: archive.appendingPathComponent("Project.json"), options: .atomic)
        switch snapshot {
        case .movie(let project):
            guard item.isVideo, project.valid else { throw UserFailure("Couldn't save an invalid video timeline.") }
            try JSONEncoder().encode(project).write(to: archive.appendingPathComponent("Edits.json"))
            for name in project.mediaFiles {
                try fm.copyItem(at: library.folder(item).appendingPathComponent(name), to: archive.appendingPathComponent(name))
            }
            for file in [library.pointer(item), library.folder(item).appendingPathComponent("Recording.json")] where fm.fileExists(atPath: file.path) {
                try fm.copyItem(at: file, to: archive.appendingPathComponent(file.lastPathComponent))
            }
        case .artwork(let doc):
            guard !item.isVideo else { throw UserFailure("This capture has no image to save.") }
            try JSONEncoder().encode(doc).write(to: archive.appendingPathComponent("Edits.json"))
            for id in Set(doc.marks.compactMap { $0.placed?.id }) {
                let file = library.placedImage(id, in: item)
                try fm.copyItem(at: file, to: archive.appendingPathComponent(file.lastPathComponent))
            }
        }
        try fm.copyItem(at: library.source(item), to: archive.appendingPathComponent("Source." + ext))
        if fm.fileExists(atPath: destination.path) {
            let existing = try destination.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
            guard existing.isDirectory == true, existing.isSymbolicLink != true,
                  let info = try input(destination, "Project.json", optional: true),
                  (try? JSONDecoder().decode(Manifest.self, from: Data(contentsOf: info))) != nil else {
                throw UserFailure("This location contains something other than a Framewell project. Choose another name.")
            }
            _ = try fm.replaceItemAt(destination, withItemAt: archive)
        } else { try fm.moveItem(at: archive, to: destination) }
    }

    func open(_ folder: URL) async throws -> Capture {
        let root = try folder.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        guard root.isDirectory == true && root.isSymbolicLink != true, let info = try input(folder, "Project.json") else {
            throw UserFailure("This is not a Framewell project.")
        }
        let manifest = try JSONDecoder().decode(Manifest.self, from: Data(contentsOf: info))
        let ext = manifest.sourceExtension
        guard manifest.version == 1, !ext.isEmpty, ext.count < 16, ext.allSatisfy({ $0.isLetter || $0.isNumber }),
              let original = try input(folder, "Source." + ext),
              let type = UTType(filenameExtension: ext),
              type.conforms(to: manifest.kind == .movie ? .movie : .png) else {
            throw UserFailure("This project version or media type is unsupported.")
        }
        guard let changes = try input(folder, "Edits.json", optional: true) else {
            throw UserFailure("This project is missing its edits. Restore the complete project to reopen it.")
        }
        if manifest.kind == .movie {
            let movie = try JSONDecoder().decode(MovieProject.self, from: Data(contentsOf: changes))
            guard movie.valid else { throw UserFailure("This project contains invalid clip timings or effects.") }
            let pointerData = try input(folder, "Pointer.json", optional: true).map { try Data(contentsOf: $0) }
            if let pointerData {
                let track = try JSONDecoder().decode(PointerTrack.self, from: pointerData)
                var previous = 0.0
                for event in track.samples {
                    guard event.time >= previous, event.point.isNormalized else { throw UserFailure("The cursor track is invalid.") }
                    previous = event.time
                }
            }
            let options = try input(folder, "Recording.json", optional: true).map { try JSONDecoder().decode(RecordingOptions.self, from: Data(contentsOf: $0)) }
            let item = try await library.saveMovie(original, title: manifest.name, pointerData: pointerData, options: options)
            do {
                for name in movie.mediaFiles {
                    guard let source = try input(folder, name) else { throw UserFailure("An added media file is missing.") }
                    try fm.copyItem(at: source, to: library.folder(item).appendingPathComponent(name))
                }
                var source = try await VideoAsset.open(library.source(item))
                try await source.restoreInputs(movie, folder: library.folder(item))
                try library.saveEdits(movie, for: item)
                return item
            } catch { try? library.remove(item); throw error }
        }

        let artwork = try JSONDecoder().decode(Artwork.self, from: Data(contentsOf: changes))
        guard (1...65_000).contains(artwork.targetWidth ?? 1), (0...3).contains(artwork.turns),
              artwork.style.valid, Set(artwork.marks.map(\.id)).count == artwork.marks.count,
              artwork.marks.allSatisfy({ mark in
                  (1...180).contains(mark.style.fontSize) && (0...100).contains(mark.style.opacity) &&
                  (0...1000).contains(mark.style.weight) && (-100...100).contains(mark.style.curve) &&
                  mark.number >= 1 && mark.number < Int.max && (mark.tool == .image) == (mark.placed != nil)
              }) else {
            throw UserFailure("The image project contains invalid dimensions.")
        }
        let (item, _) = try library.saveImage(Bitmap.load(original), kind: manifest.kind, title: manifest.name)
        do {
            for id in Set(artwork.marks.compactMap { $0.placed?.id }) {
                let dest = library.placedImage(id, in: item)
                guard let source = try input(folder, dest.lastPathComponent) else { throw UserFailure("An image layer is missing.") }
                _ = try Bitmap.load(source)
                try fm.copyItem(at: source, to: dest)
            }
            try library.saveEdits(artwork, for: item)
            return item
        } catch { try? library.remove(item); throw error }
    }
}
