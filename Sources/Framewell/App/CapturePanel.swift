import SwiftUI

enum QuickCommand {
    case capture(CaptureAction)
    case open, clipboard, example, welcome, settings, edit, preview, unlock, closePins, quit
    case update, releaseNotes, checkUpdates
}

/// Arrow navigation is scoped to the popover. The standard menu remains
/// available through secondary click and is used during active captures.
@MainActor
final class CaptureNavigation: ObservableObject {
    @Published var selected: CaptureAction?
    let actions: [CaptureAction]
    init(canRepeat: Bool) {
        actions = [.area, .window, .display, .recording, .scroll, .text, .delayed] +
            (canRepeat ? [.repeatArea] : []) + [.history]
    }
    func move(_ direction: Int) {
        if let selected, let index = actions.firstIndex(of: selected) {
            self.selected = actions[(index + actions.count + direction) % actions.count]
        } else { selected = direction > 0 ? actions.first : actions.last }
    }
}

struct CapturePanel: View {
    @ObservedObject var settings: Settings
    @ObservedObject var hotkeys: Shortcuts
    @ObservedObject var navigation: CaptureNavigation
    let updater: Updater
    /// Fixed while the panel is open, because the popover doesn't resize.
    let banner: Bool
    let hasLast: Bool
    let hasSample: Bool
    let pinCount: Int
    let locked: Bool
    let perform: (QuickCommand) -> Void
    private var repeatAvailable: Bool { navigation.actions.contains(.repeatArea) }

    static func size(canRepeat: Bool, banner: Bool = false) -> CGSize {
        CGSize(width: 312, height: (canRepeat ? 404 : 372) + (banner ? UpdateBanner.height : 0))
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                BrandLockup(size: 15)
                Spacer()
                ToolIcon(hotkeys.conflicts.isEmpty ? "gearshape" : "exclamationmark.triangle", "Settings…") { perform(.settings) }
                more
            }.padding(.leading, 8).frame(height: 44)
            if banner { UpdateBanner(updater: updater, perform: perform) }
            ForEach(navigation.actions) { action in
                if action == .scroll || action == .history {
                    Hairline().padding(.horizontal, 8).frame(height: 11)
                }
                command(action)
            }
            Spacer(minLength: 0)
            Hairline().padding(.horizontal, 8)
            HStack(spacing: 0) {
                if hasLast {
                    footer("Edit last", "pencil.tip", .edit)
                    footer("Preview", "eye", .preview)
                } else {
                    footer("Edit clipboard", "doc.on.clipboard", .clipboard)
                }
                footer("Open…", "folder", .open)
            }.frame(height: 44)
        }.padding(.horizontal, 8)
            .frame(width: Self.size(canRepeat: repeatAvailable).width, height: Self.size(canRepeat: repeatAvailable, banner: banner).height)
            .foregroundStyle(Color.ink).background(Color.panel)
    }

    private var more: some View {
        Menu {
            Button("Edit Image from Clipboard", systemImage: "doc.on.clipboard") { perform(.clipboard) }
            if pinCount > 0 {
                if locked { Button("Unlock Pinned Images", systemImage: "lock.open") { perform(.unlock) } }
                Button("Close All Pins (\(pinCount))", systemImage: "pin.slash") { perform(.closePins) }
            }
            Divider()
            if hasSample { Button("Try Sample Video", systemImage: "play.rectangle") { perform(.example) } }
            if updater.enabled { Button("Check for Updates…", systemImage: "arrow.clockwise") { perform(.checkUpdates) } }
            Button("Welcome to Framewell", systemImage: "questionmark.circle") { perform(.welcome) }
            Divider()
            Button("Quit Framewell", systemImage: "power") { perform(.quit) }
        } label: {
            Image(systemName: "ellipsis").font(.system(size: 14)).frame(width: 28, height: 28)
        }.menuStyle(.button).buttonStyle(RowStyle()).menuIndicator(.hidden).fixedSize()
            .accessibilityLabel("More commands").help("More commands")
    }

    private func command(_ action: CaptureAction) -> some View {
        let active = navigation.selected == action
        return Button { perform(.capture(action)) } label: {
            HStack(spacing: 12) {
                Image(systemName: action.icon).font(.system(size: 14))
                    .frame(width: 19).foregroundStyle(active ? Color.white : Color.ink)
                Text(action.label).font(.system(size: 13)).lineLimit(1)
                if action == .delayed {
                    Text("\(settings.value.timer)s").font(.system(size: 11)).monospacedDigit().opacity(0.78)
                }
                Spacer(minLength: 2)
                if hotkeys.conflicts.contains(action) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(active ? Color.white : Color.ember)
                        .help("Choose a different shortcut in Settings")
                } else if settings.value.shortcut(action).enabled {
                    Text(settings.value.shortcut(action).display).font(.system(size: 12)).tracking(1)
                        .foregroundStyle(active ? Color.white.opacity(0.85) : Color.quiet)
                }
            }.padding(.horizontal, 8).frame(height: 32)
                .foregroundStyle(active ? Color.white : Color.ink)
                .background(active ? Color.cobalt : .clear, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                .contentShape(Rectangle())
        }.buttonStyle(.plain)
            .onHover { inside in
                if inside { navigation.selected = action }
                else if navigation.selected == action { navigation.selected = nil }
            }
            .accessibilityAddTraits(active ? .isSelected : [])
    }

    private func footer(_ title: String, _ icon: String, _ command: QuickCommand) -> some View {
        Button { perform(command) } label: {
            IconGroupLabel(symbol: icon, title: title)
                .font(.system(size: 12))
                .frame(maxWidth: .infinity).frame(height: 28)
        }.buttonStyle(RowStyle())
    }
}
