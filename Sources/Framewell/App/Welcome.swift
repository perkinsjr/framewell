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
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        GeometryReader { proxy in
            let height = min(422, max(310, proxy.size.height - 78))
            let width = min(proxy.size.width * 0.765, height * 1.5)
            let compact = height < 385 || proxy.size.width < 790
            VStack(spacing: 0) {
                ZStack(alignment: .leading) {
                    LinearGradient(colors: scheme == .dark
                        ? [Color(rgb: 0x12151E), Color(rgb: 0x21325B), Color(rgb: 0x536FBB)]
                        : [Color.panel, Color(rgb: 0xF0F4FB), Botanical.poppy.wash],
                        startPoint: .topLeading, endPoint: .trailing)
                    SampleCapture(edit: editSelection, pasteboard: pasteboard)
                        .frame(width: width, height: width / 1.5)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                    VStack(alignment: .leading, spacing: 0) {
                        BrandLockup(size: compact ? 18 : 21)
                            .accessibilityAddTraits(.isHeader)
                            .padding(.top, compact ? 37 : 48)
                        Spacer(minLength: 10)
                        headline(compact: compact)
                        Text(instruction)
                            .font(.system(size: compact ? 13 : 14, weight: .medium))
                            .foregroundStyle(Color.ink.opacity(0.77))
                            .lineSpacing(2).fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: compact ? 287 : 336, alignment: .leading)
                            .padding(.top, compact ? 10 : 17)
                        actions(compact: compact)
                            .padding(.top, compact ? 17 : 24)
                        Spacer().frame(height: compact ? 25 : 49)
                    }.padding(.leading, compact ? 29 : 44)
                }.frame(height: height).clipped()
                footer
                    .padding(.horizontal, compact ? 27 : 39)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .foregroundStyle(Color.ink).background(Color.panel)
        .onExitCommand(perform: done)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in permissions.refresh() }
    }

    private func headline(compact: Bool) -> some View {
        let size: CGFloat = compact ? 46 : 58
        return VStack(alignment: .leading, spacing: -size * 0.25) {
            Text("Every detail,").font(.indexHeading(size)).tracking(-size * 0.064)
            Text("captured.").font(.editorial(size * 1.27)).tracking(-size * 0.038)
                .foregroundStyle(Color.brand)
        }.fixedSize().padding(.leading, -2)
            .accessibilityElement(children: .ignore).accessibilityLabel("Every detail, captured.")
    }

    private var instruction: String {
        if permissions.canCapture { return "Framewell is ready in your menu bar." }
        if permissions.requested { return "Enable Framewell in Screen & System Audio Recording, then reopen the app if asked." }
        return "Allow screen recording to capture other apps, or try the sample first."
    }

    @ViewBuilder private func actions(compact: Bool) -> some View {
        let height: CGFloat = compact ? 37 : 42
        if permissions.canCapture {
            HStack(spacing: 12) {
                Button { perform(.area) } label: {
                    IconGroupLabel(symbol: CaptureAction.area.icon, title: "Capture area", size: 15)
                }.buttonStyle(PrimaryStyle(height: height))
                    .help(shortcut(.area))
                Button { perform(.recording) } label: {
                    HStack(spacing: 7) {
                        Image(systemName: "record.circle").font(.system(size: 15)).foregroundStyle(Color.ember)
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
            Button(action: open) { IconGroupLabel(symbol: "folder", title: "Open file…", size: 14) }
            if let example {
                Button(action: example) { IconGroupLabel(symbol: "play.rectangle", title: "Try sample", size: 15) }
                    .help("Open a sample recording in the video editor")
            }
            Button { perform(.history) } label: {
                IconGroupLabel(symbol: CaptureAction.history.icon, title: "Capture history", size: 15)
            }.help(shortcut(.history))
            Spacer(minLength: 1)
            if permissions.canCapture {
                Button("Done", action: done).buttonStyle(SoftButtonStyle(height: 33)).keyboardShortcut(.defaultAction)
            } else {
                Button("Not now", action: done).foregroundStyle(Color.quiet)
            }
        }.buttonStyle(InlineActionStyle())
    }
}
