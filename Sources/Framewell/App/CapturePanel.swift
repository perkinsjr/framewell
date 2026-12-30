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
        CGSize(width: 348, height: canRepeat ? 454 : 416)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                FrameFan(count: 4).frame(width: 35, height: 25).padding(.trailing, 13)
                Wordmark(size: 21)
                Spacer()
                ToolIcon(hotkeys.conflicts.isEmpty ? "gearshape" : "exclamationmark.triangle", "Settings…") { perform(.settings) }
                more
            }.padding(.leading, 3).frame(height: 54)
            Rule(weight: 1.3)
            ForEach(navigation.actions) { action in
                command(action)
                if action == .history { Rule(weight: 1.3) }
                else { Color.rule.frame(height: 0.6) }
            }
            HStack(spacing: 0) {
                if hasLast {
                    footer("Edit last", .edit)
                    separator
                    footer("Preview", .preview)
                } else {
                    footer("Edit clipboard", .clipboard)
                }
                separator
                footer("Open…", .open)
            }.frame(maxHeight: .infinity)
        }.padding(.horizontal, 16)
            .frame(width: Self.size(canRepeat: repeatAvailable).width, height: Self.size(canRepeat: repeatAvailable).height)
            .foregroundStyle(Color.ink).background(Color.panel)
    }

    private var separator: some View { Color.ink.opacity(0.25).frame(width: 0.7, height: 14) }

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
            HStack(spacing: 13) {
                Image(systemName: action.icon).font(.system(size: 14, weight: .medium))
                    .frame(width: 19).foregroundStyle(active ? Color.white : Color.brand)
                Text(action.label).font(.system(size: 14, weight: .medium)).tracking(-0.18).lineLimit(1)
                if action == .delayed {
                    Text("\(settings.value.timer)s").font(.system(size: 11, weight: .medium, design: .monospaced)).opacity(0.78)
                }
                Spacer(minLength: 2)
                if hotkeys.conflicts.contains(action) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(active ? Color.white : Color.ember)
                        .help("Choose a different shortcut in Settings")
                } else {
                    IndexShortcut(shortcut: settings.value.shortcut(action)).opacity(active ? 1 : 0.66)
                }
            }.padding(.horizontal, 9).frame(height: 37)
                .foregroundStyle(active ? Color.white : Color.ink)
                .background(active ? Color.cobalt : .clear)
                .contentShape(Rectangle())
        }.buttonStyle(.plain)
            .onHover { inside in
                if inside { navigation.selected = action }
                else if navigation.selected == action { navigation.selected = nil }
            }
            .accessibilityAddTraits(active ? .isSelected : [])
    }

    private func footer(_ title: String, _ command: QuickCommand) -> some View {
        Button { perform(command) } label: {
            Text(title).font(.system(size: 13, weight: .semibold)).tracking(-0.2)
                .foregroundStyle(Color.brand).frame(maxWidth: .infinity, maxHeight: .infinity)
        }.buttonStyle(RowStyle(radius: 0))
    }
}
