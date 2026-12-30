import Foundation

/// The recorder writes to disk before a history entry exists. Each MP4 has a
/// random identifier, also used by the final entry so recovery is idempotent.
struct RecordingCache {
    let files: LibraryFiles
    var folder: URL { files.root.deletingLastPathComponent().appending(path: "Recordings", directoryHint: .isDirectory) }

    private struct Track: Codable {
        let pointer: PointerTrack
        let options: RecordingOptions
    }

    private func sidecar(_ url: URL) -> URL { url.deletingPathExtension().appendingPathExtension("json") }

    func stage(_ result: RecordingResult) throws {
        let track = Track(pointer: result.pointer, options: result.options)
        try JSONEncoder().encode(track).write(to: sidecar(result.url), options: .atomic)
    }

    func store(_ url: URL) async throws -> Capture {
        guard let id = UUID(uuidString: url.deletingPathExtension().lastPathComponent),
              url.deletingLastPathComponent().standardizedFileURL.path == folder.standardizedFileURL.path else {
            throw UserFailure("The recording is outside Framewell’s temporary folder.")
        }
        let date = (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? Date()
        let metadata = try? JSONDecoder().decode(Track.self, from: Data(contentsOf: sidecar(url)))
        let data = try metadata.map { try JSONEncoder().encode($0.pointer) }
        let item = try await files.saveMovie(url, pointerData: data, options: metadata?.options, id: id, date: date)
        removeTemporary(url)
        return item
    }

    private func removeTemporary(_ url: URL) {
        try? FileManager.default.removeItem(at: url)
        try? FileManager.default.removeItem(at: sidecar(url))
    }

    func recover(days: Int, existing: Set<UUID>, now: Date = Date()) async -> (saved: [Capture], unreadable: Int) {
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .isSymbolicLinkKey, .contentModificationDateKey]
        let pending = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys))) ?? []
        let cutoff = now.addingTimeInterval(-Double(max(1, days)) * 86400)
        var failed = 0
        var saved: [Capture] = []
        for url in pending {
            guard let id = UUID(uuidString: url.deletingPathExtension().lastPathComponent),
                  let values = try? url.resourceValues(forKeys: keys), values.isRegularFile == true, values.isSymbolicLink != true else { continue }
            if url.pathExtension == "json" {
                if !FileManager.default.fileExists(atPath: url.deletingPathExtension().appendingPathExtension("mp4").path) {
                    try? FileManager.default.removeItem(at: url)
                }
            } else if url.pathExtension == "mp4" {
                if existing.contains(id) || (values.contentModificationDate ?? now) <= cutoff {
                    removeTemporary(url)
                    continue
                }
                do { saved.append(try await store(url)) }
                catch { failed += 1 }
            }
        }
        return (saved, failed)
    }
}
