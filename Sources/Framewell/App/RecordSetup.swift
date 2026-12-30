import SwiftUI

private struct SourceDiagram: View {
    let kind: SourceKind
    let active: Bool

    private var line: Color { active ? .white : .brand }
    private var ground: Color { active ? .cobalt : .panel }
    var body: some View {
        ZStack {
            switch kind {
            case .area:
                RoundedRectangle(cornerRadius: 1).stroke(line, style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                    .frame(width: 47, height: 30)
                    .overlay {
                        ForEach(0..<4, id: \.self) { i in
                            Rectangle().fill(line).frame(width: 4.5, height: 4.5)
                                .offset(x: i.isMultiple(of: 2) ? -23.5 : 23.5, y: i < 2 ? -15 : 15)
                        }
                    }
                Image(systemName: "cursorarrow").font(.system(size: 16, weight: .medium))
                    .foregroundStyle(line).offset(x: 29, y: 20)
            case .window:
                RoundedRectangle(cornerRadius: 4).stroke(line.opacity(0.65), lineWidth: 1.5)
                    .frame(width: 47, height: 29).offset(x: 6, y: -5)
                VStack(spacing: 0) {
                    HStack(spacing: 2) {
                        ForEach(0..<3, id: \.self) { _ in Circle().fill(line).frame(width: 2.5) }
                        Spacer()
                    }.padding(.leading, 4).frame(height: 8)
                    line.frame(height: 1.35)
                    Spacer()
                }.frame(width: 47, height: 30)
                    .background(ground).overlay(RoundedRectangle(cornerRadius: 4).stroke(line, lineWidth: 1.65))
                    .offset(x: -5, y: 4)
            case .display:
                VStack(spacing: 0) {
                    RoundedRectangle(cornerRadius: 4).stroke(line, lineWidth: 1.7).frame(width: 54, height: 32)
                        .overlay { FrameFan(count: 3, tint: line).frame(width: 26, height: 20) }
                    line.frame(width: 1.8, height: 6)
                    line.frame(width: 16, height: 1.7)
                }
            }
        }.frame(width: 80, height: 50).accessibilityHidden(true)
    }
}

struct SourcePicker: View {
    @Binding var source: SourceKind
    @Environment(\.accessibilityReduceMotion) private var reduce

    var body: some View {
        HStack(spacing: 0) {
            ForEach(SourceKind.allCases, id: \.self) { item in
                let active = source == item
                if item != .area { Hairline(vertical: true) }
                Button { source = item } label: {
                    VStack(spacing: 8) {
                        SourceDiagram(kind: item, active: active)
                        Text(item.rawValue).font(.system(size: 14, weight: .semibold)).tracking(-0.2)
                    }.foregroundStyle(active ? Color.white : Color.ink)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(active ? Color.cobalt : .clear)
                        .overlay(alignment: .topTrailing) {
                            if active {
                                Image(systemName: "checkmark").font(.system(size: 10, weight: .bold))
                                    .foregroundStyle(.white).padding(10).accessibilityHidden(true)
                            }
                        }
                }.buttonStyle(RowStyle(radius: 0))
                    .accessibilityLabel(item.rawValue).accessibilityAddTraits(active ? .isSelected : [])
            }
        }.frame(height: 111)
            .animation(reduce ? nil : .easeOut(duration: 0.12), value: source)
            .overlay(alignment: .top) { Rule() }.overlay(alignment: .bottom) { Rule() }
    }
}

struct RecordSetup: View {
    static let size = CGSize(width: 520, height: 450)
    @ObservedObject var settings: Settings
    let choose: () -> Void
    let cancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Record screen").font(.indexHeading(31)).tracking(-1.18).accessibilityAddTraits(.isHeader)
                Spacer()
                ChoiceMenu(title: "Frame rate", choice: $settings.value.record.fps, options: [30, 60]) { "\($0) fps" }
            }
            SourcePicker(source: $settings.value.record.source).padding(.top, 19).padding(.bottom, 12)
            SwitchLine(title: "Microphone", icon: "mic", on: $settings.value.record.mic)
                .frame(height: 41)
            Hairline()
            SwitchLine(title: "Mac audio", icon: "speaker.wave.2", on: $settings.value.record.macAudio)
                .frame(height: 41)
            Hairline()
            SwitchLine(title: "Editable cursor and clicks", icon: "cursorarrow.motionlines", on: $settings.value.record.trackPointer)
                .frame(height: 41)
                .help("Save the pointer path so you can adjust clicks and zooms later")
            Hairline()
            HStack(spacing: 11) {
                Image(systemName: "timer").font(.system(size: 15, weight: .medium)).foregroundStyle(Color.brand).frame(width: 20)
                Text("Countdown").font(.system(size: 13, weight: .medium))
                Spacer()
                ChoiceMenu(title: "Countdown", choice: $settings.value.record.countdown, options: [0,3,5,10], compact: true) { $0 == 0 ? "Off" : "\($0) seconds" }
            }.frame(height: 44)
            Spacer(minLength: 0)
            Rule()
            HStack(spacing: 8) {
                let key = settings.value.shortcut(.recording)
                if key.enabled {
                    IndexShortcut(shortcut: key, size: 13).foregroundStyle(Color.ink)
                    Text("to stop").font(.system(size: 12)).foregroundStyle(Color.quiet)
                } else {
                    Text("Stop from the menu bar").font(.system(size: 12)).foregroundStyle(Color.quiet)
                }
                Spacer()
                Button("Cancel", action: cancel)
                    .buttonStyle(SoftButtonStyle(height: 35, bordered: false)).keyboardShortcut(.cancelAction)
                Button(action: choose) {
                    HStack(spacing: 10) {
                        Text("Select \(settings.value.record.source.rawValue.lowercased())")
                        Image(systemName: "arrow.up.right").font(.system(size: 11, weight: .semibold))
                    }
                }.buttonStyle(PrimaryStyle(height: 35)).keyboardShortcut(.defaultAction)
            }.padding(.top, 18)
        }.padding(.horizontal, 26).padding(.top, 15).padding(.bottom, 22)
            .foregroundStyle(Color.ink).background(Color.panel)
    }
}
