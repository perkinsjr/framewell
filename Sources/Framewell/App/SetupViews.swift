import SwiftUI
import ServiceManagement
import AVFoundation
import Carbon

@MainActor
final class Permissions: ObservableObject {
    @Published var canCapture = CGPreflightScreenCaptureAccess()
    @Published var requested = false
    @Published var mic = AVCaptureDevice.authorizationStatus(for: .audio)
    func refresh() {
        canCapture = CGPreflightScreenCaptureAccess()
        mic = AVCaptureDevice.authorizationStatus(for: .audio)
    }
    func request() {
        if !canCapture && !requested {
            requested = true
            canCapture = CGRequestScreenCaptureAccess()
            refresh()
        } else { system("ScreenCapture") }
    }
    func system(_ section: String) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_\(section)") {
            NSWorkspace.shared.open(url)
        }
    }
}

struct SettingsView: View {
    @ObservedObject var settings: Settings
    @ObservedObject var hotkeys: Shortcuts
    @ObservedObject var permissions: Permissions
    @ObservedObject var updater: Updater
    let update: () -> Void
    @State private var page = 0
    @State private var launch = SMAppService.mainApp.status == .enabled
    @State private var waiting: CaptureAction?
    @State private var monitor: Any?
    @State private var keyNote = ""
    init(settings: Settings, hotkeys: Shortcuts, permissions: Permissions, updater: Updater,
         update: @escaping () -> Void = {}, startingPage: Int = 0) {
        self.settings = settings
        self.hotkeys = hotkeys
        self.permissions = permissions
        self.updater = updater
        self.update = update
        _page = State(initialValue: startingPage)
    }

    static let size = CGSize(width: 720, height: 640)
    @Environment(\.accessibilityReduceMotion) private var reduce
    private let pages = [("General", "gearshape"), ("Shortcuts", "keyboard"), ("Recording", "record.circle"), ("Privacy", "hand.raised")]

    var body: some View {
        GeometryReader { proxy in
            let compact = proxy.size.width < 680
            HStack(spacing: 0) {
                if !compact {
                    sidebar
                    Hairline(vertical: true).ignoresSafeArea(.container, edges: .top)
                }
                VStack(spacing: 0) {
                    if compact {
                        IndexStrip(selection: $page, items: Array(pages.indices), height: 28, name: { pages[$0].0 }) { index in
                            IconGroupLabel(symbol: pages[index].1, title: pages[index].0)
                                .font(.system(size: 12))
                        }.padding(.horizontal, 18).padding(.vertical, 6)
                    }
                    ScrollView {
                        VStack(alignment: .leading, spacing: 16) {
                            heading
                            switch page {
                            case 1: shortcuts
                            case 2: recording
                            case 3: privacy
                            default: general
                            }
                        }.frame(maxWidth: 610).padding(.horizontal, compact ? 18 : 25)
                            .padding(.top, 9).padding(.bottom, 20)
                            .frame(maxWidth: .infinity)
                    }.id(page)
                }
            }
        }.foregroundStyle(Color.ink).background(Color.panel.ignoresSafeArea(.container, edges: .top))
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                permissions.refresh()
                launch = SMAppService.mainApp.status == .enabled
            }.onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in stopWaiting() }
            .onChange(of: page) { stopWaiting() }
            .onDisappear { stopWaiting() }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 1) {
            Color.clear.frame(height: 10)
            ForEach(pages.indices, id: \.self) { index in
                let selected = index == page
                Button { page = index } label: {
                    HStack(spacing: 8) {
                        Image(systemName: pages[index].1).font(.system(size: 13))
                            .frame(width: 18).foregroundStyle(selected ? Color.brand : Color.quiet)
                        Text(pages[index].0).font(.system(size: 13, weight: selected ? .medium : .regular)).foregroundStyle(Color.ink)
                        Spacer()
                    }.padding(.horizontal, 8).frame(height: 28)
                        .background(selected ? Color.selection : .clear, in: RoundedRectangle(cornerRadius: 6))
                }.buttonStyle(RowStyle()).accessibilityAddTraits(selected ? .isSelected : [])
            }
            Spacer(minLength: 0)
        }.padding(.horizontal, 8).frame(width: 176)
            .background(Color.chrome.ignoresSafeArea(.container, edges: .top))
    }

    private var heading: some View {
        HStack {
            switch page {
            case 1:
                title("Shortcuts")
                Spacer()
                Button("Restore defaults") {
                    stopWaiting()
                    settings.value.shortcuts.removeAll()
                }.buttonStyle(SoftButtonStyle())
            case 2: title("Recording")
            case 3: title("Privacy")
            default: title("General")
            }
        }.frame(height: 30)
    }

    private func title(_ name: String) -> some View {
        Text(name).font(.heading(17)).accessibilityAddTraits(.isHeader)
    }

    private var general: some View {
        Group {
            PreferencesGroup {
                SwitchLine(title: "Launch at login", icon: "power", on: Binding(get: { launch }, set: setLaunch))
                PreferenceChoice(title: "Keep local history", icon: "clock.arrow.circlepath") {
                    ChoiceMenu(title: "Keep local history", choice: $settings.value.days, options: [1, 3, 7, 14, 30], compact: true) { $0 == 1 ? "1 day" : "\($0) days" }
                }.help("Originals and edits expire together. Files you save outside history are kept separately.")
            }
            PreferencesGroup(title: "Updates") {
                SwitchLine(title: "Install updates automatically", icon: "arrow.down.circle",
                           on: $updater.automatic).disabled(!updater.enabled)
                    .help("Framewell installs an update when you quit or when your Mac is idle.")
                PreferenceChoice(title: updateStatus, icon: "app.badge") {
                    if updater.waiting != nil {
                        Button(updater.actionTitle, action: update).buttonStyle(PrimaryStyle(height: 26))
                            .disabled(updater.actionTitle == "Downloading…")
                    } else if updater.enabled {
                        Button(updater.phase == .checking ? "Checking…" : "Check now") { Task { await updater.check() } }
                            .buttonStyle(SoftButtonStyle(height: 26)).disabled(updater.phase == .checking)
                    }
                }
            }
            PreferencesGroup(title: "After a screenshot") {
                SwitchLine(title: "Copy to clipboard", icon: "doc.on.doc", on: $settings.value.copy)
                SwitchLine(title: "Show a draggable preview", icon: "rectangle.on.rectangle", on: $settings.value.preview)
                if settings.value.preview {
                    HStack(spacing: 17) {
                        CornerPicker(corner: $settings.value.corner)
                        VStack(alignment: .leading, spacing: 10) {
                            PreferenceChoice(title: "Position") {
                                ChoiceMenu(title: "Preview position", choice: $settings.value.corner, options: Corner.allCases, compact: true) { $0.rawValue }
                            }
                            PreferenceChoice(title: "Dismiss") {
                                ChoiceMenu(title: "Dismiss preview", choice: $settings.value.previewTime, options: [0,3,5,8,12,20], compact: true) { $0 == 0 ? "Manually" : "After \($0) seconds" }
                            }
                        }
                    }.padding(.vertical, 5)
                }
                SwitchLine(title: "Also save a PNG file", icon: "square.and.arrow.down", on: $settings.value.autoSave)
                if settings.value.autoSave {
                    HStack(spacing: 10) {
                        Image(systemName: "folder").foregroundStyle(Color.brand)
                        Text(settings.value.folder).font(.system(size: 12)).lineLimit(1).truncationMode(.middle)
                        Spacer(minLength: 0)
                        Button("Choose…", action: chooseDirectory).buttonStyle(SoftButtonStyle(height: 26))
                    }
                }
            }
            PreferencesGroup(title: "Capture") {
                SwitchLine(title: "Show the magnifier", icon: "plus.magnifyingglass", on: $settings.value.magnifier)
                SwitchLine(title: "Include the pointer in screenshots", icon: "cursorarrow", on: $settings.value.showCursor)
                SwitchLine(title: "Hide desktop icons in captures", icon: "desktopcomputer", on: $settings.value.hideIcons)
                PreferenceChoice(title: "Timed capture delay", icon: "timer") {
                    ChoiceMenu(title: "Timed capture delay", choice: $settings.value.timer, options: [3,5,10], compact: true) { "\($0) seconds" }
                }
            }
        }
    }

    private var updateStatus: String {
        if !updater.enabled { return "Framewell \(updater.version). Local builds don’t update." }
        switch updater.phase {
        case .current: return "Framewell \(updater.version) is up to date"
        case .available(let release), .downloading(let release): return "Framewell \(release.version) is available"
        case .ready(let release): return "Framewell \(release.version) is ready to install"
        case .failed(let reason): return reason
        case .idle, .checking: return "Framewell \(updater.version)"
        }
    }

    private func setLaunch(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
            launch = SMAppService.mainApp.status == .enabled
            if SMAppService.mainApp.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
        } catch { showError(error) }
    }

    private func chooseDirectory() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        if panel.runModal() == .OK, let url = panel.url { settings.value.folder = url.path }
    }

    private var shortcuts: some View {
        VStack(alignment: .leading, spacing: 13) {
            PreferencesGroup(height: 38) {
                ForEach(CaptureAction.allCases) { action in
                    let binding = settings.value.shortcut(action)
                    HStack(spacing: 10) {
                        Image(systemName: action.icon).font(.system(size: 14)).foregroundStyle(Color.quiet).frame(width: 20)
                        Text(action.label).font(.system(size: 13))
                        Spacer(minLength: 4)
                        if hotkeys.conflicts.contains(action) {
                            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Color.ember)
                                .help("This shortcut is in use. Choose a new one.").accessibilityLabel("Shortcut in use")
                        }
                        Button {
                            if waiting == action { stopWaiting() } else { listen(action) }
                        } label: {
                            Group {
                                if waiting == action {
                                    Text("Press keys…").font(.system(size: 12, weight: .medium)).foregroundStyle(Color.brand)
                                } else { KeyCaps(shortcut: binding) }
                            }.frame(minWidth: 90, minHeight: 28, alignment: .trailing).padding(.horizontal, 7)
                                .background(waiting == action ? Color.selection : .clear, in: RoundedRectangle(cornerRadius: 8))
                        }.buttonStyle(RowStyle())
                            .accessibilityLabel("Change \(action.title) shortcut")
                            .accessibilityValue(waiting == action ? "Waiting for keys" : binding.display)
                            .help("Click to record a new shortcut")
                        Button {
                            stopWaiting()
                            var key = binding
                            key.enabled.toggle()
                            settings.value.shortcuts[action.rawValue] = key
                        } label: {
                            Image(systemName: binding.enabled ? "xmark.circle" : "arrow.clockwise")
                                .foregroundStyle(Color.quiet).font(.system(size: 14, weight: .medium))
                                .frame(width: 26, height: 26)
                        }.buttonStyle(RowStyle(radius: 7)).help(binding.enabled ? "Disable shortcut" : "Enable shortcut")
                            .accessibilityLabel("\(binding.enabled ? "Disable" : "Enable") \(action.title)")
                    }
                }
            }
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: hotkeys.conflicts.isEmpty ? "info.circle" : "exclamationmark.triangle")
                Text(shortcutHint).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
            }.font(.system(size: 12)).foregroundStyle(hotkeys.conflicts.isEmpty ? Color.quiet : Color.ember)
                .padding(.horizontal, 3)
        }
    }

    private var shortcutHint: String {
        if !keyNote.isEmpty { return keyNote }
        if waiting != nil { return "Press a key combination, or press Escape to cancel." }
        if !hotkeys.conflicts.isEmpty { return "The marked combinations are already in use. Click a shortcut to choose another one." }
        return "Click a shortcut to change it. Press Escape to cancel. Framewell leaves your macOS shortcuts in place."
    }
    private func listen(_ action: CaptureAction) {
        stopWaiting()
        waiting = action
        hotkeys.clear()
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == 53 { stopWaiting(); return nil }
            guard let combo = Shortcut(event) else {
                keyNote = "Include Control, Option or Command with a letter, number or symbol."
                return nil
            }
            if CaptureAction.allCases.contains(where: { other in
                let saved = settings.value.shortcut(other)
                return other != action && saved.enabled && saved.code == combo.code && saved.modifiers == combo.modifiers
            }) {
                keyNote = "This shortcut is already used by another Framewell action."
                return nil
            }
            settings.value.shortcuts[action.rawValue] = combo
            stopWaiting()
            return nil
        }
    }
    private func stopWaiting() {
        guard waiting != nil else { return }
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        waiting = nil
        keyNote = ""
        hotkeys.register(settings.value)
    }

    private var recording: some View {
        VStack(alignment: .leading, spacing: 16) {
            SourcePicker(source: $settings.value.record.source)
            PreferencesGroup(height: 37) {
                PreferenceChoice(title: "Longest edge", icon: "arrow.up.left.and.arrow.down.right") {
                    ChoiceMenu(title: "Maximum recording size", choice: $settings.value.record.maxSize, options: [1280, 1920, 2560, 3840], compact: true) { "\($0) px" }
                }
                PreferenceChoice(title: "Frame rate", icon: "film") {
                    ChoiceMenu(title: "Frame rate", choice: $settings.value.record.fps, options: [30,60], compact: true) { "\($0) fps" }
                }
                SwitchLine(title: "Microphone", icon: "mic", on: $settings.value.record.mic)
                SwitchLine(title: "Mac audio", icon: "speaker.wave.2", on: $settings.value.record.macAudio)
            }
            PreferencesGroup(title: "Cursor effects", height: 37) {
                SwitchLine(title: "Editable cursor and clicks", icon: "cursorarrow.motionlines", on: $settings.value.record.trackPointer)
                SwitchLine(title: "Show cursor", icon: "cursorarrow", on: $settings.value.record.cursor)
                SwitchLine(title: "Animate clicks", icon: "cursorarrow.click", on: $settings.value.record.clicks)
                    .disabled(!settings.value.record.trackPointer)
                SwitchLine(title: "Create smart zooms from clicks", icon: "plus.magnifyingglass", on: $settings.value.record.zoom)
                    .disabled(!settings.value.record.trackPointer)
            }
            note(settings.value.record.trackPointer ?
                 "Framewell saves cursor positions and clicks inside the recorded area so you can adjust them in the editor." :
                 "Visible pointers are recorded directly in the video. Enable the editable track to add click effects or smart zooms.")
        }
    }

    private var privacy: some View {
        VStack(alignment: .leading, spacing: 15) {
            PreferencesGroup(title: "macOS permissions", height: 54) {
                PreferenceChoice(title: "Screen & System Audio", icon: "display") {
                    if permissions.canCapture { allowed }
                    else {
                        Button(permissions.requested ? "Open Settings…" : "Request Access…", action: permissions.request)
                            .buttonStyle(SoftButtonStyle())
                    }
                }
                PreferenceChoice(title: "Microphone", icon: "mic") {
                    if permissions.mic == .authorized { allowed }
                    else if permissions.mic == .notDetermined {
                        Text("Asked when needed").font(.system(size: 12)).foregroundStyle(Color.quiet)
                    } else {
                        Button("Open Settings…") { permissions.system("Microphone") }.buttonStyle(SoftButtonStyle())
                    }
                }
            }
            note("macOS may ask you to reopen Framewell after changing permissions. Microphone access is only needed to record your voice.")
            PreferencesGroup(title: "Your data", height: 60) {
                privacyLine("internaldrive", "Local history", "Originals and edits stay on this Mac for \(settings.value.days == 1 ? "one day" : "\(settings.value.days) days"). Files you save elsewhere are kept separately.")
                privacyLine("text.viewfinder", "On-device recognition", "Text and QR codes are read locally. Framewell has no cloud service and never uploads captures.")
                if updater.enabled {
                    privacyLine("arrow.down.circle", "Updates", "Framewell asks GitHub for the latest version at launch and once a day. The request doesn’t include captures or personal details.")
                }
                privacyLine("doc.on.clipboard", "Clipboard and saved files", "macOS and other apps can sync your clipboard and folders you choose. You control both in General.")
            }
        }
    }

    private var allowed: some View {
        IconGroupLabel(symbol: "checkmark.circle.fill", title: "Allowed")
            .foregroundStyle(Color.brand).font(.system(size: 12, weight: .semibold))
    }

    private func privacyLine(_ icon: String, _ title: String, _ description: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon).font(.system(size: 14)).foregroundStyle(Color.quiet).frame(width: 20)
            VStack(alignment: .leading, spacing: 5) {
                Text(title).font(.system(size: 13, weight: .semibold))
                note(description)
            }.frame(maxWidth: .infinity, alignment: .leading)
        }.padding(.vertical, 13)
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.system(size: 12.5)).lineSpacing(2).foregroundStyle(Color.quiet)
            .fixedSize(horizontal: false, vertical: true)
    }
}

private struct PreferenceChoice<Control: View>: View {
    let title: String
    var icon: String? = nil
    @ViewBuilder var control: () -> Control
    var body: some View {
        HStack(spacing: 11) {
            if let icon {
                Image(systemName: icon).font(.system(size: 14))
                    .frame(width: 20).foregroundStyle(Color.quiet)
            }
            Text(title).font(.system(size: 13))
            Spacer(minLength: 4)
            control()
        }
    }
}

private struct PreferencesGroup<Rows: View>: View {
    var title: String? = nil
    var height: CGFloat = 38
    @ViewBuilder var rows: () -> Rows
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let title {
                Text(title).font(.heading(13))
                    .accessibilityAddTraits(.isHeader).padding(.bottom, 7).padding(.leading, 2)
            }
            VStack(spacing: 0) {
                Group(subviews: rows()) { views in
                    ForEach(views) { view in
                        if view.id != views.first?.id { Hairline() }
                        view.frame(minHeight: height)
                    }
                }
            }.padding(.horizontal, 12).padding(.vertical, 2).controlSurface()
        }
    }
}

private struct CornerPicker: View {
    @Binding var corner: Corner
    @Environment(\.accessibilityReduceMotion) private var reduce
    @Namespace private var position
    var body: some View {
        Color.stage
            .overlay {
                VStack(spacing: 0) {
                    ForEach([true, false], id: \.self) { top in
                        HStack(spacing: 0) {
                            ForEach([false, true], id: \.self) { right in
                                let candidate: Corner = top ? (right ? .topRight : .topLeft) : (right ? .bottomRight : .bottomLeft)
                                Button { corner = candidate } label: {
                                    Color.clear.frame(maxWidth: .infinity, maxHeight: .infinity)
                                        .overlay(alignment: Alignment(horizontal: right ? .trailing : .leading, vertical: top ? .top : .bottom)) {
                                            if candidate == corner {
                                                RoundedRectangle(cornerRadius: 3).fill(Color.brand)
                                                    .frame(width: 30, height: 20)
                                                    .matchedGeometryEffect(id: "preview", in: position).padding(5)
                                            } else {
                                                RoundedRectangle(cornerRadius: 3).stroke(Color.quiet, lineWidth: 1)
                                                    .frame(width: 20, height: 13).padding(6)
                                            }
                                        }.contentShape(Rectangle())
                                }.buttonStyle(.plain).help(candidate.rawValue).accessibilityLabel(candidate.rawValue)
                                    .accessibilityAddTraits(candidate == corner ? .isSelected : [])
                            }
                        }
                    }
                }
            }
            .frame(width: 131, height: 79).clipShape(RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color.rule, lineWidth: 0.8).allowsHitTesting(false))
            .animation(reduce ? nil : .smooth(duration: 0.24), value: corner)
    }
}
