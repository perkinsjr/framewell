import Carbon
import SwiftUI
import ServiceManagement

enum CaptureAction: String, CaseIterable, Codable, Identifiable {
    case area, window, display, scroll, recording, text, history, repeatArea, delayed
    var id: String { rawValue }
    var title: String {
        switch self {
        case .area: return "Capture Area"
        case .window: return "Capture Window"
        case .display: return "Capture Display"
        case .scroll: return "Scrolling Capture"
        case .recording: return "Record Screen"
        case .text: return "Copy Text or QR Code"
        case .history: return "Capture History"
        case .repeatArea: return "Repeat Last Area"
        case .delayed: return "Timed Capture"
        }
    }
    var icon: String {
        switch self {
        case .area: return "viewfinder"
        case .window: return "macwindow"
        case .display: return "display"
        case .scroll: return "arrow.up.and.down.square"
        case .recording: return "record.circle"
        case .text: return "text.viewfinder"
        case .history: return "clock.arrow.circlepath"
        case .repeatArea: return "arrow.trianglehead.clockwise"
        case .delayed: return "timer"
        }
    }
    var shortcut: Shortcut {
        let index = Self.allCases.firstIndex(of: self)!
        let digits = [18, 19, 20, 21, 23, 22, 26, 28, 25]
        return Shortcut(code: UInt32(digits[index]), modifiers: UInt32(controlKey | optionKey), key: "\(index + 1)")
    }
}

struct Shortcut: Codable, Equatable {
    var code: UInt32
    var modifiers: UInt32
    var key: String
    var enabled = true
    var display: String {
        if !enabled { return "Off" }
        var title = ""
        if modifiers & UInt32(controlKey) != 0 { title += "⌃" }
        if modifiers & UInt32(optionKey) != 0 { title += "⌥" }
        if modifiers & UInt32(shiftKey) != 0 { title += "⇧" }
        if modifiers & UInt32(cmdKey) != 0 { title += "⌘" }
        return title + key
    }

    init(code: UInt32, modifiers: UInt32, key: String) {
        self.code = code
        self.modifiers = modifiers
        self.key = key
    }

    init?(_ event: NSEvent) {
        let flags = event.modifierFlags
        guard !flags.intersection([.command, .control, .option]).isEmpty else { return nil }
        guard var key = event.characters(byApplyingModifiers: [])?.uppercased(), !key.isEmpty else { return nil }
        if key == " " { key = "Space" }
        if key != "Space" && (key.count != 1 || key.unicodeScalars.contains(where: { $0.value < 32 || $0.value >= 0xF700 })) { return nil }
        var bits = 0
        if flags.contains(.command) { bits |= cmdKey }
        if flags.contains(.option) { bits |= optionKey }
        if flags.contains(.control) { bits |= controlKey }
        if flags.contains(.shift) { bits |= shiftKey }
        self.init(code: UInt32(event.keyCode), modifiers: UInt32(bits), key: key)
    }
}

@MainActor
final class Shortcuts: ObservableObject {
    private var refs = [EventHotKeyRef]()
    private var handler: EventHandlerRef?
    private var onPress: (CaptureAction) -> Void = { _ in }
    @Published var conflicts: Set<CaptureAction> = []

    func setup(_ action: @escaping (CaptureAction) -> Void) {
        onPress = action
        guard handler == nil else { return }
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            guard let event, let context else { return OSStatus(eventNotHandledErr) }
            var key = EventHotKeyID()
            guard GetEventParameter(event, EventParamName(kEventParamDirectObject),
                                    EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &key) == noErr,
                  key.signature == 0x46574C4C, Int(key.id) < CaptureAction.allCases.count else { return OSStatus(eventNotHandledErr) }
            let value = CaptureAction.allCases[Int(key.id)]
            let manager = Unmanaged<Shortcuts>.fromOpaque(context).takeUnretainedValue()
            DispatchQueue.main.async { manager.onPress(value) }
            return noErr
        }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), &handler)
    }

    func clear() {
        for key in refs { UnregisterEventHotKey(key) }
        refs.removeAll()
    }

    func register(_ config: Preferences) {
        clear()
        var failed: Set<CaptureAction> = []
        for (i, action) in CaptureAction.allCases.enumerated() {
            let key = config.shortcut(action)
            guard key.enabled else { continue }
            var ref: EventHotKeyRef?
            let identifier = EventHotKeyID(signature: 0x46574C4C, id: UInt32(i))
            if RegisterEventHotKey(key.code, key.modifiers, identifier, GetApplicationEventTarget(), 0, &ref) == noErr, let ref {
                refs.append(ref)
            } else { failed.insert(action) }
        }
        conflicts = failed
    }
}

enum Corner: String, Codable, CaseIterable {
    case bottomRight = "Bottom right", bottomLeft = "Bottom left", topRight = "Top right", topLeft = "Top left"
    var right: Bool { self == .bottomRight || self == .topRight }
    var top: Bool { self == .topRight || self == .topLeft }
}

enum SourceKind: String, Codable, CaseIterable {
    case area = "Area", window = "Window", display = "Display"
    var icon: String {
        switch self {
        case .area: return "viewfinder"
        case .window: return "macwindow"
        case .display: return "display"
        }
    }
}

struct RecordingOptions: Codable, Equatable {
    var source: SourceKind = .area
    var macAudio = false
    var mic = false
    var fps = 30
    var maxSize = 3840
    var countdown = 3
    var cursor = true
    var clicks = true
    var zoom = true
    var trackPointer = true
}

struct Preferences: Equatable, Codable {
    var copy = true
    var preview = true
    var previewTime = 8
    var corner = Corner.bottomRight
    var days = 7
    var autoSave = false
    var folder = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Pictures/Framewell").path
    var showCursor = false
    var magnifier = true
    var hideIcons = false
    var timer = 5
    var record = RecordingOptions()
    var shortcuts = [String: Shortcut]()
    func shortcut(_ mode: CaptureAction) -> Shortcut { shortcuts[mode.rawValue] ?? mode.shortcut }
}

struct LastArea: Codable, Equatable {
    var displayID: CGDirectDisplayID
    var rectangle: CGRect
}

@MainActor
final class Settings: ObservableObject {
    @Published var value: Preferences {
        didSet {
            if let data = try? JSONEncoder().encode(value) { store.set(data, forKey: "Preferences") }
            changed?(oldValue, value)
        }
    }
    @Published var lastArea: LastArea? {
        didSet { store.set(try? JSONEncoder().encode(lastArea), forKey: "LastArea") }
    }
    var changed: ((Preferences, Preferences) -> Void)?
    let store: UserDefaults
    init(store: UserDefaults = .standard) {
        self.store = store
        value = store.data(forKey: "Preferences").flatMap { try? JSONDecoder().decode(Preferences.self, from: $0) } ?? Preferences()
        lastArea = store.data(forKey: "LastArea").flatMap { try? JSONDecoder().decode(LastArea.self, from: $0) }
    }
}
