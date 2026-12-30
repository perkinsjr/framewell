import SwiftUI

struct NoticeBanner: View {
    let title: String
    let icon: String
    var body: some View {
        HStack(spacing: 9) {
            Image(systemName: icon).font(.system(size: 15, weight: .semibold))
                .foregroundStyle(icon == "exclamationmark.triangle" ? Ink(0xFFB366).color : Ink(0xB0BFFF).color)
            Text(title).font(.system(size: 13, weight: .medium)).lineLimit(2).foregroundStyle(.white)
                .fixedSize(horizontal: false, vertical: true)
        }.padding(.horizontal, 17).frame(maxWidth: 470, minHeight: 39)
            .fixedSize(horizontal: true, vertical: true)
            .background(Ink(0x171719, alpha: 0.97).color, in: RoundedRectangle(cornerRadius: 9))
            .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(.white.opacity(0.2), lineWidth: 0.8))
    }
}

private struct DragGrip: View {
    var body: some View {
        HStack(spacing: 3) {
            ForEach(0..<2, id: \.self) { _ in
                VStack(spacing: 3) {
                    ForEach(0..<3, id: \.self) { _ in Circle().frame(width: 2.5, height: 2.5) }
                }
            }
        }.opacity(0.42).help("Drag to move").accessibilityHidden(true)
    }
}

struct RecordingBar: View {
    static let size = CGSize(width: 232, height: 49)
    let phase: RecordingSession.Phase
    let elapsed: TimeInterval
    let toggle: () -> Void
    let stop: () -> Void
    private var paused: Bool { phase == .paused }
    private var active: Bool { paused || phase == .running }
    private var title: String {
        switch phase {
        case .starting: return "Starting"
        case .pausing: return "Pausing"
        case .finishing, .finished: return "Saving"
        case .paused, .running: return elapsed.clock()
        }
    }
    var body: some View {
        let light = paused ? Ink(0xFFB955).color : Ink(0xFF6857).color
        HStack(spacing: 8) {
            DragGrip()
            Circle().fill(light).frame(width: 9, height: 9)
                .background(Circle().fill(light.opacity(0.18)).frame(width: 17, height: 17))
                .padding(.leading, 4).accessibilityHidden(true)
            Text(title).font(.system(size: 14, weight: .semibold, design: .monospaced)).tracking(-0.4)
                .foregroundStyle(paused ? light : .white)
                .lineLimit(1).minimumScaleFactor(0.75)
                .accessibilityLabel(paused ? "Paused at \(title)" : title)
            Spacer(minLength: 0)
            Button(action: toggle) {
                Image(systemName: paused ? "play.fill" : "pause.fill").font(.system(size: 12, weight: .semibold))
                    .frame(width: 30, height: 30).background(.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 6))
            }.buttonStyle(.plain).help(paused ? "Resume" : "Pause").disabled(!active).accessibilityLabel(paused ? "Resume" : "Pause")
            Button(action: stop) {
                HStack(spacing: 5) {
                    Image(systemName: "stop.fill").font(.system(size: 10, weight: .semibold))
                    Text("Stop").font(.system(size: 12, weight: .semibold)).lineLimit(1).fixedSize()
                }.padding(.horizontal, 11).frame(height: 30)
                    .background(Ink(0xCC3324).color, in: RoundedRectangle(cornerRadius: 6))

            }.buttonStyle(.plain).fixedSize().disabled(!active)
        }.padding(.leading, 14).padding(.trailing, 10).foregroundStyle(.white)
            .frame(width: Self.size.width, height: Self.size.height)
            .background(Ink(0x171719, alpha: 0.97).color, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).inset(by: 0.8).strokeBorder(.white.opacity(0.17), lineWidth: 0.7).allowsHitTesting(false))
    }
}

struct ScrollingBar: View {
    static let size = CGSize(width: 506, height: 60)
    let message: String
    let dimensions: String
    let warning: Bool
    let advanced: Bool
    let finishing: Bool
    @Binding var axis: ScrollAxis
    let finish: () -> Void
    let cancel: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            DragGrip()
            Glyph(symbol: warning ? "exclamationmark.triangle.fill" : (axis == .down ? "arrow.up.and.down.square" : "arrow.left.and.right.square"),
                  color: warning ? .ember : .brand, size: 33)
            VStack(alignment: .leading, spacing: 3) {
                Text(message).font(.system(size: 13, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.88)
                Text(dimensions + " px").foregroundStyle(Color.quiet).font(.system(size: 11.5, design: .monospaced))
            }.frame(maxWidth: .infinity, alignment: .leading)
            SegmentStrip(selection: $axis, items: ScrollAxis.allCases, height: 31, name: { "Scroll \($0.rawValue.lowercased())" }) { value in
                HStack(spacing: 4) {
                    Image(systemName: value == .down ? "arrow.down" : "arrow.right").font(.system(size: 11, weight: .semibold))
                    Text(value.rawValue).font(.system(size: 11.5, weight: .medium))
                }.frame(width: 59)
            }.disabled(advanced || finishing)
            Button("Finish", action: finish).buttonStyle(PrimaryStyle(height: 32)).disabled(finishing)
            ToolIcon("xmark", "Cancel capture", action: cancel).disabled(finishing)
        }.padding(.leading, 14).padding(.trailing, 9)
            .frame(width: Self.size.width, height: Self.size.height)
            .foregroundStyle(Color.ink)
            .background(Color.panel, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.rule, lineWidth: 0.9).allowsHitTesting(false))
    }
}
