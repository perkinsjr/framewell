import AVFoundation
import SwiftUI
import UniformTypeIdentifiers

enum StudioPanel: String, CaseIterable, Identifiable {
    case clip = "Clip", zoom = "Zoom", cursor = "Cursor", overlay = "Layers", canvas = "Canvas", audio = "Audio"
    var id: String { rawValue }
    var icon: String {
        switch self {
        case .clip: return "scissors"
        case .zoom: return "plus.magnifyingglass"
        case .cursor: return "cursorarrow.rays"
        case .overlay: return "square.3.layers.3d"
        case .canvas: return "rectangle.inset.filled"
        case .audio: return "waveform"
        }
    }
}

@MainActor
final class StudioModel: ObservableObject {
    let item: Capture
    let files: LibraryFiles
    @Published private(set) var source: VideoAsset
    let pointer: PointerTrack
    let player = AVPlayer()
    let notice: (String) -> Void
    let still: (CGImage) -> Void
    @Published var project: MovieProject
    @Published var position: Double = 0
    @Published var playing = false
    @Published var panel: StudioPanel = .clip
    @Published var clipID: UUID
    @Published var zoomID: UUID?
    @Published var overlayID: UUID?
    @Published var soundID: UUID?
    @Published var waveforms: [UUID: [Float]] = [:]
    @Published var thumbnails: [NSImage] = []
    @Published var importing = false
    @Published var addedThumbnails: [UUID: [NSImage]] = [:]
    @Published var busy = false
    @Published var previewReady = false
    @Published var error: String?
    @Published var exportOptions = VideoExportOptions()
    @Published var exportSheet = false
    @Published var progress: Double?
    @Published var previewImage: CGImage?
    @Published var timelineZoom: CGFloat = 1
    @Published private var undoStack = UndoStack<MovieProject>()
    private var buildTask: Task<Void, Never>?
    private var thumbnailTask: Task<Void, Never>?
    private var waveformTask: Task<Void, Never>?
    private var exportTask: Task<Void, Never>?
    private var observer: Any?
    private var endObserver: NSObjectProtocol?
    private var errorObserver: NSKeyValueObservation?
    private var closed = false
    @Published private(set) var saveFailure = false
    var duration: Double { project.duration }
    var clipIndex: Int { project.clips.firstIndex(where: { $0.id == clipID }) ?? 0 }
    var clip: Clip { project.clips[clipIndex] }
    var audioCount: Int { source.audioCount(for: project) }
    var clipBounds: ClosedRange<Double> { project.bounds(at: clip.start) }
    var clipAsset: VideoAsset { project.input(at: clip.start).flatMap { source.inputs[$0.id] } ?? source }
    var clipName: String { project.input(at: clip.start)?.name ?? item.title }
    var zoom: ZoomCue? { project.zooms.first { $0.id == zoomID } }
    var overlay: VideoOverlay? { project.overlays.first { $0.id == overlayID } }
    var sound: SoundClip? { project.sounds.first { $0.id == soundID } }
    var sourceTime: Double { project.map(position).source }
    var canUndo: Bool { undoStack.canUndo }
    var canRedo: Bool { undoStack.canRedo }
    var isExporting: Bool { progress != nil }
    var previewSize: CGSize { project.renderSize(source.size, maxEdge: 1800) }
    var outputSize: CGSize { project.renderSize(source.size, maxEdge: exportOptions.edge) }

    init(item: Capture, files: LibraryFiles, source: VideoAsset, pointer: PointerTrack, project: MovieProject,
         notice: @escaping (String) -> Void, still: @escaping (CGImage) -> Void) {
        self.item = item
        self.files = files
        self.source = source
        self.pointer = pointer
        self.project = project
        self.clipID = project.clips[0].id
        self.zoomID = project.zooms.first?.id
        self.overlayID = project.overlays.first?.id
        self.soundID = project.sounds.first?.id
        self.notice = notice
        self.still = still
        self.exportOptions.fps = source.fps > 45 ? 60 : 30
        player.actionAtItemEnd = .pause
        player.automaticallyWaitsToMinimizeStalling = false
    }

    func start() {
        guard observer == nil, !closed else { return }
        observer = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 30), queue: .main) { [weak self] time in
            MainActor.assumeIsolated {
                guard let self, self.playing, time.seconds.isFinite else { return }
                self.position = time.seconds.clamped(0, self.duration)
            }
        }
        thumbnailTask = Task { [weak self, source] in
            guard let frames = try? await source.thumbnails(count: 16), !Task.isCancelled else { return }
            self?.thumbnails = frames.map(\.ns)
            for (id, asset) in source.inputs {
                if let extra = try? await asset.thumbnails(count: 12), !Task.isCancelled {
                    self?.addedThumbnails[id] = extra.map(\.ns)
                }
            }
        }
        loadWaveforms()
        rebuild(immediate: true)
    }

    func close() {
        closed = true
        pause()
        thumbnailTask?.cancel()
        waveformTask?.cancel()
        buildTask?.cancel()
        exportTask?.cancel()
        if let observer { player.removeTimeObserver(observer); self.observer = nil }
        if let endObserver { NotificationCenter.default.removeObserver(endObserver); self.endObserver = nil }
        errorObserver?.invalidate()
        player.replaceCurrentItem(with: nil)
        if !saveFailure {
            let used = Set((project.attachments ?? []).map(\.id))
            for (id, asset) in source.inputs where !used.contains(id) && asset.asset.url.deletingLastPathComponent().standardizedFileURL == files.folder(item).standardizedFileURL {
                try? FileManager.default.removeItem(at: asset.asset.url)
            }
            let sounds = Set(project.uniqueSounds.map(\.id))
            for (id, file) in source.soundFiles where !sounds.contains(id) && file.asset.url.deletingLastPathComponent().standardizedFileURL == files.folder(item).standardizedFileURL {
                try? FileManager.default.removeItem(at: file.asset.url)
            }
            let placed = project.placedImages
            for id in source.overlayImages.keys where !placed.contains(id) {
                try? FileManager.default.removeItem(at: files.placedImage(id, in: item))
            }
        }
    }

    private func rebuild(immediate: Bool = false) {
        guard !closed else { return }
        buildTask?.cancel()
        pause()
        error = nil
        busy = true
        buildTask = Task { [weak self, source, pointer, project] in
            do {
                if !immediate { try await Task.sleep(for: .milliseconds(90)) }
                let recipe = try await MoviePipeline.make(source: source, project: project, pointer: pointer, edge: 1800, fps: source.fps > 45 ? 60 : 30)
                try Task.checkCancellation()
                guard let self, !self.closed else { return }
                let newItem = recipe.playerItem()
                if let old = self.endObserver { NotificationCenter.default.removeObserver(old) }
                self.endObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: newItem, queue: .main) { [weak self] _ in
                    Task { @MainActor in
                        guard let self else { return }
                        self.playing = false
                        self.position = self.duration
                    }
                }
                self.errorObserver = newItem.observe(\.status, options: [.new]) { [weak self] item, _ in
                    if item.status == .failed {
                        let detail = item.error?.localizedDescription ?? "The player couldn’t load the timeline."
                        Task { @MainActor in self?.error = detail; self?.playing = false }
                    }
                }
                self.player.replaceCurrentItem(with: newItem)
                self.position = self.position.clamped(0, self.duration)
                _ = await self.player.seek(to: .framewell(min(self.position, max(0, self.duration - 0.025))), toleranceBefore: .zero, toleranceAfter: .zero)
                try Task.checkCancellation()
                self.busy = false
                self.previewReady = true
            } catch {
                if !Task.isCancelled { self?.busy = false; self?.error = error.localizedDescription }
            }
        }
    }

    func pause() { player.pause(); playing = false }
    func play() {
        if playing { pause(); return }
        guard !busy && previewReady else { return }
        if position >= duration - 0.028 { seek(0) }
        playing = true
        player.play()
    }

    func seek(_ time: Double) {
        pause()
        position = time.clamped(0, duration)
        player.seek(to: .framewell(min(position, max(0, duration - 0.02))), toleranceBefore: .zero, toleranceAfter: .zero)
    }

    func update(_ combine: String? = nil, _ mutation: (inout MovieProject) -> Void) {
        var next = project
        mutation(&next)
        guard next != project, next.valid else { return }
        undoStack.push(project, replacing: next, combining: combine)
        apply(next)
    }

    private func apply(_ value: MovieProject) {
        project = value
        if !value.clips.contains(where: { $0.id == clipID }) { clipID = value.clips[0].id }
        if zoom == nil { zoomID = value.zooms.first?.id }
        if overlay == nil { overlayID = value.overlays.first?.id }
        if sound == nil { soundID = value.sounds.first?.id }
        position = position.clamped(0, value.duration)
        do { try files.saveEdits(value, for: item); saveFailure = false }
        catch {
            if !saveFailure { showError(error, title: "Couldn't save the timeline in history") }
            saveFailure = true
        }
        rebuild()
    }
    func undo() { apply(undoStack.undo(project)) }
    func redo() { apply(undoStack.redo(project)) }

    func binding<V>(_ key: WritableKeyPath<MovieProject, V>) -> Binding<V> {
        Binding(get: { self.project[keyPath: key] }, set: { v in self.update("\(key)") { $0[keyPath: key] = v } })
    }
    func clipBinding<V>(_ key: WritableKeyPath<Clip, V>) -> Binding<V> {
        Binding(get: { self.clip[keyPath: key] }, set: { new in
            let i = self.clipIndex
            self.update("clip-\(i)-\(key)") { $0.clips[i][keyPath: key] = new }
        })
    }
    func zoomBinding<V>(_ key: WritableKeyPath<ZoomCue, V>, _ fallback: V) -> Binding<V> {
        Binding(get: { self.zoom?[keyPath: key] ?? fallback }, set: { new in
            guard let i = self.project.zooms.firstIndex(where: { $0.id == self.zoomID }) else { return }
            self.update("zoom-\(i)-\(key)") { $0.zooms[i][keyPath: key] = new }
        })
    }
    func layerBinding<V>(_ key: WritableKeyPath<VideoOverlay, V>, _ fallback: V) -> Binding<V> {
        Binding(get: { self.overlay?[keyPath: key] ?? fallback }, set: { new in
            guard let i = self.project.overlays.firstIndex(where: { $0.id == self.overlayID }) else { return }
            self.update("layer-\(i)-\(key)") { $0.overlays[i][keyPath: key] = new }
        })
    }

    func selectClip(_ i: Int, go: Bool = true) {
        guard project.clips.indices.contains(i) else { return }
        clipID = project.clips[i].id
        panel = .clip
        if go { seek(project.offset(of: i)) }
    }
    func split() {
        if panel == .audio, let soundID {
            var next: UUID?
            update { next = $0.splitSound(soundID, at: position) }
            if let next { self.soundID = next }
            else { notice("Move the playhead inside the selected audio clip") }
            return
        }
        var nextID: UUID?
        let t = position
        update { nextID = $0.split(at: t) }
        if let nextID { clipID = nextID; panel = .clip }
        else { notice("Move the playhead inside a clip") }
    }
    func remove() {
        if panel == .zoom, let zoomID {
            update { $0.zooms.removeAll { $0.id == zoomID } }
        } else if panel == .overlay, let overlayID {
            update { $0.overlays.removeAll { $0.id == overlayID } }
        } else if panel == .audio, let soundID {
            update { $0.sounds.removeAll { $0.id == soundID } }
        } else if panel == .clip, project.clips.count > 1 {
            let i = clipIndex, id = clipID
            update { $0.remove(id) }
            selectClip(min(i, project.clips.count - 1))
        }
    }
    func duplicate() {
        if panel == .audio, var copy = sound {
            copy.id = UUID()
            let after = copy.offset + copy.duration
            copy.offset = after < duration ? after : position.clamped(0, max(0, duration - 0.04))
            update { $0.sounds.append(copy) }
            soundID = copy.id
            return
        }
        if panel == .overlay, var copy = overlay {
            copy.id = UUID()
            copy.center = (copy.center + CGPoint(x: 0.035, y: 0.035)).clamped(to: .init(x: 0, y: 0, width: 1, height: 1))
            update { $0.overlays.append(copy) }
            selectLayer(copy)
            return
        }
        let id = clipID
        var added: UUID?
        update { added = $0.duplicate(id) }
        if let added { clipID = added; selectClip(clipIndex) }
    }
    func move(_ direction: Int) {
        let i = clipIndex, to = i + direction
        guard project.clips.indices.contains(to) else { return }
        update { $0.clips.swapAt(i, to) }
        selectClip(to)
    }

    func appendVideo() {
        pause()
        let picker = NSOpenPanel()
        picker.title = "Add a video to the timeline"
        picker.message = "A local copy will be kept with this project. The first recording sets the canvas size."
        picker.allowedContentTypes = [.movie]
        picker.allowsMultipleSelection = true
        if picker.runModal() == .OK { importClips(picker.urls) }
    }

    func importClips(_ urls: [URL]) {
        guard !importing, !isExporting else { return }
        importing = true
        pause()
        Task {
            defer { importing = false }
            for url in urls where url.isFileURL {
                let id = UUID()
                let ext = url.pathExtension
                guard !ext.isEmpty, ext.allSatisfy({ $0.isLetter || $0.isNumber }) else { continue }
                let target = files.folder(item).appendingPathComponent(id.uuidString).appendingPathExtension(ext)
                do {
                    try await Task.detached { try FileManager.default.copyItem(at: url, to: target) }.value
                    let video = try await VideoAsset.open(target)
                    guard !closed else { try? FileManager.default.removeItem(at: target); return }
                    let info = VideoAttachment(id: id, name: url.deletingPathExtension().lastPathComponent, start: project.sourceDuration, duration: video.duration, fileExtension: ext)
                    source.inputs[id] = video
                    update { $0.append(info) }
                    selectClip(project.clips.count - 1)
                    if let frames = try? await video.thumbnails(count: 12) { addedThumbnails[id] = frames.map(\.ns) }
                } catch {
                    try? FileManager.default.removeItem(at: target)
                    showError(error, title: "Couldn't add the video")
                }
            }
        }
    }

    func filmstrip(for clip: Clip) -> [NSImage] {
        if let file = project.input(at: clip.start) { return addedThumbnails[file.id] ?? [] }
        return thumbnails
    }

    func trim(_ i: Int, start: Double? = nil, end: Double? = nil) {
        guard project.clips.indices.contains(i) else { return }
        update("trim-\(i)-\(start != nil)") { p in
            let clip = p.clips[i]
            let limits = p.bounds(at: clip.start)
            if let start { p.clips[i].start = start.clamped(limits.lowerBound, max(limits.lowerBound, clip.end - 0.04)) }
            if let end { p.clips[i].end = end.clamped(min(clip.start + 0.04, limits.upperBound), limits.upperBound) }
        }
        position = project.offset(of: i) + (start == nil ? max(0, project.clips[i].duration - 0.03) : 0)
    }

    func trimToPlayhead(start: Bool) {
        let (i, t) = project.map(position)
        if panel == .audio, var selected = sound {
            let delta = position - selected.offset
            guard delta >= 0 && delta <= selected.duration else { notice("Move the playhead inside the selected audio clip"); return }
            selected.trim(leading: start, by: start ? delta : delta - selected.duration)
            setSound(selected, field: "trim-\(start)")
            return
        }
        if panel == .zoom, let zoom {
            trimEffect(id: zoom.id, start: start, lower: zoom.start, upper: zoom.end, at: t)
            return
        }
        if panel == .overlay, let overlay {
            trimEffect(id: overlay.id, start: start, lower: overlay.start, upper: overlay.end, at: t)
            return
        }
        selectClip(i, go: false)
        trim(i, start: start ? t : nil, end: start ? nil : t)
    }

    private func trimEffect(id: UUID, start: Bool, lower: Double, upper: Double, at time: Double) {
        let a = start ? time : lower, b = start ? upper : time
        guard b - a >= 0.04 else { notice("Keep at least 0.04 seconds in this effect"); return }
        retime(id: id, panel: panel, range: a...b)
    }

    func retime(id: UUID, panel: StudioPanel, range: ClosedRange<Double>) {
        update("retime-\(id)") { p in
            if panel == .zoom, let i = p.zooms.firstIndex(where: { $0.id == id }) {
                p.zooms[i].start = range.lowerBound
                p.zooms[i].end = range.upperBound
            } else if panel == .overlay, let i = p.overlays.firstIndex(where: { $0.id == id }) {
                p.overlays[i].start = range.lowerBound
                p.overlays[i].end = range.upperBound
            }
        }
    }

    func addZoom() {
        let t = sourceTime
        let limits = project.bounds(at: t)
        let start = max(limits.lowerBound, min(limits.upperBound - 0.4, t - 0.5))
        let focus = project.input(at: t) == nil ? pointer.at(t)?.point : nil
        let cue = ZoomCue(start: start, end: min(limits.upperBound, t + 1.65),
                          center: focus ?? CGPoint(x: 0.5, y: 0.5))
        update { $0.zooms.append(cue) }
        selectZoom(cue)
    }
    func autoZoom() {
        let cues = ZoomCue.smart(clicks: pointer.clicks, duration: project.firstDuration)
        guard !cues.isEmpty else { notice("No recorded clicks in this video"); return }
        update {
            $0.zooms.removeAll(where: \.automatic)
            $0.zooms.insert(contentsOf: cues, at: 0)
        }
        selectZoom(cues[0])
    }
    func selectZoom(_ cue: ZoomCue, at time: Double? = nil) {
        panel = .zoom
        zoomID = cue.id
        if let time { seek(time) } else { focus(start: cue.start, end: cue.end) }
    }
    func selectLayer(_ cue: VideoOverlay, at time: Double? = nil) {
        panel = .overlay
        overlayID = cue.id
        if let time { seek(time) } else { focus(start: cue.start, end: cue.end) }
    }
    private func focus(start: Double, end: Double) {
        let options = project.timelineRanges(start: start, end: end)
        let nearest = options.min { abs($0.lowerBound - position) < abs($1.lowerBound - position) }
        if let r = nearest { seek((r.lowerBound + r.upperBound) / 2) }
    }

    func addOverlay(_ kind: OverlayType) {
        pause()
        if kind == .image {
            let picker = NSOpenPanel()
            picker.title = "Add an image layer"
            picker.allowedContentTypes = [.image]
            if picker.runModal() == .OK, let url = picker.url {
                do { try insertOverlay(Bitmap.load(url), name: url.deletingPathExtension().lastPathComponent) }
                catch { showError(error, title: "Couldn’t add this image") }
            }
            return
        }
        let layer = newLayer(kind)
        update { $0.overlays.append(layer) }
        selectLayer(layer)
    }

    private func newLayer(_ kind: OverlayType) -> VideoOverlay {
        let limits = project.bounds(at: sourceTime)
        let t = min(sourceTime, max(limits.lowerBound, limits.upperBound - 0.3))
        let region = project.region(at: t, pointer: pointer)
        return VideoOverlay(kind: kind, start: t, end: min(limits.upperBound, t + 2.25),
                            center: region.center, width: 0.32 * region.width, height: 0.16 * region.height,
                            color: kind == .outline ? .coral : .white)
    }

    func insertOverlay(_ image: CGImage, name: String) throws {
        let id = UUID()
        let file = files.placedImage(id, in: item)
        var layer = newLayer(.image)
        let region = project.region(at: layer.start, pointer: pointer)
        let available = CGSize(width: region.width * source.size.width, height: region.height * source.size.height)
        let size = image.size * image.size.fit(in: available * 0.42)
        layer.imageID = id
        layer.width = (size.width / source.size.width).clamped(0.000001, 1)
        layer.height = (size.height / source.size.height).clamped(0.000001, 1)
        layer.text = name
        try Bitmap.encode(image).write(to: file, options: .atomic)
        source.overlayImages[id] = image
        update { $0.overlays.append(layer) }
        selectLayer(layer)
    }

    func resizeOverlay(_ size: CGSize) {
        guard let layer = overlay, let i = project.overlays.firstIndex(where: { $0.id == layer.id }) else { return }
        var adjusted = CGSize(width: size.width.clamped(0.001, 1), height: size.height.clamped(0.001, 1))
        if layer.kind == .image, let id = layer.imageID, let image = source.overlayImages[id] {
            let aspect = image.size.aspect / source.size.aspect
            adjusted.width = min(adjusted.width, aspect)
            adjusted.height = adjusted.width / aspect
        }
        update("size-\(layer.id)") { p in
            p.overlays[i].width = adjusted.width
            p.overlays[i].height = adjusted.height
        }
    }

    func spanClip() {
        guard let layer = overlay else { return }
        let clip = project.clips[project.map(position).index]
        retime(id: layer.id, panel: .overlay, range: clip.start...clip.end)
    }

    func place(_ normalized: CGPoint) {
        let area = project.region(at: sourceTime, pointer: pointer)
        let target = (area.origin + normalized.scaled(to: area.size)).clamped(to: .init(x: 0, y: 0, width: 1, height: 1))
        if panel == .zoom {
            setZoomFocus(target)
        } else if panel == .overlay, let i = project.overlays.firstIndex(where: { $0.id == overlayID }) {
            update("position-\(i)") { $0.overlays[i].center = target }
        }
    }

    func setZoomFocus(_ point: CGPoint) {
        guard let i = project.zooms.firstIndex(where: { $0.id == zoomID }) else { return }
        let cue = project.zooms[i]
        if sourceTime < cue.start || sourceTime >= cue.end { selectZoom(cue) }
        update("focus-\(i)") {
            $0.zooms[i].center = point.clamped(to: .init(x: 0, y: 0, width: 1, height: 1))
            $0.zooms[i].followsPointer = false
        }
    }

    func exportStill() {
        pause()
        Task {
            do {
                let recipe = try await MoviePipeline.make(source: source, project: project, pointer: pointer, edge: 4096, fps: 30, sound: false)
                let image = try await recipe.still(at: position)
                if !closed { still(image) }
            } catch { showError(error) }
        }
    }

    func export() {
        guard !isExporting else { return }
        let options = exportOptions
        let file = item.title.replacingOccurrences(of: "/", with: "-") + " - Edited." + options.format.rawValue.lowercased()
        guard let dest = saveDestination(title: "Export \(options.format.rawValue)", name: file, type: options.format.fileType) else { return }
        pause()
        progress = 0
        exportTask = Task { [weak self, source, project, pointer] in
            do {
                let recipe = try await MoviePipeline.make(source: source, project: project, pointer: pointer, edge: options.edge,
                                                          fps: options.rate, sound: options.format == .mp4)
                try await recipe.export(to: dest, options: options) { [weak self] value in
                    Task { @MainActor in
                        if let self, let old = self.progress { self.progress = max(old, value) }
                    }
                }
                self?.exportSheet = false
                self?.notice("Exported \(dest.lastPathComponent)")
            } catch {
                if !Task.isCancelled { showError(error, title: "Export failed") }
            }
            self?.progress = nil
            self?.exportTask = nil
        }
    }
    func cancelExport() { exportTask?.cancel() }
}
extension StudioModel {
    func chooseAudio() {
        pause()
        let panel = NSOpenPanel()
        panel.title = "Add Audio"
        panel.prompt = "Add Audio"
        panel.message = "Add a local audio file at the playhead. A copy will stay with this project."
        panel.allowedContentTypes = [.audio]
        if panel.runModal() == .OK, let url = panel.url { Task { await importAudio(url) } }
    }

    func importAudio(_ url: URL) async {
        guard !importing, !isExporting, url.isFileURL, !closed else { return }
        importing = true
        defer { importing = false }
        pause()
        let at = position >= duration - 0.04 ? 0 : position
        let id = UUID()
        let ext = url.pathExtension.lowercased()
        let name = url.deletingPathExtension().lastPathComponent
        let placeholder = SoundFile(id: id, name: name, fileExtension: ext, duration: 1)
        guard placeholder.valid else { notice("Choose a local audio file such as WAV, MP3 or M4A"); return }
        let local = files.folder(item).appendingPathComponent(placeholder.fileName)
        do {
            try await Task.detached { try FileManager.default.copyItem(at: url, to: local) }.value
            let media = try await SoundSource.open(local)
            guard !closed else { try? FileManager.default.removeItem(at: local); return }
            let info = SoundFile(id: id, name: name, fileExtension: ext, duration: media.duration)
            guard info.valid else { throw UserFailure("This audio file is too long or has an unsupported format.") }
            let new = SoundClip(file: info, offset: at, start: 0, end: info.duration)
            source.soundFiles[id] = media
            update { $0.sounds.append(new) }
            soundID = new.id
            panel = .audio
            position = at
            loadWaveforms()
        } catch {
            try? FileManager.default.removeItem(at: local)
            showError(error, title: "Couldn’t add the audio")
        }
    }

    private func loadWaveforms() {
        waveformTask?.cancel()
        let missing = source.soundFiles.filter { waveforms[$0.key] == nil }
        waveformTask = Task { [weak self] in
            for (id, file) in missing {
                guard !Task.isCancelled else { return }
                if let bins = try? await file.waveform(), !Task.isCancelled { self?.waveforms[id] = bins }
            }
        }
    }

    func setSound(_ value: SoundClip, field: String) {
        guard let i = project.sounds.firstIndex(where: { $0.id == value.id }) else { return }
        update("audio-\(value.id)-\(field)") { $0.sounds[i] = value }
    }

    func soundBinding(_ path: WritableKeyPath<SoundClip, Double>) -> Binding<Double> {
        Binding(get: { self.sound?[keyPath: path] ?? 0 }, set: { v in
            guard var current = self.sound else { return }
            if path == \.start { current.start = v.clamped(0, max(0, current.end - 0.04)) }
            else if path == \.end { current.end = v.clamped(min(current.file.duration, current.start + 0.04), current.file.duration) }
            else { current[keyPath: path] = v }
            self.setSound(current, field: "\(path)")
        })
    }

    func fadeBinding(_ path: WritableKeyPath<Fades, Double>) -> Binding<Double> {
        Binding(get: { self.clip.fades?[keyPath: path] ?? 0 }, set: { v in
            let i = self.clipIndex
            self.update("fade-\(i)-\(path)") { p in
                var fades = p.clips[i].fades ?? Fades()
                fades[keyPath: path] = v
                p.clips[i].fades = fades == Fades() ? nil : fades
            }
        })
    }
}
