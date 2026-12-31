import SwiftUI

struct Welcome: View {
    static let size = CGSize(width: 864, height: 500)
    @ObservedObject var permissions: Permissions
    @ObservedObject var settings: Settings
    var perform: (CaptureAction) -> Void
    var open: () -> Void
    var done: () -> Void
    var example: (() -> Void)?
    var editSelection: (CGImage) -> Void = { _ in }
    var pasteboard: NSPasteboard = .general

    var body: some View {
        GeometryReader { proxy in
            let height = min(422, max(310, proxy.size.height - 78))
            let width = min(proxy.size.width * 0.765, height * 1.5)
            let compact = height < 385 || proxy.size.width < 790
            VStack(spacing: 0) {
                ZStack(alignment: .leading) {
                    SampleCapture(edit: editSelection, pasteboard: pasteboard)
                        .frame(width: width, height: width / 1.5)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                    Color.panel.frame(width: proxy.size.width * 0.385)
                    VStack(alignment: .leading, spacing: 0) {
                        BrandLockup(size: compact ? 15 : 16)
                            .accessibilityAddTraits(.isHeader)
                            .padding(.top, compact ? 37 : 48)
                        Spacer(minLength: 10)
                        headline(compact: compact)
                        Text(instruction)
                            .font(.system(size: compact ? 13 : 14))
                            .foregroundStyle(Color.quiet)
                            .lineSpacing(2).fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: compact ? 230 : 262, alignment: .leading)
                            .padding(.top, compact ? 10 : 17)
                        actions(compact: compact)
                            .padding(.top, compact ? 17 : 24)
                        Spacer().frame(height: compact ? 25 : 40)
                    }.padding(.leading, compact ? 24 : 32)
                }.frame(height: height).clipped()
                Hairline()
                footer
                    .padding(.horizontal, compact ? 24 : 32)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .foregroundStyle(Color.ink).background(Color.panel)
        .onExitCommand(perform: done)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in permissions.refresh() }
    }

    private func headline(compact: Bool) -> some View {
        Text("Capture, mark up\nand share your screen").font(.heading(compact ? 22 : 26)).tracking(-0.5)
            .fixedSize().accessibilityAddTraits(.isHeader)
    }

    private var instruction: String {
        if permissions.canCapture { return "Framewell is ready in your menu bar." }
        if permissions.requested { return "Enable Framewell in Screen & System Audio Recording, then reopen the app if asked." }
        return "Allow screen recording to capture other apps, or try the sample first."
    }

    @ViewBuilder private func actions(compact: Bool) -> some View {
        let height: CGFloat = compact ? 30 : 34
        if permissions.canCapture {
            HStack(spacing: 8) {
                Button { perform(.area) } label: {
                    IconGroupLabel(symbol: CaptureAction.area.icon, title: "Capture area")
                }.buttonStyle(PrimaryStyle(height: height))
                    .help(shortcut(.area))
                Button { perform(.recording) } label: {
                    HStack(spacing: 7) {
                        Image(systemName: "record.circle").font(.system(size: 13)).foregroundStyle(Color.ember)
                        Text("Record screen")
                    }
                }.buttonStyle(SoftButtonStyle(height: height)).help(shortcut(.recording))
            }
        } else {
            Button(action: permissions.request) {
                IconGroupLabel(symbol: "lock.open", title: permissions.requested ? "Open Settings…" : "Allow Access…", size: 14)
            }.buttonStyle(PrimaryStyle(height: height)).keyboardShortcut(.defaultAction)
        }
    }

    private func shortcut(_ action: CaptureAction) -> String {
        let binding = settings.value.shortcut(action)
        return action.label + (binding.enabled ? "  " + binding.display : "")
    }

    private var footer: some View {
        HStack(spacing: 25) {
            Button(action: open) { IconGroupLabel(symbol: "folder", title: "Open file…", size: 13) }
            if let example {
                Button(action: example) { IconGroupLabel(symbol: "play.rectangle", title: "Try sample", size: 13) }
                    .help("Open a sample recording in the video editor")
            }
            Button { perform(.history) } label: {
                IconGroupLabel(symbol: CaptureAction.history.icon, title: "Capture history", size: 13)
            }.help(shortcut(.history))
            Spacer(minLength: 1)
            if permissions.canCapture {
                Button("Done", action: done).buttonStyle(SoftButtonStyle()).keyboardShortcut(.defaultAction)
            } else {
                Button("Not now", action: done).foregroundStyle(Color.quiet)
            }
        }.buttonStyle(InlineActionStyle())
    }
}
