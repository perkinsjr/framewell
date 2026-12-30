import SwiftUI
import UniformTypeIdentifiers
import AVFoundation

extension FramewellApp {
    var sampleProject: URL? { Bundle.main.url(forResource: "Walkthrough", withExtension: "framewell") }

    func trySample() {
        guard let sampleProject else { return }
        hub.close("welcome")
        importFiles([sampleProject])
    }

    var actions: CaptureActions {
        CaptureActions(edit: { [weak self] in self?.edit($0) },
                       copy: { [weak self] in self?.copy($0) },
                       save: { [weak self] in self?.saveOriginal($0) },
                       pin: { [weak self] in self?.pin($0) },
                       text: { [weak self] in self?.copyText($0) },
                       remove: { [weak self] in self?.remove($0) })
    }

    @objc func history() {
        dismissCapturePanel()
        prune()
        hub.show("history", title: "Capture History", size: HistoryView.size, minimum: .init(width: 690, height: 430)) {
            HistoryView(library: library, settings: settings, actions: actions, capture: { [weak self] in self?.performAction(.area) },
                        record: { [weak self] in self?.performAction(.recording) }, open: { [weak self] in self?.openFile() },
                        preferences: { [weak self] in self?.preferences() }, dropped: { [weak self] in self?.importFiles($0) })
        }
    }

    func receive(_ image: CGImage, kind: CaptureKind, screen: NSScreen? = nil, title: String? = nil, editImmediately: Bool = false) async throws {
        let files = library.files
        let (item, png) = try await Task.detached(priority: .userInitiated) {
            try files.saveImage(image, kind: kind, title: title)
        }.value
        library.add(item)
        if editImmediately { edit(item); return }
        let prefs = settings.value
        if prefs.preview { previews.present(item, files: files, screen: screen, preferences: prefs, actions: actions) }
        if prefs.copy {
            do { try Clipboard.copy(image, png: png, to: screenshotPasteboard) }
            catch { showError(error, title: "Saved in history, but couldn't copy") }
        }
        if prefs.autoSave {
            do { _ = try files.autoSave(item, in: URL(fileURLWithPath: prefs.folder, isDirectory: true)) }
            catch { showError(error, title: "Saved in history, but couldn't save a separate PNG") }
        }
        if !prefs.preview { notices.show(prefs.copy ? "Screenshot copied" : "Saved to capture history") }
    }

    @objc func openFile() {
        dismissCapturePanel()
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image, .movie, .framewellProject]
        panel.treatsFilePackagesAsDirectories = false
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        panel.title = "Open in Framewell"
        panel.message = "Framewell edits a local copy in capture history. Your original file is unchanged."
        NSApp.activate(ignoringOtherApps: true)
        if panel.runModal() == .OK { hub.close("welcome"); importFiles(panel.urls) }
    }

    func importFiles(_ urls: [URL]) {
        Task {
            for url in urls where url.isFileURL {
                do {
                    let type = try url.resourceValues(forKeys: [.contentTypeKey]).contentType
                    let title = url.deletingPathExtension().lastPathComponent
                    if url.pathExtension.lowercased() == "framewell" {
                        let item = try await ProjectFiles(library: library.files).open(url)
                        library.add(item)
                        edit(item)
                    } else if type?.conforms(to: .movie) == true {
                        let capture = try await library.files.saveMovie(url, title: title)
                        library.add(capture)
                        edit(capture)
                    } else {
                        let image = try await Task.detached(priority: .userInitiated) { try Bitmap.load(url) }.value
                        try await receive(image, kind: .image, title: title, editImmediately: true)
                    }
                } catch { showError(error, title: "Couldn't open \(url.lastPathComponent)") }
            }
        }
    }

    @objc func clipboardImage() {
        guard let ns = NSImage(pasteboard: .general), let image = ns.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            notices.show("Copy an image first", icon: "doc.on.clipboard")
            return
        }
        importImage(image)
    }
    func importImage(_ image: CGImage) {
        Task {
            do { try await receive(image, kind: .image, editImmediately: true) }
            catch { showError(error) }
        }
    }

    func copy(_ item: Capture) {
        do {
            let url = library.files.source(item)
            if item.isVideo {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.writeObjects([url as NSURL])
            } else { try Clipboard.copy(Bitmap.load(url)) }
            notices.show(item.isVideo ? "Source file copied" : "Screenshot copied")
        } catch { showError(error) }
    }

    func saveOriginal(_ item: Capture) {
        let url = library.files.source(item)
        let type = UTType(filenameExtension: url.pathExtension) ?? (item.isVideo ? .mpeg4Movie : .png)
        guard let dest = saveDestination(title: "Save Original", name: item.fileName, type: type, folder: settings.value.folder) else { return }
        Task {
            do {
                try await Task.detached {
                    let temporary = dest.deletingLastPathComponent().appendingPathComponent(".framewell-\(UUID().uuidString)")
                    defer { try? FileManager.default.removeItem(at: temporary) }
                    try FileManager.default.copyItem(at: url, to: temporary)
                    if FileManager.default.fileExists(atPath: dest.path) {
                        _ = try FileManager.default.replaceItemAt(dest, withItemAt: temporary)
                    } else { try FileManager.default.moveItem(at: temporary, to: dest) }
                }.value
                notices.show("Saved \(dest.lastPathComponent)")
            } catch { showError(error) }
        }
    }

    private func canCloseProject(_ item: Capture) -> Bool {
        guard savingProjects.contains(item.id) else { return true }
        notices.show("Wait for the project to finish saving", icon: "doc")
        return false
    }

    func saveEditable(_ capture: Capture) {
        guard let item = library.items.first(where: { $0.id == capture.id }), canCloseProject(item) else { return }
        let key = "edit-" + item.id.uuidString
        let snapshot: ProjectFiles.Snapshot
        if let model = models[key] { snapshot = .artwork(model.document) }
        else if let studio = studios[key] {
            guard !studio.importing else { notices.show("Wait for the clips to finish importing", icon: "film"); return }
            studio.pause()
            snapshot = .movie(studio.project)
        } else { return }
        let panel = NSSavePanel()
        panel.title = "Save Editable Project"
        panel.prompt = "Save Project"
        panel.message = "Projects include the original files, even under redactions. To share a finished version, use \(item.isVideo ? "Export" : "Copy or Save As")."
        panel.allowedContentTypes = [.framewellProject]
        panel.treatsFilePackagesAsDirectories = false
        panel.canCreateDirectories = true
        let name = item.title.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
        panel.nameFieldStringValue = name + ".framewell"
        guard panel.runModal() == .OK, let destination = panel.url else { return }
        let packager = ProjectFiles(library: library.files)
        savingProjects.insert(item.id)
        library.retain(item)
        notices.show("Saving project…", icon: "doc", seconds: 4)
        Task {
            defer {
                savingProjects.remove(item.id)
                library.release(item)
            }
            do {
                try await Task.detached(priority: .userInitiated) {
                    try packager.save(item, snapshot: snapshot, at: destination)
                }.value
                notices.show("Saved \(destination.lastPathComponent)")
            } catch {
                notices.dismiss()
                showError(error, title: "Couldn’t save this project")
            }
        }
    }

    func pin(_ item: Capture) {
        do {
            let image = try Bitmap.load(library.files.source(item))
            pins.show(image) { [weak self] in
                guard let self else { return }
                if self.library.items.contains(where: { $0.id == item.id }) { self.edit(item) }
                else { self.importImage(image) }
            }
        } catch { showError(error) }
    }

    func pinImage(_ image: CGImage) {
        pins.show(image) { [weak self] in self?.importImage(image) }
    }

    func copyText(_ item: Capture) {
        do { recognize(try Bitmap.load(library.files.source(item))) } catch { showError(error) }
    }

    func recognize(_ image: CGImage) {
        notices.show("Reading text on this Mac…", icon: "text.viewfinder", seconds: 6)
        Task {
            do {
                let value = try await Task.detached(priority: .userInitiated) { try Bitmap.text(in: image) }.value
                Clipboard.copy(value)
                notices.show("Copied \(value.count) characters")
            } catch { notices.show(error.localizedDescription, icon: "text.viewfinder", seconds: 4) }
        }
    }

    func remove(_ item: Capture) {
        if library.isInUse(item) { notices.show("Close the editor before removing this capture", icon: "info.circle"); return }
        guard confirm("Remove this capture?", detail: "The history copy and its edits will be removed permanently. Files saved separately will stay where they are.",
                      button: "Remove", destructive: true) else { return }
        if previews.capture?.id == item.id { previews.close() }
        do { try library.remove(item) } catch { showError(error) }
    }

    func edit(_ item: Capture) {
        let key = "edit-" + item.id.uuidString
        if hub.focus(key) || !opening.insert(item.id).inserted { return }
        library.retain(item)
        let files = library.files
        Task { [self] in
            defer { opening.remove(item.id) }
            do {
                if item.isVideo {
                    var source = try await VideoAsset.open(files.source(item))
                    let duration = source.duration
                    let result = try await Task.detached(priority: .userInitiated) {
                        let data = files.pointer(item)
                        let track = FileManager.default.fileExists(atPath: data.path)
                            ? try JSONDecoder().decode(PointerTrack.self, from: Data(contentsOf: data)) : PointerTrack()
                        let project = try files.loadEdits(MovieProject.self, for: item)
                            ?? MovieProject(duration: duration, pointer: track, options: files.recordingOptions(item))
                        guard project.valid else { throw UserFailure("This edit contains an invalid time range.") }
                        return (track, project)
                    }.value
                    try await source.restoreInputs(result.1, folder: files.folder(item))
                    let model = StudioModel(item: item, files: files, source: source, pointer: result.0, project: result.1,
                                            notice: { [weak self] in self?.notices.show($0) }, still: { [weak self] in self?.importImage($0) })
                    studios[key] = model
                    hub.show(key, title: item.title, size: .init(width: 1210, height: 805), minimum: .init(width: 875, height: 615),
                             shouldClose: { [weak model, weak self] in
                        guard self?.canCloseProject(item) != false else { return false }
                        guard let model, model.isExporting || model.importing else { return true }
                        self?.notices.show(model.importing ? "Wait for the clips to finish importing" : "Finish or cancel the export first", icon: "film")
                        return false
                    }, close: { [weak self] in
                        self?.studios.removeValue(forKey: key)?.close()
                        self?.library.release(item)
                        self?.prune()
                    }) { StudioView(model: model, saveEditable: { [weak self] in self?.saveEditable(item) }) }
                } else {
                    let (original, document) = try await Task.detached(priority: .userInitiated) {
                        (try Bitmap.load(files.source(item)), try files.artwork(for: item))
                    }.value
                    let model = ImageModel(original: original, item: item, files: files, document: document,
                                           pin: { [weak self] in self?.pinImage($0) }, recognize: { [weak self] in self?.recognize($0) },
                                           notice: { [weak self] in self?.notices.show($0) })
                    models[key] = model
                    hub.show(key, title: item.title, size: .init(width: 1136, height: 736), minimum: .init(width: 905, height: 505),
                             shouldClose: { [weak self] in self?.canCloseProject(item) ?? true },
                             close: { [weak self] in
                        self?.models.removeValue(forKey: key)?.close()
                        self?.library.release(item)
                        self?.prune()
                    }) { ImageEditor(model: model, saveEditable: { [weak self] in self?.saveEditable(item) }) }
                }
            } catch {
                library.release(item)
                showError(error, title: "Couldn't open this capture")
            }
        }
    }
}
