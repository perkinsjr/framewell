import SwiftUI

/// Each source shows the boundary the user will pick in the next step.
private struct SourceDiagram: View {
    let kind: SourceKind
    let active: Bool

    var body: some View {
        let line = active ? Color.brand : Color.quiet
        let fill = active ? Color.brand.opacity(0.16) : Color.ink.opacity(0.07)
        ZStack {
            RoundedRectangle(cornerRadius: 5).strokeBorder(line.opacity(kind == .display ? 1 : 0.45), lineWidth: 1.5)
                .background(kind == .display ? fill : .clear, in: RoundedRectangle(cornerRadius: 5))
            switch kind {
            case .area:
                Rectangle().fill(fill).overlay(Rectangle().strokeBorder(line, style: .init(lineWidth: 1.5, dash: [4, 3])))
                    .frame(width: 38, height: 22)
            case .window:
                RoundedRectangle(cornerRadius: 3).fill(fill)
                    .overlay(alignment: .top) { line.frame(height: 1.5).offset(y: 6) }
                    .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(line, lineWidth: 1.5))
                    .frame(width: 40, height: 27)
            case .display: EmptyView()
            }
        }.frame(width: 66, height: 42).accessibilityHidden(true)
    }
}

struct SourcePicker: View {
    @Binding var source: SourceKind
    @State private var hovered: SourceKind?
    @Environment(\.accessibilityReduceMotion) private var reduce

    var body: some View {
        HStack(spacing: 10) {
            ForEach(SourceKind.allCases, id: \.self) { item in
                let active = source == item
                let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
                Button { source = item } label: {
                    VStack(spacing: 10) {
                        SourceDiagram(kind: item, active: active)
                        Text(item.rawValue).font(.system(size: 13, weight: .medium))
                    }.foregroundStyle(active ? Color.brand : Color.ink)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(shape.fill(active ? Color.selection : Color.group))
                        .overlay(shape.strokeBorder(active ? Color.brand : hovered == item ? Color.quiet : Color.rule, lineWidth: active ? 1.5 : 0.8))
                        .contentShape(shape)
                }.buttonStyle(.plain)
                    .onHover { inside in
                        if inside { hovered = item }
                        else if hovered == item { hovered = nil }
                    }
                    .accessibilityLabel(item.rawValue).accessibilityAddTraits(active ? .isSelected : [])
            }
        }.frame(height: 96)
            .animation(reduce ? nil : .easeOut(duration: 0.12), value: source)
    }
}

struct RecordSetup: View {
    static let size = CGSize(width: 460, height: 376)
    @ObservedObject var settings: Settings
    let choose: () -> Void
    let cancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                DialogHeading(title: "Record screen")
                Spacer()
                ChoiceMenu(title: "Frame rate", choice: $settings.value.record.fps, options: [30, 60]) { "\($0) fps" }
            }
            SourcePicker(source: $settings.value.record.source).padding(.top, 10).padding(.bottom, 12)
            VStack(spacing: 0) {
                SwitchLine(title: "Microphone", icon: "mic", on: $settings.value.record.mic)
                    .frame(height: 40)
                Hairline()
                SwitchLine(title: "Mac audio", icon: "speaker.wave.2", on: $settings.value.record.macAudio)
                    .frame(height: 40)
                Hairline()
                SwitchLine(title: "Editable cursor and clicks", icon: "cursorarrow.motionlines", on: $settings.value.record.trackPointer)
                    .frame(height: 40)
                    .help("Save the pointer path so you can adjust clicks and zooms later")
                Hairline()
                HStack(spacing: 11) {
                    Image(systemName: "timer").font(.system(size: 14)).foregroundStyle(Color.quiet).frame(width: 20)
                    Text("Countdown").font(.system(size: 13))
                    Spacer()
                    ChoiceMenu(title: "Countdown", choice: $settings.value.record.countdown, options: [0, 3, 5, 10], compact: true) { $0 == 0 ? "Off" : "\($0) seconds" }
                }.frame(height: 40)
            }.padding(.horizontal, 12).controlSurface()
            Spacer(minLength: 12)
            HStack(spacing: 8) {
                let key = settings.value.shortcut(.recording)
                if key.enabled {
                    KeyCaps(shortcut: key, compact: true)
                    Text("to stop").font(.system(size: 12)).foregroundStyle(Color.quiet)
                } else {
                    Text("Stop from the menu bar").font(.system(size: 12)).foregroundStyle(Color.quiet)
                }
                Spacer()
                Button("Cancel", action: cancel)
                    .buttonStyle(SoftButtonStyle()).keyboardShortcut(.cancelAction)
                Button(action: choose) {
                    Text("Select \(settings.value.record.source.rawValue.lowercased())")
                }.buttonStyle(PrimaryStyle()).keyboardShortcut(.defaultAction)
            }
        }.padding(.horizontal, 20).padding(.top, 2).padding(.bottom, 18)
            .foregroundStyle(Color.ink).background(Color.chrome)
    }
}
