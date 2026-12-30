import SwiftUI
import QuickLook

extension Notification.Name {
    static let focusCaptureSearch = Notification.Name("Framewell.FocusCaptureSearch")
}

enum HistoryFilter: String, CaseIterable {
    case all = "All captures", shots = "Screenshots", videos = "Recordings", long = "Scrolling"
    var icon: String {
        switch self {
        case .all: return "square.grid.2x2"
        case .shots: return "photo"
        case .videos: return "video"
        case .long: return "arrow.up.and.down.square"
        }
    }
    func includes(_ item: Capture) -> Bool {
        switch self {
        case .all: return true
        case .shots: return !item.isVideo
        case .videos: return item.isVideo
        case .long: return item.kind == .scrolling
        }
    }
    func matches(_ item: Capture, search: String) -> Bool {
        guard includes(item) else { return false }
        let term = search.trimmingCharacters(in: .whitespacesAndNewlines)
        if term.isEmpty { return true }
        if item.title.localizedCaseInsensitiveContains(term) || item.kind.rawValue.localizedCaseInsensitiveContains(term) {
            return true
        }
        let dimensions = term.replacingOccurrences(of: "×", with: "x").replacingOccurrences(of: " ", with: "")
        return (!dimensions.isEmpty && "\(item.width)x\(item.height)".localizedCaseInsensitiveContains(dimensions))
            || item.date.formatted().localizedCaseInsensitiveContains(term)
            || item.date.formatted(date: .long, time: .omitted).localizedCaseInsensitiveContains(term)
    }
}

enum HistoryLayout: String, CaseIterable {
    case grid = "Grid", list = "List"
    var symbol: String { self == .grid ? "square.grid.2x2.fill" : "list.bullet" }
}

struct HistoryView: View {
    static let size = CGSize(width: 1032, height: 734)
    @ObservedObject var library: Library
    @ObservedObject var settings: Settings
    let actions: CaptureActions
    let capture: () -> Void
    let record: () -> Void
    let open: () -> Void
    let preferences: () -> Void
    var dropped: ([URL]) -> Void = { _ in }
    @State var layout: HistoryLayout = .grid
    @State private var loadedLayout = false
    @State private var filter = HistoryFilter.all
    @State private var search = ""
    @State private var previewURL: URL?
    @State private var rename: Capture?
    @State private var isTargeted = false
    @FocusState private var searching: Bool

    private var groups: [(day: Date, items: [Capture])] {
        let filtered = library.items.filter { filter.matches($0, search: search) }
        return Dictionary(grouping: filtered) { Calendar.current.startOfDay(for: $0.date) }
            .map { (day: $0.key, items: $0.value) }.sorted { $0.day > $1.day }
    }

    var body: some View {
        let sections = groups
        GeometryReader { proxy in
            let compact = proxy.size.width < 885 || proxy.size.height < 450
            VStack(spacing: 0) {
                toolbar(compact: compact)
                    .padding(.horizontal, compact ? 17 : 28)
                if sections.isEmpty { empty(compact: compact) }
                else { content(sections, compact: compact) }
            }.foregroundStyle(Color.ink).background(Color.historyCanvas.ignoresSafeArea(.container, edges: .top))
        }
        .overlay {
            if isTargeted {
                RoundedRectangle(cornerRadius: 14).inset(by: 6)
                    .fill(Color.brand.opacity(0.08))
                    .strokeBorder(Color.brand, style: .init(lineWidth: 2, dash: [6, 4]))
                    .allowsHitTesting(false)
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            let local = urls.filter(\.isFileURL)
            guard !local.isEmpty else { return false }
            dropped(local)
            return true
        } isTargeted: { isTargeted = $0 }
        .quickLookPreview($previewURL, in: sections.flatMap(\.items).map(library.files.source))
        .sheet(item: $rename) { item in
            RenameSheet(name: item.title, save: { name in
                do { try library.rename(item, to: name); rename = nil } catch { showError(error) }
            }, cancel: { rename = nil })
        }
        .onAppear {
            if let name = settings.store.string(forKey: "HistoryLayout"), let mode = HistoryLayout(rawValue: name) { layout = mode }
            loadedLayout = true
        }
        .onChange(of: layout) { if loadedLayout { settings.store.set(layout.rawValue, forKey: "HistoryLayout") } }
        .onReceive(NotificationCenter.default.publisher(for: .focusCaptureSearch)) { _ in searching = true }
    }

    private func toolbar(compact: Bool) -> some View {
        VStack(spacing: 0) {
            if !compact {
                HStack(spacing: 13) {
                    DisplayHeading(lead: "Capture", accent: "history", size: 35)
                    Label(settings.value.days == 1 ? "1 day" : "\(settings.value.days) days", systemImage: "clock.arrow.circlepath")
                        .font(.system(size: 12, weight: .medium)).labelStyle(.titleAndIcon)
                        .foregroundStyle(Color.quiet).fixedSize()
                        .help("Captures and edits are stored on this Mac. Change retention in Settings.")
                    Spacer(minLength: 6)
                    ToolIcon("gearshape", "Settings", action: preferences)
                    Button(action: open) { IconGroupLabel(symbol: "folder", title: "Open file…", size: 14) }
                        .buttonStyle(InlineActionStyle()).padding(.trailing, 7)
                    Button(action: record) {
                        HStack(spacing: 7) {
                            Image(systemName: "record.circle").font(.system(size: 14)).foregroundStyle(Color.ember)
                            Text("Record screen")
                        }
                    }.buttonStyle(SoftButtonStyle(height: 36))
                    Button(action: capture) { IconGroupLabel(symbol: "viewfinder", title: "Capture area", size: 14) }
                        .buttonStyle(PrimaryStyle(height: 36))
                }.frame(height: 66)
            }
            HStack(spacing: compact ? 8 : 4) {
                if compact {
                    ChoiceMenu(title: "Capture type", choice: $filter, options: HistoryFilter.allCases) { $0.rawValue }
                } else {
                    ForEach(HistoryFilter.allCases, id: \.self) { option in
                        let chosen = filter == option
                        Button { filter = option } label: {
                            HStack(spacing: 7) {
                                Text(option.rawValue).font(.system(size: 13, weight: .medium)).tracking(-0.18)
                                Text(library.items.count(where: option.includes).formatted())
                                    .font(.system(size: 11.5, weight: .medium)).monospacedDigit().opacity(0.82)
                            }.lineLimit(1).foregroundStyle(chosen ? Color.brand : Color.ink)
                                .padding(.horizontal, 12).frame(height: 32).contentShape(Capsule())
                                .background(chosen ? Color.selection : .clear, in: Capsule(style: .circular))
                        }.buttonStyle(RowStyle(radius: 16)).accessibilityAddTraits(chosen ? .isSelected : [])
                    }
                }
                Spacer(minLength: 0)
                HStack(spacing: 7) {
                    Image(systemName: "magnifyingglass").font(.system(size: 13, weight: .medium)).foregroundStyle(Color.quiet)
                    TextField("Search captures", text: $search)
                        .textFieldStyle(.plain).font(.system(size: 13)).focused($searching)
                        .onExitCommand { search = ""; searching = false }
                    if !search.isEmpty {
                        Button { search = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Color.quiet) }
                            .buttonStyle(.plain).accessibilityLabel("Clear search")
                    } else if !compact && !searching {
                        Text("⌘F").font(.system(size: 11)).foregroundStyle(Color.quiet).accessibilityHidden(true)
                    }
                }.padding(.horizontal, 10)
                    .frame(minWidth: 120, idealWidth: 186, maxWidth: compact ? 190 : 226, minHeight: 32)
                    .background(Color.surface, in: Capsule(style: .circular))
                    .overlay(Capsule(style: .circular).strokeBorder(searching ? Color.brand : Color.rule, lineWidth: searching ? 1.5 : 0.7))
                    .help("Search by name, type, size or date (⌘F)").padding(.trailing, compact ? 0 : 8)
                SegmentStrip(selection: $layout, items: HistoryLayout.allCases, height: 31, name: { $0.rawValue }) { mode in
                    Image(systemName: mode.symbol).font(.system(size: 13, weight: .semibold)).frame(width: 31)
                }
                if compact {
                    Hairline(vertical: true).frame(height: 20)
                    ToolIcon("gearshape", "Settings", action: preferences)
                    ToolIcon("folder", "Open file", action: open)
                    ToolIcon("record.circle", "Record screen", action: record)
                    Button(action: capture) { IconGroupLabel(symbol: "viewfinder", title: "Capture") }.buttonStyle(PrimaryStyle())
                }
            }.frame(height: compact ? 54 : 52)
            Hairline()
        }
    }

    private func content(_ sections: [(day: Date, items: [Capture])], compact: Bool) -> some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 22) {
                ForEach(sections, id: \.day) { group in
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(dayTitle(group.day)).font(.indexHeading(18)).tracking(-0.6)
                                .accessibilityAddTraits(.isHeader)
                            if Calendar.current.isDateInToday(group.day) || Calendar.current.isDateInYesterday(group.day) {
                                Text(group.day, format: .dateTime.month(.wide).day())
                                    .font(.system(size: 12)).foregroundStyle(Color.quiet)
                            }
                        }
                        LazyVGrid(columns: columns(compact), alignment: .leading, spacing: layout == .grid ? 20 : 0) {
                            ForEach(group.items) { item in
                                HistoryTile(item: item, files: library.files, actions: actions, layout: layout, quickLook: { previewURL = library.files.source(item) }) {
                                    rename = item
                                }
                            }
                        }
                    }
                }
            }.padding(.horizontal, compact ? 17 : 28).padding(.vertical, 17)
        }.id(filter)
    }

    private func columns(_ compact: Bool) -> [GridItem] {
        layout == .list ? [GridItem(.flexible())] : [GridItem(.adaptive(minimum: compact ? 191 : 240, maximum: 350), spacing: 19)]
    }

    private func empty(compact: Bool) -> some View {
        let first = library.items.isEmpty
        return VStack(spacing: 10) {
            if first {
                ZStack {
                    printView(.iris).rotationEffect(.degrees(-11)).offset(x: -32, y: -7)
                    printView(.poppy).rotationEffect(.degrees(8)).offset(x: 33, y: 6)
                }.scaleEffect(compact ? 0.7 : 1).frame(height: compact ? 104 : 166)
                    .accessibilityHidden(true)
                DisplayHeading(lead: "No captures", accent: "yet", size: compact ? 26 : 32)
                Text("Take a screenshot or drop a file here to edit it.")
                    .foregroundStyle(Color.quiet).font(.system(size: 14))
                HStack(spacing: 10) {
                    Button("Open file…", action: open).buttonStyle(SoftButtonStyle(height: 36))
                    Button("Capture area", action: capture).buttonStyle(PrimaryStyle(height: 36))
                }.padding(.top, 10)
            } else {
                Glyph(symbol: search.isEmpty ? filter.icon : "magnifyingglass", size: 49).padding(.bottom, 6)
                DisplayHeading(lead: "No matching", accent: "captures", size: 28)
                Text("Try a different name, date or capture type.").foregroundStyle(Color.quiet).font(.system(size: 14))
                Button("Clear filters") { filter = .all; search = "" }.buttonStyle(SoftButtonStyle()).padding(.top, 10)
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func printView(_ flower: Botanical) -> some View {
        BotanicalImage(flower: flower).frame(width: 149, height: 100)
            .clipShape(RoundedRectangle(cornerRadius: 7))
            .padding(5).background(.white, in: RoundedRectangle(cornerRadius: 12))
            .shadow(color: Color.midnight.opacity(0.16), radius: 8, y: 5)
            .shadow(color: Color.midnight.opacity(0.09), radius: 1, y: 1)
    }

    private func dayTitle(_ day: Date) -> String {
        if Calendar.current.isDateInToday(day) { return "Today" }
        if Calendar.current.isDateInYesterday(day) { return "Yesterday" }
        return day.formatted(date: .abbreviated, time: .omitted)
    }
}

struct RenameSheet: View {
    @State var name: String
    let save: (String) -> Void
    let cancel: () -> Void
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 17) {
            DialogHeading(title: "Rename capture")
            TextField("Name", text: $name).textFieldStyle(.plain).focused($focused)
                .padding(.horizontal, 10).frame(height: 36)
                .background(Color.field, in: RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(focused ? Color.brand : Color.rule, lineWidth: focused ? 1.5 : 1))
            HStack {
                Spacer()
                Button("Cancel", action: cancel).buttonStyle(SoftButtonStyle()).keyboardShortcut(.cancelAction)
                Button("Rename") { save(name) }.buttonStyle(PrimaryStyle()).keyboardShortcut(.defaultAction)
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }.padding(24).frame(width: 380).background(Color.panel).onAppear { focused = true }
    }
}
