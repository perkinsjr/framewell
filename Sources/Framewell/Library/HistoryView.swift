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
                HStack(spacing: 0) {
                    if !compact {
                        sidebar
                        Hairline(vertical: true)
                    }
                    if sections.isEmpty { empty }
                    else { content(sections, compact: compact) }
                }.clipped()
            }.foregroundStyle(Color.ink).background(Color.panel)
        }
        .overlay {
            if isTargeted {
                RoundedRectangle(cornerRadius: 8).inset(by: 6)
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
            // Keep a new window from opening with the search field active.
            DispatchQueue.main.async { searching = false }
        }
        .onChange(of: layout) { if loadedLayout { settings.store.set(layout.rawValue, forKey: "HistoryLayout") } }
        .onReceive(NotificationCenter.default.publisher(for: .focusCaptureSearch)) { _ in searching = true }
    }

    private func toolbar(compact: Bool) -> some View {
        WindowBar {
            BarTitle(name: "Capture history") {
                Text(settings.value.days == 1 ? "Kept for 1 day" : "Kept for \(settings.value.days) days")
            }.frame(width: 110, alignment: .leading)
            Spacer(minLength: 8)
            if compact {
                ChoiceMenu(title: "Capture type", choice: $filter, options: HistoryFilter.allCases) { $0.rawValue }
            }
            SegmentStrip(selection: $layout, items: HistoryLayout.allCases, name: { $0.rawValue }) { mode in
                Image(systemName: mode.symbol).font(.system(size: 12)).frame(width: 28)
            }
            searchField(compact: compact)
            if compact {
                ToolIcon("folder", "Open file", action: open)
                ToolIcon("record.circle", "Record screen", action: record)
                ToolIcon("gearshape", "Settings", action: preferences)
            } else {
                Button(action: record) {
                    HStack(spacing: 6) {
                        Image(systemName: "record.circle").font(.system(size: 13)).foregroundStyle(Color.ember)
                        Text("Record")
                    }
                }.buttonStyle(SoftButtonStyle()).help("Record screen").padding(.leading, 4)
            }
            Button("Capture", action: capture).buttonStyle(PrimaryStyle()).fixedSize().help("Capture area").padding(.leading, 2)
        }
    }

    private func searchField(compact: Bool) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").font(.system(size: 12)).foregroundStyle(Color.quiet)
            TextField("Search", text: $search)
                .textFieldStyle(.plain).font(.system(size: 13)).focused($searching)
                .onExitCommand { search = ""; searching = false }
            if !search.isEmpty {
                Button { search = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Color.quiet) }
                    .buttonStyle(.plain).accessibilityLabel("Clear search")
            }
        }.padding(.horizontal, 8).frame(minWidth: 64, maxWidth: compact ? 118 : 190).frame(height: 28)
            .background(Color.surface, in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(searching ? Color.brand : Color.rule, lineWidth: searching ? 1.5 : 0.8))
            .help("Search by name, type, size or date (⌘F)").padding(.leading, 4)
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 1) {
            ForEach(HistoryFilter.allCases, id: \.self) { option in
                let chosen = filter == option
                Button { filter = option } label: {
                    HStack(spacing: 8) {
                        Image(systemName: option.icon).font(.system(size: 13)).frame(width: 18)
                            .foregroundStyle(chosen ? Color.brand : Color.quiet)
                        Text(option.rawValue)
                        Spacer(minLength: 2)
                        Text(library.items.count(where: option.includes).formatted())
                            .font(.system(size: 11)).monospacedDigit().foregroundStyle(Color.quiet)
                    }.font(.system(size: 13, weight: chosen ? .medium : .regular)).lineLimit(1)
                        .padding(.horizontal, 8).frame(height: 28)
                        .background(chosen ? Color.selection : .clear, in: RoundedRectangle(cornerRadius: 6))
                }.buttonStyle(RowStyle()).accessibilityAddTraits(chosen ? .isSelected : [])
            }
            Spacer(minLength: 0)
            sideAction("Open file…", "folder", open)
            sideAction("Settings", "gearshape", preferences)
        }.padding(8).frame(width: 184).background(Color.chrome)
    }

    private func sideAction(_ title: String, _ icon: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: icon).font(.system(size: 13)).frame(width: 18).foregroundStyle(Color.quiet)
                Text(title).font(.system(size: 13))
                Spacer(minLength: 0)
            }.padding(.horizontal, 8).frame(height: 28)
        }.buttonStyle(RowStyle())
    }

    private func content(_ sections: [(day: Date, items: [Capture])], compact: Bool) -> some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 22) {
                ForEach(sections, id: \.day) { group in
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text(dayTitle(group.day)).font(.heading(13))
                                .accessibilityAddTraits(.isHeader)
                            if Calendar.current.isDateInToday(group.day) || Calendar.current.isDateInYesterday(group.day) {
                                Text(group.day, format: .dateTime.month(.wide).day())
                                    .font(.system(size: 13)).foregroundStyle(Color.quiet)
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
            }.padding(.horizontal, compact ? 16 : 20).padding(.vertical, 16)
        }.id(filter)
    }

    private func columns(_ compact: Bool) -> [GridItem] {
        layout == .list ? [GridItem(.flexible())] : [GridItem(.adaptive(minimum: compact ? 191 : 220, maximum: 340), spacing: 16)]
    }

    private var empty: some View {
        let first = library.items.isEmpty
        return VStack(spacing: 6) {
            Text(first ? "No captures yet" : "No matching captures").font(.heading(17)).accessibilityAddTraits(.isHeader)
            Text(first ? "Take a screenshot or drop a file here to edit it." : "Try a different name, date or capture type.")
                .foregroundStyle(Color.quiet).font(.system(size: 13))
            if first {
                HStack(spacing: 8) {
                    Button("Open file…", action: open).buttonStyle(SoftButtonStyle())
                    Button("Capture area", action: capture).buttonStyle(PrimaryStyle())
                }.padding(.top, 8)
            } else {
                Button("Clear filters") { filter = .all; search = "" }.buttonStyle(SoftButtonStyle()).padding(.top, 8)
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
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
