import SwiftUI

struct Welcome: View {
    static let size = CGSize(width: 774, height: 480)
    @ObservedObject var permissions: Permissions
    @ObservedObject var settings: Settings
    var perform: (CaptureAction) -> Void
    var open: () -> Void
    var done: () -> Void
    var example: (() -> Void)?
    @State private var hovered: CaptureAction?
    @Environment(\.accessibilityReduceMotion) private var reduce

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 9) {
                    Wordmark(size: 62).accessibilityAddTraits(.isHeader)
                    Text("Screen capture for Mac").font(.system(size: 16, weight: .medium))
                        .tracking(-0.35).foregroundStyle(Color.brand)
                }.padding(.top, 8)
                Spacer()
                FrameFan(interactive: true).frame(width: 267, height: 169).padding(.trailing, -4)
            }.frame(height: 192).padding(.top, 16)
            Rule(weight: 1.6)
            ForEach([CaptureAction.area, .recording, .history]) { action in
                row(action)
                if action == .history { Rule(weight: 1.6) }
                else { Color.ink.opacity(0.31).frame(height: 0.7) }
            }
            Spacer(minLength: 0)
            HStack(spacing: 24) {
                Button(action: open) { IconGroupLabel(symbol: "folder", title: "Open file…", size: 14) }
                    .buttonStyle(InlineActionStyle())
                if let example {
                    Button(action: example) { IconGroupLabel(symbol: "play.rectangle", title: "Try sample", size: 15) }
                        .buttonStyle(InlineActionStyle()).help("Open a sample recording in the video editor")
                }
                Spacer(minLength: 4)
                if permissions.canCapture {
                    Text("\(settings.value.days)-day local history")
                        .font(.system(size: 12)).tracking(-0.12).foregroundStyle(Color.quiet)
                        .help("Manage automatic copying, draggable previews and local history in Settings")
                    Button("Done", action: done).buttonStyle(PrimaryStyle(height: 35)).keyboardShortcut(.defaultAction)
                } else {
                    HStack(spacing: 7) {
                        Image(systemName: "lock").font(.system(size: 13, weight: .medium))
                        Text(permissions.requested ? "Enable Framewell in Screen & System Audio Recording." : "Allow screen recording to capture other apps.")
                            .font(.system(size: 12)).fixedSize(horizontal: false, vertical: true)
                    }.foregroundStyle(Color.quiet).frame(maxWidth: 226, alignment: .leading)
                    Button(permissions.requested ? "Open Settings…" : "Allow Access…", action: permissions.request)
                        .buttonStyle(PrimaryStyle(height: 35)).keyboardShortcut(.defaultAction)
                }
            }.frame(height: 35)
        }.padding(.horizontal, 35).padding(.bottom, 26)
            .foregroundStyle(Color.ink).background(Color.panel)
            .onExitCommand(perform: done)
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in permissions.refresh() }
    }

    private func row(_ action: CaptureAction) -> some View {
        let active = hovered == action
        let needsAccess = !permissions.canCapture && action != .history
        return Button {
            if needsAccess { permissions.request() }
            else { perform(action) }
        } label: {
            HStack(spacing: 18) {
                Image(systemName: action.icon).font(.system(size: 19, weight: .medium))
                    .foregroundStyle(Color.brand).frame(width: 23)
                Text(action.label).font(.system(size: 23, weight: .medium)).tracking(-0.7)
                    .foregroundStyle(active ? Color.brand : Color.ink)
                Spacer()
                IndexShortcut(shortcut: settings.value.shortcut(action), size: 15)
                    .foregroundStyle(Color.ink.opacity(0.64))
                Image(systemName: "arrow.up.right").font(.system(size: 17, weight: .medium))
                    .foregroundStyle(Color.brand).frame(width: 29)
                    .offset(x: active && !reduce ? 3 : 0, y: active && !reduce ? -3 : 0)
            }.frame(height: 60).contentShape(Rectangle())
        }.buttonStyle(.plain)
            .onHover { inside in hovered = inside ? action : hovered == action ? nil : hovered }
            .animation(reduce ? nil : .easeOut(duration: 0.13), value: active)
            .accessibilityHint(needsAccess ? "Requires screen capture access" : "")
    }
}
