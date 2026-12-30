import SwiftUI

enum QuickCommand {
    case capture(CaptureAction)
    case open, clipboard, example, welcome, settings, edit, preview, unlock, closePins, quit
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
    let hasLast: Bool
    let hasSample: Bool
    let pinCount: Int
    let locked: Bool
    let perform: (QuickCommand) -> Void
    private var repeatAvailable: Bool { navigation.actions.contains(.repeatArea) }

    static func size(canRepeat: Bool) -> CGSize {
        CGSize(width: 360, height: canRepeat ? 488 : 450)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                BrandLockup()
                Spacer()
                ToolIcon(hotkeys.conflicts.isEmpty ? "gearshape" : "exclamationmark.triangle", "Settings…") { perform(.settings) }
                more
            }.padding(.leading, 6).padding(.trailing, 3).frame(height: 58)
            ForEach(navigation.actions) { action in
                if action == .scroll || action == .history {
                    Hairline().padding(.horizontal, 10).frame(height: 13)
                }
                command(action)
            }
            Spacer(minLength: 0)
            Hairline().padding(.horizontal, 10)
            HStack(spacing: 0) {
                if hasLast {
                    footer("Edit last", "pencil.tip", .edit)
                    footer("Preview", "eye", .preview)
                } else {
                    footer("Edit clipboard", "doc.on.clipboard", .clipboard)
                }
                footer("Open…", "folder", .open)
            }.frame(height: 54)
        }.padding(.horizontal, 10)
            .frame(width: Self.size(canRepeat: repeatAvailable).width, height: Self.size(canRepeat: repeatAvailable).height)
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
            Button("Welcome to Framewell", systemImage: "questionmark.circle") { perform(.welcome) }
            Divider()
            Button("Quit Framewell", systemImage: "power") { perform(.quit) }
        } label: {
            Image(systemName: "ellipsis").font(.system(size: 15, weight: .medium)).frame(width: 31, height: 31)
        }.menuStyle(.button).buttonStyle(RowStyle()).menuIndicator(.hidden).fixedSize()
            .accessibilityLabel("More commands").help("More commands")
    }

    private func command(_ action: CaptureAction) -> some View {
        let active = navigation.selected == action
        return Button { perform(.capture(action)) } label: {
            HStack(spacing: 12) {
                Image(systemName: action.icon).font(.system(size: 14, weight: .medium))
                    .frame(width: 19).foregroundStyle(active ? Color.white : action == .recording ? Color.ember : Color.brand)
                Text(action.label).font(.system(size: 14, weight: .medium)).tracking(-0.18).lineLimit(1)
                if action == .delayed {
                    Text("\(settings.value.timer)s").font(.system(size: 11, weight: .medium, design: .monospaced)).opacity(0.78)
                }
                Spacer(minLength: 2)
                if hotkeys.conflicts.contains(action) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(active ? Color.white : Color.ember)
                        .help("Choose a different shortcut in Settings")
                } else if settings.value.shortcut(action).enabled {
                    KeyCaps(shortcut: settings.value.shortcut(action), compact: true)
                }
            }.padding(.horizontal, 11).frame(height: 38)
                .foregroundStyle(active ? Color.white : Color.ink)
                .background(active ? Color.cobalt : .clear, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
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
                .font(.system(size: 13, weight: .medium)).tracking(-0.2)
                .frame(maxWidth: .infinity).frame(height: 34)
        }.buttonStyle(RowStyle(radius: 10))
    }
}
