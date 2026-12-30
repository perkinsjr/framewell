import SwiftUI

/// Each source shows the boundary the user will pick in the next step.
private struct SourceDiagram: View {
    let kind: SourceKind

    private func window(_ flower: Botanical) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 2.5) {
                ForEach([0xFF6059, 0xFFBB2F, 0x2ACC43], id: \.self) { tone in
                    Circle().fill(Color(rgb: tone)).frame(width: 3)
                }
                Spacer()
            }.padding(.leading, 4).frame(height: 8).background(.white)
            BotanicalImage(flower: flower)
        }.frame(width: 60, height: 40)
            .clipShape(RoundedRectangle(cornerRadius: 5))
            .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(.white.opacity(0.8)))
            .shadow(color: Color.midnight.opacity(0.22), radius: 3, y: 2)
    }

    var body: some View {
        ZStack {
            switch kind {
            case .area:
                BotanicalImage().frame(width: 76, height: 50).clipShape(RoundedRectangle(cornerRadius: 6))
                    .shadow(color: Color.midnight.opacity(0.14), radius: 4, y: 2)
                Rectangle().stroke(.white, style: StrokeStyle(lineWidth: 1.3, dash: [3, 2]))
                    .frame(width: 50, height: 32)
                    .overlay {
                        ForEach(0..<4, id: \.self) { i in
                            Circle().fill(.white).frame(width: 4, height: 4)
                                .offset(x: i.isMultiple(of: 2) ? -25 : 25, y: i < 2 ? -16 : 16)
                        }
                    }.shadow(color: .black.opacity(0.47), radius: 1, y: 0.5)
                Image(systemName: "cursorarrow").font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Color.midnight).shadow(color: .white, radius: 0.6)
                    .offset(x: 30, y: 22)
            case .window:
                window(.poppy).offset(x: 10, y: -7)
                window(.iris).offset(x: -10, y: 7)
            case .display:
                VStack(spacing: 0) {
                    BotanicalImage().frame(width: 76, height: 43)
                        .clipShape(RoundedRectangle(cornerRadius: 4))
                        .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Color.midnight, lineWidth: 2))
                        .shadow(color: .black.opacity(0.15), radius: 4, y: 2)
                    LinearGradient(colors: [.gray, .gray.opacity(0.45)], startPoint: .top, endPoint: .bottom)
                        .frame(width: 14, height: 7)
                    Capsule().fill(.gray).frame(width: 20, height: 2)
                }
            }
        }.frame(width: 86, height: 58).accessibilityHidden(true)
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
                let shape = RoundedRectangle(cornerRadius: 15, style: .continuous)
                Button { source = item } label: {
                    VStack(spacing: 10) {
                        SourceDiagram(kind: item)
                        Text(item.rawValue).font(.system(size: 14, weight: .semibold)).tracking(-0.2)
                    }.foregroundStyle(active ? Color.brand : Color.ink)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(shape.fill(active ? Color.selection : Color.surface))
                        .overlay(shape.strokeBorder(active ? Color.brand : hovered == item ? Color.brand.opacity(0.58) : Color.rule, lineWidth: active ? 1.7 : 0.8))
                        .overlay(alignment: .topTrailing) {
                            if active {
                                Image(systemName: "checkmark.circle.fill").font(.system(size: 15))
                                    .symbolRenderingMode(.palette).foregroundStyle(.white, Color.cobalt)
                                    .padding(8).accessibilityHidden(true)
                            }
                        }
                        .contentShape(shape)
                }.buttonStyle(.plain)
                    .onHover { inside in
                        if inside { hovered = item }
                        else if hovered == item { hovered = nil }
                    }
                    .accessibilityLabel(item.rawValue).accessibilityAddTraits(active ? .isSelected : [])
            }
        }.frame(height: 113)
            .animation(reduce ? nil : .easeOut(duration: 0.12), value: source)
    }
}

struct RecordSetup: View {
    static let size = CGSize(width: 538, height: 478)
    @ObservedObject var settings: Settings
    let choose: () -> Void
    let cancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                DisplayHeading(lead: "Record", accent: "screen")
                Spacer()
                ChoiceMenu(title: "Frame rate", choice: $settings.value.record.fps, options: [30, 60]) { "\($0) fps" }
            }
            SourcePicker(source: $settings.value.record.source).padding(.top, 17).padding(.bottom, 16)
            VStack(spacing: 0) {
                SwitchLine(title: "Microphone", icon: "mic", on: $settings.value.record.mic)
                    .frame(height: 44)
                Hairline()
                SwitchLine(title: "Mac audio", icon: "speaker.wave.2", on: $settings.value.record.macAudio)
                    .frame(height: 44)
                Hairline()
                SwitchLine(title: "Editable cursor and clicks", icon: "cursorarrow.motionlines", on: $settings.value.record.trackPointer)
                    .frame(height: 44)
                    .help("Save the pointer path so you can adjust clicks and zooms later")
                Hairline()
                HStack(spacing: 11) {
                    Image(systemName: "timer").font(.system(size: 15, weight: .medium)).foregroundStyle(Color.brand).frame(width: 20)
                    Text("Countdown").font(.system(size: 13, weight: .medium))
                    Spacer()
                    ChoiceMenu(title: "Countdown", choice: $settings.value.record.countdown, options: [0, 3, 5, 10], compact: true) { $0 == 0 ? "Off" : "\($0) seconds" }
                }.frame(height: 47)
            }.padding(.horizontal, 16).padding(.vertical, 3).controlSurface()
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
                    .buttonStyle(SoftButtonStyle(height: 37, bordered: false)).keyboardShortcut(.cancelAction)
                Button(action: choose) {
                    HStack(spacing: 10) {
                        Text("Select \(settings.value.record.source.rawValue.lowercased())")
                        Image(systemName: "arrow.up.right").font(.system(size: 11, weight: .semibold))
                    }
                }.buttonStyle(PrimaryStyle(height: 38)).keyboardShortcut(.defaultAction)
            }
        }.padding(.horizontal, 26).padding(.top, 13).padding(.bottom, 22)
            .foregroundStyle(Color.ink).background(Color.panel)
    }
}
