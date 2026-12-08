import AppKit
import LocalAuthentication
import SwiftUI

/// Unlock state for "Lock History with Touch ID". Locks again when the app goes to the background
/// and after 5 minutes. The Mac password works as a fallback.
@MainActor
@Observable
final class HistoryLock {
    static let shared = HistoryLock()
    var isUnlocked = false
    private var relockTask: Task<Void, Never>?

    func unlock() {
        let context = LAContext()
        context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "show your History") { success, _ in
            Task { @MainActor in if success { HistoryLock.shared.didUnlock() } }
        }
    }

    private func didUnlock() {
        isUnlocked = true
        relockTask?.cancel()
        relockTask = Task {
            try? await Task.sleep(for: .seconds(300))
            if !Task.isCancelled { lock() }
        }
    }

    func lock() {
        relockTask?.cancel()
        isUnlocked = false
    }
}

/// History of saved analyses, grouped by day, searchable by prompt text.
struct SidebarView: View {
    @Environment(AnalysisController.self) private var controller
    @Environment(HistoryStore.self) private var history
    @Environment(TargetStore.self) private var targets
    @Environment(SettingsStore.self) private var settings

    @State private var selection: Set<UUID> = []
    @State private var query = ""
    @State private var pendingDelete: Set<UUID> = []
    /// History starts folded in on every launch.
    @State private var isExpanded = false
    @AppStorage("historyFilter") private var filterRaw = HistoryFilter.all.rawValue
    @State private var taggingIDs: Set<UUID> = []
    @State private var tagText = ""
    @State private var showingCommonThreads = false

    private var filter: HistoryFilter { HistoryFilter(rawValue: filterRaw) ?? .all }

    var body: some View {
        if settings.lockHistory && !HistoryLock.shared.isUnlocked {
            VStack(spacing: 12) {
                Image(systemName: "lock.fill").font(.largeTitle).foregroundStyle(.secondary)
                Text("History is locked").font(.headline)
                Button {
                    HistoryLock.shared.unlock()
                } label: {
                    Label("Unlock", systemImage: "touchid")
                }
                .buttonStyle(.glassProminent)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            historyList
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in
                    if settings.lockHistory { HistoryLock.shared.lock() }
                }
        }
    }

    private var historyList: some View {
        List(selection: $selection) {
            if let image = controller.image, controller.currentEntryID == nil {
                Section("Current") {
                    HStack(spacing: 10) {
                        Image(nsImage: image.preview)
                            .resizable()
                            .scaledToFill()
                            .frame(width: 38, height: 38)
                            .clipShape(.rect(cornerRadius: 8))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(image.sourceName ?? "Pasted image")
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Text("Saved to History after you analyze")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 2)
                    .selectionDisabled()
                }
            }

            if !history.entries.isEmpty {
                // Collapsed on every launch: click to fold History out.
                Button {
                    withAnimation(.snappy) { isExpanded.toggle() }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.bold))
                            .rotationEffect(.degrees(isExpanded ? 90 : 0))
                        Label("History", systemImage: "clock.arrow.circlepath")
                            .font(.title3.weight(.semibold))
                        Spacer()
                        Text("\(history.entries.count)")
                            .font(.callout.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .padding(.top, 4)
                .selectionDisabled()
                .listRowSeparator(.hidden)
                .help(isExpanded ? "Fold History in" : "Fold History out")
            }

            if isExpanded {
                HStack(spacing: 6) {
                    FilterBar(filterRaw: $filterRaw, tags: history.allTags, mods: allMods)
                    if case .outcome = filter {
                        Button {
                            showingCommonThreads = true
                        } label: {
                            Label("Prompt Insights", systemImage: "sparkle.magnifyingglass")
                                .font(.callout)
                        }
                        .buttonStyle(.glass)
                        .controlSize(.small)
                        .disabled(CommonThreadsSheet.markedGenerators(in: history.entries).isEmpty)
                        .help("What your marked prompts have in common, per generator, plus wording that seems to get allowed content refused")
                    }
                }
                .selectionDisabled()
                .listRowSeparator(.hidden)
            }

            if isExpanded || !query.isEmpty {
            ForEach(groups, id: \.title) { group in
                Section(group.title) {
                    ForEach(group.entries) { entry in
                        HistoryRow(entry: entry)
                            .tag(entry.id)
                    }
                }
            }
            }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .top) {
            Button {
                controller.newSession(controller.startMode)
            } label: {
                Label("New", systemImage: "square.and.pencil")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.glass)
            .controlSize(.large)
            .padding(.horizontal, 12)
            .padding(.top, 4)
            .help("Start over (⌘N). Your current work is already saved in History.")
        }
        .searchable(text: $query, placement: .sidebar, prompt: "Search prompts")
        .overlay {
            if history.entries.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "clock.arrow.circlepath")
                        .font(.title)
                        .foregroundStyle(.tertiary)
                    Text("No analyses yet")
                        .font(.headline)
                    Text("Every analysis is saved here automatically.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .padding()
            } else if groups.isEmpty && !query.isEmpty {
                ContentUnavailableView.search(text: query)
            } else if groups.isEmpty && isExpanded && filter != .all {
                ContentUnavailableView("Nothing here yet", systemImage: filter.symbol,
                                       description: Text("No analyses match “\(filter.title)”."))
            }
        }
        .contextMenu(forSelectionType: UUID.self) { ids in
            contextMenu(for: ids)
        } primaryAction: { ids in
            if ids.count == 1, let id = ids.first { Task { await controller.open(id) } }
        }
        .onDeleteCommand { if !selection.isEmpty { pendingDelete = selection } }
        .onChange(of: selection) { _, new in
            if new.count == 1, let id = new.first, id != controller.currentEntryID {
                Task { await controller.open(id) }
            }
        }
        .onChange(of: controller.currentEntryID, initial: true) { _, id in
            if let id { if selection != [id] { selection = [id] } } else if !selection.isEmpty { selection = [] }
        }
        .sheet(isPresented: $showingCommonThreads) { CommonThreadsSheet() }
        .alert("New Collection", isPresented: Binding(get: { !taggingIDs.isEmpty }, set: { if !$0 { taggingIDs = [] } })) {
            TextField("Name", text: $tagText)
            Button("Add") {
                let tag = tagText
                history.setTags({ $0.append(tag) }, for: taggingIDs)
                taggingIDs = []
            }
            Button("Cancel", role: .cancel) { taggingIDs = [] }
        } message: {
            Text("Collections are tags: an analysis can be in several.")
        }
        .confirmationDialog(
            pendingDelete.count == 1 ? "Delete this analysis?" : "Delete \(pendingDelete.count) analyses?",
            isPresented: Binding(get: { !pendingDelete.isEmpty }, set: { if !$0 { pendingDelete = [] } })
        ) {
            Button("Delete", role: .destructive) {
                withAnimation { controller.deleteEntries(pendingDelete) }
                selection.subtract(pendingDelete)
                pendingDelete = []
            }
        } message: {
            Text("The saved image, prompts and their timelines are permanently deleted.")
        }
    }

    @ViewBuilder
    private func contextMenu(for ids: Set<UUID>) -> some View {
        if ids.count == 1, let id = ids.first, let entry = history.entry(id) {
            Button("Open") { Task { await controller.open(id) } }
            if let text = entry.sourceText, !history.hasImage(id) {
                Button("Adapt Again") {
                    Task {
                        await controller.open(id)
                        controller.adaptText(text, expand: false, targets: targets.targets, settings: settings)
                    }
                }
            } else {
                Button("Analyze Again") {
                    Task {
                        await controller.open(id)
                        controller.analyze(targets: targets.targets, settings: settings)
                    }
                }
                if history.hasImage(id) {
                    Button("Start New from This Image") { Task { await controller.startNew(from: id) } }
                }
            }
            Divider()
            tagMenu(for: ids)
            Button("Copy All Prompts") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(entry.allPromptsText, forType: .string)
            }
            if history.hasImage(id) {
                Button("Show Image in Finder") {
                    NSWorkspace.shared.activateFileViewerSelecting([history.imageURL(for: id)])
                }
            }
            Divider()
        }
        if ids.count > 1 {
            tagMenu(for: ids)
            Divider()
        }
        if ids.contains(where: { history.hasImage($0) }) {
            Button(ids.count == 1 ? "Make Style from This…" : "Make Style from These…") {
                let ordered = history.entries.map(\.id).filter { ids.contains($0) && history.hasImage($0) }
                controller.styleSeed = StyleSeed(entryIDs: ordered)
            }
            Divider()
        }
        if !ids.isEmpty {
            Button(ids.count == 1 ? "Delete…" : "Delete \(ids.count) Analyses…", role: .destructive) {
                pendingDelete = ids
            }
        }
    }

    @ViewBuilder
    private func tagMenu(for ids: Set<UUID>) -> some View {
        Menu("Collections") {
            ForEach(history.allTags, id: \.self) { tag in
                let all = ids.allSatisfy { history.entry($0)?.tags?.contains(tag) == true }
                Toggle(tag, isOn: Binding(get: { all }, set: { on in
                    history.setTags({ tags in if on { tags.append(tag) } else { tags.removeAll { $0 == tag } } }, for: ids)
                }))
            }
            if !history.allTags.isEmpty { Divider() }
            Button("New Collection…") { tagText = ""; taggingIDs = ids }
        }
    }

    private var allMods: [String] {
        Array(Set(history.entries.flatMap(\.usedMods))).sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    // MARK: Grouping

    private struct Group { let title: String; let entries: [HistoryEntry] }

    private var groups: [Group] {
        let calendar = Calendar.current
        let now = Date()
        let filtered = history.entries.filter { $0.matches(query) && filter.includes($0) }
        var buckets: [(String, [HistoryEntry])] = [("Today", []), ("Yesterday", []), ("This Week", []), ("Earlier", [])]
        for entry in filtered {
            let date = entry.updatedAt
            let index: Int
            if calendar.isDateInToday(date) { index = 0 }
            else if calendar.isDateInYesterday(date) { index = 1 }
            else if let days = calendar.dateComponents([.day], from: date, to: now).day, days < 7 { index = 2 }
            else { index = 3 }
            buckets[index].1.append(entry)
        }
        return buckets.filter { !$0.1.isEmpty }.map { Group(title: $0.0, entries: $0.1) }
    }
}

private struct HistoryRow: View {
    let entry: HistoryEntry
    @Environment(HistoryStore.self) private var history
    @Environment(SettingsStore.self) private var settings
    @State private var isHovering = false

    private var blur: CGFloat { settings.privateHistory && !isHovering ? 8 : 0 }

    var body: some View {
        HStack(spacing: 10) {
            if history.hasImage(entry.id) {
                thumbnail
                    .frame(width: 38, height: 38)
                    .clipShape(.rect(cornerRadius: 8))
                    // Drag the image out to Finder or another app.
                    .draggable(history.imageURL(for: entry.id)) {
                        thumbnail.frame(width: 64, height: 64).clipShape(.rect(cornerRadius: 10))
                    }
            } else if history.hasThumbnail(entry.id) {
                // Casting boards: the first reference as the thumbnail.
                thumbnail
                    .frame(width: 38, height: 38)
                    .clipShape(.rect(cornerRadius: 8))
            } else {
                // Text entries: a quote mark on the app's gradient.
                LinearGradient(
                    colors: [Color(red: 0.45, green: 0.36, blue: 0.96), Color(red: 1.0, green: 0.55, blue: 0.45)],
                    startPoint: .topLeading, endPoint: .bottomTrailing
                )
                .overlay { Image(systemName: "text.quote").foregroundStyle(.white).font(.callout.weight(.semibold)) }
                .frame(width: 38, height: 38)
                .clipShape(.rect(cornerRadius: 8))
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.title)
                    .lineLimit(1)
                    .truncationMode(.middle)
                HStack(spacing: 4) {
                    Text(entry.updatedAt, format: .dateTime.hour().minute())
                    Text("·")
                    Text("\(entry.results.count) prompts")
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
        .blur(radius: blur)
        .animation(.easeOut(duration: 0.15), value: isHovering)
        .onHover { isHovering = $0 }
        .help(settings.privateHistory ? "" : entry.title)
    }

    @ViewBuilder
    private var thumbnail: some View {
        if let image = history.thumbnail(for: entry.id) {
            Image(nsImage: image).resizable().scaledToFill()
        } else {
            Rectangle().fill(.quaternary).overlay { Image(systemName: "photo").foregroundStyle(.secondary) }
        }
    }
}

/// Smart folders for History. Stored as a string: "all", "rated", "week", "results", "mod:<name>", "tag:<name>".
enum HistoryFilter: Equatable {
    case all, rated, week, results
    case outcome(PromptOutcome)
    case mod(String)
    case tag(String)

    init?(rawValue: String) {
        switch rawValue {
        case "all": self = .all
        case "rated": self = .rated
        case "week": self = .week
        case "results": self = .results
        default:
            if rawValue.hasPrefix("outcome:"), let o = PromptOutcome(rawValue: String(rawValue.dropFirst(8))) { self = .outcome(o) }
            else if rawValue.hasPrefix("mod:") { self = .mod(String(rawValue.dropFirst(4))) }
            else if rawValue.hasPrefix("tag:") { self = .tag(String(rawValue.dropFirst(4))) }
            else { return nil }
        }
    }

    var rawValue: String {
        switch self {
        case .all: "all"
        case .rated: "rated"
        case .week: "week"
        case .results: "results"
        case .outcome(let o): "outcome:" + o.rawValue
        case .mod(let name): "mod:" + name
        case .tag(let name): "tag:" + name
        }
    }

    var title: String {
        switch self {
        case .all: "All"
        case .rated: "Rated 8+"
        case .week: "This Week"
        case .results: "With Images"
        case .outcome(let o): o.title
        case .mod(let name): name
        case .tag(let name): name
        }
    }

    var symbol: String {
        switch self {
        case .all: "tray.full"
        case .rated: "star"
        case .week: "calendar"
        case .results: "photo.on.rectangle"
        case .outcome(let o): o.symbol
        case .mod: "wand.and.stars"
        case .tag: "folder"
        }
    }

    func includes(_ entry: HistoryEntry) -> Bool {
        switch self {
        case .all: true
        case .rated: (entry.bestRating ?? 0) >= 8
        case .week: entry.updatedAt > Date().addingTimeInterval(-7 * 24 * 3600)
        case .results: entry.hasResultImages
        case .outcome(let o): entry.has(o)
        case .mod(let name): entry.usedMods.contains(name)
        case .tag(let name): entry.tags?.contains(name) == true
        }
    }
}

/// "Show: All ▾" smart-folder picker at the top of History.
private struct FilterBar: View {
    @Binding var filterRaw: String
    let tags: [String]
    let mods: [String]

    private var filter: HistoryFilter { HistoryFilter(rawValue: filterRaw) ?? .all }

    var body: some View {
        Menu {
            ForEach([HistoryFilter.all, .rated, .week, .results], id: \.rawValue) { item($0) }
            Section("In the Generator") {
                ForEach(PromptOutcome.allCases, id: \.self) { item(.outcome($0)) }
            }
            if !tags.isEmpty {
                Section("Collections") { ForEach(tags, id: \.self) { item(.tag($0)) } }
            }
            if !mods.isEmpty {
                Menu("By Mod") { ForEach(mods, id: \.self) { item(.mod($0)) } }
            }
        } label: {
            Label(filter.title, systemImage: filter.symbol)
                .font(.callout)
        }
        .menuStyle(.button)
        .buttonStyle(.glass)
        .controlSize(.small)
        .fixedSize()
        .help("Smart folders: show only some analyses")
    }

    private func item(_ f: HistoryFilter) -> some View {
        Button {
            filterRaw = f.rawValue
        } label: {
            if f == filter { Label(f.title, systemImage: "checkmark") } else { Text(f.title) }
        }
    }
}
