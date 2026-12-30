import SwiftUI

enum TimeEntry {
    /// Accept a number of seconds, minutes:seconds or hours:minutes:seconds.
    static func parse(_ text: String) -> Double? {
        let parts = text.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: ",", with: ".").split(separator: ":", omittingEmptySubsequences: false)
        guard (1...3).contains(parts.count) else { return nil }
        var value = 0.0
        for (i, part) in parts.enumerated() {
            guard !part.isEmpty, part.allSatisfy({ $0.isNumber || $0 == "." }),
                  let number = Double(part), number.isFinite, (i == 0 || number < 60),
                  (i == parts.count - 1 || !part.contains(".")) else { return nil }
            value = value * 60 + number
        }
        return value.isFinite ? value : nil
    }
}

struct TimeField: View {
    let label: String
    @Binding var time: Double
    var inline = false
    var begin: () -> Void = {}
    @State private var draft: String?
    @FocusState private var editing: Bool
    private func finish() {
        defer { draft = nil }
        guard let draft, draft != time.clock(fraction: true), let number = TimeEntry.parse(draft) else { return }
        time = number
    }
    var body: some View {
        Group {
            if draft != nil {
                TextField(label, text: Binding(get: { draft ?? "" }, set: { draft = $0 }))
                    .textFieldStyle(.plain).multilineTextAlignment(.center)
                    .focused($editing).onAppear { editing = true }
                    .onSubmit(finish).onExitCommand { draft = nil }
                    .onChange(of: editing) { if !editing { finish() } }
            } else {
                Button { begin(); draft = time.clock(fraction: true) } label: {
                    Text(time.clock(fraction: true)).lineLimit(1).minimumScaleFactor(0.76)
                        .frame(maxWidth: inline ? nil : .infinity, minHeight: 25).contentShape(Rectangle())
                }.buttonStyle(RowStyle(radius: 6))
                    .accessibilityLabel(label).accessibilityValue(time.clock(fraction: true))
            }
        }.font(.system(size: inline ? 12.5 : 11.5, weight: .medium, design: .monospaced))
            .frame(minWidth: inline ? 57 : 63, maxWidth: inline ? (time >= 3600 ? 92 : 74) : .infinity).frame(height: 25)
            .background(inline && !editing ? Color.clear : Color.surface, in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(editing ? Color.brand : inline ? .clear : Color.rule, lineWidth: 0.8))
            .help("Set \(label.lowercased()) in seconds or minutes and seconds")
    }
}

struct RangeSliders: View {
    @Binding var start: Double
    @Binding var end: Double
    let duration: Double
    @State private var movingStart: Bool?

    private var lower: Binding<Double> {
        Binding(get: { start }, set: { next in start = next.clamped(0, max(0, end - 0.04)) })
    }
    private var upper: Binding<Double> {
        Binding(get: { end }, set: { next in end = next.clamped(min(duration, start + 0.04), duration) })
    }

    var body: some View {
        VStack(spacing: 6) {
            GeometryReader { geo in
                let track = max(1, geo.size.width - 14)
                let a = (start / duration).clamped(0, 1) * track + 7
                let b = (end / duration).clamped(0, 1) * track + 7
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.adaptive(0xD6D5CE, 0x505053)).frame(height: 4)
                    Capsule().fill(Color.brand).frame(width: max(0, b - a), height: 4).offset(x: a)
                    handle.offset(x: a - 7)
                    handle.offset(x: b - 7)
                }.frame(maxHeight: .infinity).contentShape(Rectangle())
                    .overlay {
                        PointerSurface { event in
                            let next = (event.position.x - 7) / track * duration
                            let leading = movingStart ?? (event.start.x < (a + b) / 2)
                            movingStart = event.finished ? nil : leading
                            if leading { lower.wrappedValue = next } else { upper.wrappedValue = next }
                        }
                    }
            }.frame(height: 19)
                .accessibilityRepresentation {
                    VStack {
                        Slider(value: lower, in: 0...duration) { Text("In point") }
                        Slider(value: upper, in: 0...duration) { Text("Out point") }
                    }
                }
            HStack(spacing: 7) {
                Text("In")
                TimeField(label: "In point", time: lower)
                Text("Out").padding(.leading, 6)
                TimeField(label: "Out point", time: upper)
            }.font(.system(size: 12, weight: .medium))
        }
    }

    private var handle: some View {
        Circle().fill(.white)
            .overlay(Circle().strokeBorder(Color.black.opacity(0.18), lineWidth: 0.6))
            .frame(width: 14, height: 14)
            .shadow(color: .black.opacity(0.18), radius: 1.4, y: 0.8)
    }
}
