import AppKit
import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class ImageModel: ObservableObject {
    let original: CGImage
    let item: Capture
    let files: LibraryFiles
    let pinImage: (CGImage) -> Void
    let recognize: (CGImage) -> Void
    let notice: (String) -> Void
    @Published var document: Artwork
    @Published var tool: Tool = .arrow
    @Published var selected: UUID?
    @Published var defaults = MarkStyle()
    @Published var zoom: CGFloat = 1
    @Published var pan: CGPoint = .zero
    @Published var cropRatio: Format = .native
    @Published var cropDraft: CGRect?
    @Published var pendingText: Mark?
    @Published var busy = false
    @Published var frameTab = false
    @Published var format: UTType = .png
    @Published private var changes = UndoStack<Artwork>()
    @Published private(set) var saveError = false
    private var closed = false
    private var dragBase: Artwork?
    var selectedIndex: Int? { document.marks.firstIndex { $0.id == selected } }
    var mark: Mark? { selectedIndex.map { document.marks[$0] } }
    var activeTool: Tool { mark?.tool ?? tool }
    var canUndo: Bool { changes.canUndo }
    var canRedo: Bool { changes.canRedo }
    var size: CGSize { document.outputSize(original.size) }
    var globalScale: CGFloat { min(2, max(0.35, original.size.longest / 1640)) }

    init(original: CGImage, item: Capture, files: LibraryFiles, document: Artwork,
         pin: @escaping (CGImage) -> Void, recognize: @escaping (CGImage) -> Void, notice: @escaping (String) -> Void) {
        self.original = original
        self.item = item
        self.files = files
        self.document = document
        pinImage = pin
        self.recognize = recognize
        self.notice = notice
        defaults.weight = max(2, (6 * globalScale).rounded())
        defaults.fontSize = max(14, (36 * globalScale).rounded())
    }

    func choose(_ tool: Tool) {
        if tool == .image { chooseImage(); return }
        if tool != .crop { cropDraft = nil }
        frameTab = false
        selected = nil
        if self.tool == .highlight && defaults.ink == Ink(0xFFCB21) { defaults.ink = .coral }
        if tool == .highlight { defaults.ink = Ink(0xFFCB21) }
        if tool == .text && defaults.caption { defaults.ink = .white }
        else if self.tool == .text && defaults.ink == .white { defaults.ink = .coral }
        self.tool = tool
    }

    func chooseImage() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.title = "Add image to canvas"
        if panel.runModal() == .OK, let url = panel.url { insertFiles([url]) }
    }

    func pasteImage() {
        guard let ns = NSImage(pasteboard: .general), let pixels = ns.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            notice("Copy an image before pasting")
            return
        }
        insert(pixels)
    }

    func insertFiles(_ urls: [URL]) {
        for url in urls where url.isFileURL {
            do { insert(try Bitmap.load(url)) } catch { showError(error, title: "Couldn’t insert this image") }
        }
    }

    func insert(_ image: CGImage) {
        guard !closed else { return }
        let area = document.layout(original.size).area
        let size = image.size * min(1, image.size.fit(in: area.size * 0.62))
        let rect = CGRect(x: area.midX - size.width / 2, y: area.midY - size.height / 2, width: size.width, height: size.height)
        var mark = Mark(tool: .image, start: rect.origin, end: rect.end)
        mark.style.opacity = 100
        let asset = PlacedImage(id: UUID(), pixels: image)
        do { try Bitmap.encode(image).write(to: files.placedImage(asset.id, in: item), options: .atomic) }
        catch { showError(error); return }
        mark.placed = asset
        choose(.select)
        commit { $0.marks.append(mark) }
        selected = mark.id
    }

    func reorder(_ front: Bool) {
        guard let i = selectedIndex else { return }
        commit { doc in
            let mark = doc.marks.remove(at: i)
            if front { doc.marks.append(mark) } else { doc.marks.insert(mark, at: 0) }
        }
    }

    func close() {
        closed = true
        guard !saveError, let entries = try? FileManager.default.contentsOfDirectory(at: files.folder(item), includingPropertiesForKeys: nil) else { return }
        let used = Set(document.marks.compactMap { $0.placed?.id })
        for file in entries where file.lastPathComponent.hasPrefix("Layer-") && file.pathExtension == "png" {
            if let id = UUID(uuidString: String(file.deletingPathExtension().lastPathComponent.dropFirst(6))), !used.contains(id) {
                try? FileManager.default.removeItem(at: file)
            }
        }
    }

    func saveProject() {
        do { try files.saveEdits(document, for: item); saveError = false }
        catch {
            if !saveError { showError(error, title: "Couldn't save the edits in history") }
            saveError = true
        }
    }

    func commit(_ label: String? = nil, change: (inout Artwork) -> Void) {
        var next = document
        change(&next)
        guard next != document else { return }
        changes.push(document, replacing: next, combining: label)
        document = next
        saveProject()
    }

    func beginDrag() { dragBase = document }
    func endDrag() {
        guard let base = dragBase else { return }
        dragBase = nil
        if base != document {
            changes.push(base, replacing: document)
            saveProject()
        }
    }
    func escape() {
        if let base = dragBase { document = base; dragBase = nil }
        if tool != .select || selected != nil { choose(.select) }
    }
    func undo() { document = changes.undo(document); selected = nil; cropDraft = nil; saveProject() }
    func redo() { document = changes.redo(document); selected = nil; cropDraft = nil; saveProject() }
    func fit() { zoom = 1; pan = .zero }

    func addText(_ mark: Mark) {
        pendingText = nil
        guard !mark.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        commit {
            if let index = $0.marks.firstIndex(where: { $0.id == mark.id }) { $0.marks[index] = mark }
            else { $0.marks.append(mark) }
        }
        selected = mark.id
    }

    func remove() {
        if let selected {
            commit { $0.marks.removeAll { $0.id == selected } }
            self.selected = nil
        } else if tool == .crop { cropDraft = nil }
    }

    func duplicate() {
        guard var copy = mark else { return }
        copy.id = UUID()
        copy.offset(.init(x: 20, y: 20))
        if copy.tool == .step { copy.number = nextNumber }
        commit { $0.marks.append(copy) }
        selected = copy.id
    }

    var nextNumber: Int { (document.marks.filter { $0.tool == .step }.map(\.number).max() ?? 0) + 1 }

    func move(_ delta: CGPoint) {
        guard let index = selectedIndex else { return }
        commit("move") { $0.marks[index].offset(delta) }
    }

    func applyCrop() {
        guard let r = cropDraft, r.width >= 2, r.height >= 2 else { return }
        commit { $0.crop = r.integral.intersection(original.size.rect) }
        choose(.select)
        fit()
    }

    func binding<V>(_ key: WritableKeyPath<MarkStyle, V>) -> Binding<V> {
        Binding(get: { (self.mark?.style ?? self.defaults)[keyPath: key] }, set: { value in
            if self.mark?.tool != .image { self.defaults[keyPath: key] = value }
            if let i = self.selectedIndex {
                self.commit("style-\(i)-\(key)") { $0.marks[i].style[keyPath: key] = value }
            }
        })
    }

    var framing: Binding<FrameStyle> {
        Binding(get: { self.document.style }, set: { style in self.commit("frame") { $0.style = style } })
    }

    func render(_ done: @escaping (CGImage) throws -> Void) {
        guard !busy else { return }
        busy = true
        let artwork = document
        Task {
            defer { busy = false }
            do {
                let result = try await Task.detached(priority: .userInitiated) { [original] in try artwork.render(original) }.value
                try done(result)
            } catch { showError(error) }
        }
    }

    func save() {
        let type = format
        let filename = item.title.replacingOccurrences(of: "/", with: "-") + " - Edited." + (type.preferredFilenameExtension ?? "png")
        guard let dest = saveDestination(title: "Save Edited Image", name: filename, type: type) else { return }
        render { [notice] image in
            try Bitmap.encode(image, type: type).write(to: dest, options: .atomic)
            notice("Saved \(dest.lastPathComponent)")
        }
    }

    func copy() { render { [notice] in try Clipboard.copy($0); notice("Edited image copied") } }
    func pin() { render(pinImage) }
    func ocr() { render(recognize) }

    func drag() -> NSItemProvider {
        let provider = NSItemProvider()
        provider.suggestedName = item.title + " - Edited.png"
        let artwork = document, source = original
        provider.registerDataRepresentation(forTypeIdentifier: UTType.png.identifier, visibility: .all) { completion in
            DispatchQueue.global(qos: .userInitiated).async {
                do { completion(try Bitmap.encode(artwork.render(source)), nil) }
                catch { completion(nil, error) }
            }
            return nil
        }
        return provider
    }
}
