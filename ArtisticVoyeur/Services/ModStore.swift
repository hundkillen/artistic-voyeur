import Foundation
import Observation

/// A named group of mods, like a playlist. A mod can be in several tabs; "All" is implicit.
struct ModTab: Identifiable, Codable, Hashable, Sendable {
    var id: UUID = UUID()
    var name: String
    var modIDs: [QuickMod.ID] = []
}

/// A named collection of mods, one level above tabs ("Fashion", "Artsy"…). While a set is chosen the
/// Quick Mods show only its mods, and new mods join it. A mod can be in several sets.
struct ModSet: Identifiable, Codable, Hashable, Sendable {
    var id: UUID = UUID()
    var name: String
    var modIDs: [QuickMod.ID] = []
}

/// How mods are ordered in the bar and the manager.
enum ModSort: String, CaseIterable, Identifiable {
    case manual, rating, name, mostUsed, recentlyUsed
    var id: String { rawValue }
    var title: String {
        switch self {
        case .manual: "My Order"
        case .rating: "Rating (High to Low)"
        case .name: "Name A–Z"
        case .mostUsed: "Most Used"
        case .recentlyUsed: "Recently Used"
        }
    }
}

/// The star filter: 0 = any rating, 2…5 = at least that many stars, -1 = unrated only.
enum RatingFilter {
    static let options: [(value: Int, title: String)] = [
        (0, "Any Rating"), (2, "★★ and up"), (3, "★★★ and up"), (4, "★★★★ and up"), (5, "★★★★★ only"), (-1, "Unrated"),
    ]
    static func shortTitle(_ value: Int) -> String {
        switch value {
        case 0: "Any"
        case -1: "Unrated"
        case 5: "★5"
        default: "★\(value)+"
        }
    }
}

/// What's saved in mods.json.
private struct ModLibrary: Codable {
    var mods: [QuickMod]
    var tabs: [ModTab]
    /// Missing in libraries from before sets.
    var sets: [ModSet]?
    /// Missing in libraries from before pins.
    var pinned: [QuickMod.ID]?
}

/// Quick mods and their tabs, saved to mods.json whenever they change.
@MainActor
@Observable
final class ModStore {
    private static let fileName = "mods.json"
    private static let selectedTabKey = "selectedModTab"

    var mods: [QuickMod] {
        didSet { save() }
    }

    var tabs: [ModTab] {
        didSet { save() }
    }

    var sets: [ModSet] = [] {
        didSet { save() }
    }

    /// Mods kept first in the Quick Mods bar, in the user's order.
    var pinned: [QuickMod.ID] = [] {
        didSet { save() }
    }

    /// The chosen set; nil = every mod. Remembered between launches.
    var selectedSetID: ModSet.ID? {
        didSet { UserDefaults.standard.set(selectedSetID?.uuidString, forKey: "selectedModSet") }
    }

    /// The tab shown in the Quick Mods bar; nil means "All". Remembered between launches.
    var selectedTabID: ModTab.ID? {
        didSet { UserDefaults.standard.set(selectedTabID?.uuidString, forKey: Self.selectedTabKey) }
    }

    /// See `RatingFilter`. Remembered.
    var minRating: Int = 0 {
        didSet { UserDefaults.standard.set(minRating, forKey: "modMinRating") }
    }

    var sort: ModSort = .manual {
        didSet { UserDefaults.standard.set(sort.rawValue, forKey: "modSort") }
    }

    /// Mods queued to apply together, in order.
    var stack: [QuickMod.ID] = []
    /// When on, clicking a chip adds it to the stack instead of applying it.
    var stackMode = false

    var stackedMods: [QuickMod] { stack.compactMap { id in mods.first { $0.id == id } } }

    func toggleInStack(_ id: QuickMod.ID) {
        if let i = stack.firstIndex(of: id) { stack.remove(at: i) } else { stack.append(id) }
    }

    func moveInStack(_ id: QuickMod.ID, before target: QuickMod.ID) {
        guard id != target, let from = stack.firstIndex(of: id) else { return }
        stack.remove(at: from)
        stack.insert(id, at: stack.firstIndex(of: target) ?? stack.count)
    }

    /// Saves the current stack as one reusable mod ("recipe").
    @discardableResult
    func saveStackAsMod() -> QuickMod? {
        let list = stackedMods
        guard list.count > 1 else { return nil }
        let rules = "Apply these modifiers in this order; when they conflict, the later one wins:\n"
            + list.enumerated().map { "\($0.offset + 1). \($0.element.name): \($0.element.rules)" }.joined(separator: "\n")
        let mod = QuickMod(
            name: uniqueName(list.map(\.name).joined(separator: " + ")),
            icon: "square.stack.3d.up", colorName: list.last?.colorName ?? "purple",
            rules: rules, summary: "Recipe: " + list.map(\.name).joined(separator: " → ")
        )
        return add(mod, toTab: selectedTabID)
    }

    /// Set to a mod's ID to make the Mods settings tab select it when it opens.
    var pendingSelection: QuickMod.ID?

    init() {
        if let library = AppFiles.load(ModLibrary.self, from: Self.fileName) {
            mods = library.mods
            tabs = library.tabs
            sets = library.sets ?? []
            let known = Set(mods.map(\.id))
            pinned = (library.pinned ?? []).filter { known.contains($0) }
        } else {
            // First launch, or a mods.json from before tabs existed: turn categories into tabs.
            let loaded = AppFiles.load([QuickMod].self, from: Self.fileName) ?? QuickMod.defaults
            let migrated = Self.tabsFromCategories(loaded)
            mods = migrated.mods
            tabs = migrated.tabs
            save()
        }
        addVideoStartersOnce()
        addSurroundingsWearOnce()
        minRating = UserDefaults.standard.integer(forKey: "modMinRating")
        sort = ModSort(rawValue: UserDefaults.standard.string(forKey: "modSort") ?? "") ?? .manual
        let saved = UserDefaults.standard.string(forKey: Self.selectedTabKey).flatMap(UUID.init(uuidString:))
        selectedTabID = tabs.contains { $0.id == saved } ? saved : nil
        let savedSet = UserDefaults.standard.string(forKey: "selectedModSet").flatMap(UUID.init(uuidString:))
        selectedSetID = sets.contains { $0.id == savedSet } ? savedSet : nil
    }

    /// Photographer and style mods from before "Surroundings wear" get the aspect once (its rules come with Research Again).
    private func addSurroundingsWearOnce() {
        let key = "addedSurroundingsWearAspect"
        guard !UserDefaults.standard.bool(forKey: key) else { return }
        UserDefaults.standard.set(true, forKey: key)
        var changed = false
        for index in mods.indices where mods[index].profile != nil && !mods[index].aspects.contains("Surroundings wear") {
            mods[index].aspects.append("Surroundings wear")
            changed = true
        }
        if changed { save() }
    }

    /// Libraries from before video mods get the starter video mods once, in a "Video" tab.
    private func addVideoStartersOnce() {
        let key = "addedVideoStarterMods"
        guard !UserDefaults.standard.bool(forKey: key) else { return }
        UserDefaults.standard.set(true, forKey: key)
        let missing = QuickMod.videoStarters.filter { starter in !mods.contains { $0.name == starter.name } }
        guard !missing.isEmpty else { return }
        let added = missing.map { var m = $0; m.category = ""; return m }
        mods.append(contentsOf: added)
        if let t = tabs.firstIndex(where: { $0.name.caseInsensitiveCompare("Video") == .orderedSame }) {
            tabs[t].modIDs.append(contentsOf: added.map(\.id))
        } else {
            tabs.append(ModTab(name: "Video", modIDs: added.map(\.id)))
        }
        save()
    }

    private func save() {
        AppFiles.save(ModLibrary(mods: mods, tabs: tabs, sets: sets, pinned: pinned), to: Self.fileName)
    }

    private static func tabsFromCategories(_ mods: [QuickMod]) -> (mods: [QuickMod], tabs: [ModTab]) {
        var tabs: [ModTab] = []
        for mod in mods {
            let category = mod.category.trimmingCharacters(in: .whitespaces)
            guard !category.isEmpty else { continue }
            if let i = tabs.firstIndex(where: { $0.name.caseInsensitiveCompare(category) == .orderedSame }) {
                tabs[i].modIDs.append(mod.id)
            } else {
                tabs.append(ModTab(name: category, modIDs: [mod.id]))
            }
        }
        return (mods.map { var m = $0; m.category = ""; return m }, tabs)
    }

    // MARK: Mods

    func index(of id: QuickMod.ID?) -> Int? {
        guard let id else { return nil }
        return mods.firstIndex { $0.id == id }
    }

    /// Mods in a tab (nil = All), in library order, limited to the chosen set.
    func mods(in tabID: ModTab.ID?, limitedToSet: Bool = true) -> [QuickMod] {
        let base = limitedToSet ? modsInSelectedSet : mods
        guard let tabID, let tab = tabs.first(where: { $0.id == tabID }) else { return base }
        let members = Set(tab.modIDs)
        return base.filter { members.contains($0.id) }
    }

    /// Mods for the Quick Mods bar, after the pinned ones: selected tab, star filter, search and sort applied.
    func visibleMods(query: String = "", for cards: AnalysisController.CardKind? = nil) -> [QuickMod] {
        arrange(tabMods(query: query, for: cards).filter { !isPinned($0.id) })
    }

    /// The selected tab's mods that fit the cards and the search, pinned ones included.
    func tabMods(query: String = "", for cards: AnalysisController.CardKind? = nil) -> [QuickMod] {
        let found = search(query, in: selectedTabID)
        return cards.map { kind in found.filter { $0.kind.fits(kind) } } ?? found
    }

    // MARK: Pins

    /// Pinned mods, first in every tab and in the user's own order. The chosen set and the search limit them;
    /// the tab, the star filter and the sort order don't.
    func pinnedMods(query: String = "", for cards: AnalysisController.CardKind? = nil) -> [QuickMod] {
        guard !pinned.isEmpty else { return [] }
        let found = Dictionary(search(query).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        return pinned.compactMap { found[$0] }.filter { mod in cards.map { mod.kind.fits($0) } ?? true }
    }

    func isPinned(_ id: QuickMod.ID) -> Bool { pinned.contains(id) }

    func togglePin(_ id: QuickMod.ID) {
        if isPinned(id) { pinned.removeAll { $0 == id } } else if index(of: id) != nil { pinned.append(id) }
    }

    /// Dragging a pinned mod onto another one puts it in that place.
    @discardableResult
    func movePin(_ id: QuickMod.ID, to target: QuickMod.ID) -> Bool {
        guard id != target, let from = pinned.firstIndex(of: id), let to = pinned.firstIndex(of: target) else { return false }
        var order = pinned
        order.remove(at: from)
        order.insert(id, at: to)
        pinned = order
        return true
    }

    /// Applies the star filter and sort order.
    func arrange(_ list: [QuickMod]) -> [QuickMod] {
        let filtered: [QuickMod]
        switch minRating {
        case 0: filtered = list
        case -1: filtered = list.filter { $0.rating == 0 }
        default: filtered = list.filter { $0.rating >= minRating }
        }
        // Stable sorts: ties keep "My Order".
        func stable(_ better: (QuickMod, QuickMod) -> Bool?) -> [QuickMod] {
            filtered.enumerated().sorted { a, b in better(a.element, b.element) ?? (a.offset < b.offset) }.map(\.element)
        }
        switch sort {
        case .manual:
            return filtered
        case .name:
            return filtered.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        case .rating:
            return stable { $0.rating == $1.rating ? nil : $0.rating > $1.rating }
        case .mostUsed:
            return stable { $0.useCount == $1.useCount ? nil : $0.useCount > $1.useCount }
        case .recentlyUsed:
            return stable { a, b in
                let x = a.lastUsed ?? .distantPast, y = b.lastUsed ?? .distantPast
                return x == y ? nil : x > y
            }
        }
    }

    var isFiltering: Bool { minRating != 0 }

    /// Counts a use of the mod (for Most Used / Recently Used).
    func recordUse(_ id: QuickMod.ID) {
        guard let i = index(of: id) else { return }
        mods[i].useCount += 1
        mods[i].lastUsed = Date()
    }

    func setStrength(_ strength: Int, for id: QuickMod.ID) {
        guard let i = index(of: id) else { return }
        mods[i].strength = min(max(strength, 1), 5)
    }

    func setLastChoice(_ choice: String, for id: QuickMod.ID) {
        guard let i = index(of: id) else { return }
        mods[i].lastChoice = choice
    }

    func setLastChoices(_ choices: [String], for id: QuickMod.ID) {
        guard let i = index(of: id) else { return }
        mods[i].lastChoices = choices
    }

    func setSpeed(_ speed: ResponseSpeed?, for id: QuickMod.ID) {
        guard let i = index(of: id) else { return }
        mods[i].speed = speed
    }

    func setRating(_ rating: Int, for id: QuickMod.ID) {
        guard let i = index(of: id) else { return }
        mods[i].rating = min(max(rating, 0), 5)
    }

    var selectedTab: ModTab? { tabs.first { $0.id == selectedTabID } }

    /// Adds a mod; if a tab is selected, the new mod joins it too.
    @discardableResult
    func add(_ mod: QuickMod? = nil, toTab tabID: ModTab.ID? = nil) -> QuickMod {
        var new = mod ?? QuickMod(name: uniqueName("New Mod"), rules: "Describe what this mod should change in the prompt.")
        // An AI-drafted mod may suggest a category: file it under a tab with that name, if there is one.
        let suggested = new.category.trimmingCharacters(in: .whitespaces)
        new.category = ""
        mods.append(new)
        joinSelectedSet(new.id)
        if let tabID { add(new.id, to: tabID) }
        if !suggested.isEmpty, let tab = tabs.first(where: { $0.name.caseInsensitiveCompare(suggested) == .orderedSame }) {
            add(new.id, to: tab.id)
        }
        return new
    }

    /// A photographer or style mod, in the Photographers or Styles tab (made when needed). With no text it's
    /// researched online the first time it's used.
    @discardableResult
    func addProfile(_ kind: StyleProfile.Kind, name: String, rules: String = "") -> QuickMod {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        var mod = QuickMod(
            name: uniqueName(trimmed.isEmpty ? kind.title : trimmed), icon: kind.symbol,
            colorName: kind == .photographer ? "indigo" : "teal", rules: rules
        )
        mod.profile = StyleProfile(kind: kind, subject: trimmed)
        mod.aspects = StyleProfile.lockedAspects
        mods.append(mod)
        joinSelectedSet(mod.id)
        let tabID: ModTab.ID
        if let tab = tabs.first(where: { $0.name.caseInsensitiveCompare(kind.tabName) == .orderedSame }) {
            tabID = tab.id
        } else {
            let tab = ModTab(name: kind.tabName)
            tabs.append(tab)
            tabID = tab.id
        }
        add(mod.id, to: tabID)
        return mod
    }

    func duplicate(_ mod: QuickMod) -> QuickMod {
        var copy = mod
        copy.id = UUID()
        copy.name = uniqueName("\(mod.name) Copy")
        mods.insert(copy, at: (mods.firstIndex(of: mod) ?? mods.count - 1) + 1)
        for i in tabs.indices where tabs[i].modIDs.contains(mod.id) { tabs[i].modIDs.append(copy.id) }
        for i in sets.indices where sets[i].modIDs.contains(mod.id) { sets[i].modIDs.append(copy.id) }
        if let thumbnail = ModThumbnails.shared.image(for: mod.id) { ModThumbnails.shared.set(thumbnail, for: copy.id) }
        return copy
    }

    func rename(_ id: QuickMod.ID, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let i = index(of: id), mods[i].name != trimmed else { return }
        mods[i].name = mods.contains(where: { $0.id != id && $0.name == trimmed }) ? uniqueName(trimmed) : trimmed
    }

    func remove(id: QuickMod.ID) {
        mods.removeAll { $0.id == id }
        for i in tabs.indices { tabs[i].modIDs.removeAll { $0 == id } }
        for i in sets.indices { sets[i].modIDs.removeAll { $0 == id } }
        if isPinned(id) { pinned.removeAll { $0 == id } }
    }

    func move(from source: IndexSet, to destination: Int) {
        mods.move(fromOffsets: source, toOffset: destination)
    }

    /// Adds back missing starter mods and resets edited ones. Custom mods and all tabs stay.
    func restoreStarterMods() {
        for starter in QuickMod.defaults {
            var fresh = starter
            fresh.category = ""
            if let i = mods.firstIndex(where: { $0.name == starter.name }) {
                fresh.id = mods[i].id
                mods[i] = fresh
            } else {
                mods.append(fresh)
                // Put a returning starter mod back in its original tab, if that tab exists.
                if let t = tabs.firstIndex(where: { $0.name.caseInsensitiveCompare(starter.category) == .orderedSame }) {
                    tabs[t].modIDs.append(fresh.id)
                }
            }
        }
    }

    func search(_ query: String, in tabID: ModTab.ID? = nil, limitedToSet: Bool = true) -> [QuickMod] {
        let base = mods(in: tabID, limitedToSet: limitedToSet)
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return base }
        return base.filter {
            $0.name.lowercased().contains(q) || $0.summary.lowercased().contains(q) || $0.rules.lowercased().contains(q)
        }
    }

    func uniqueName(_ base: String) -> String {
        var name = base
        var n = 2
        while mods.contains(where: { $0.name == name }) { name = "\(base) \(n)"; n += 1 }
        return name
    }

    // MARK: Sets

    var selectedSet: ModSet? { sets.first { $0.id == selectedSetID } }

    /// Every mod, or only the chosen set's (in library order).
    var modsInSelectedSet: [QuickMod] {
        guard let set = selectedSet else { return mods }
        let members = Set(set.modIDs)
        return mods.filter { members.contains($0.id) }
    }

    /// How many of a tab's mods are shown with the chosen set.
    func count(in tab: ModTab) -> Int {
        guard let set = selectedSet else { return tab.modIDs.count }
        let members = Set(set.modIDs)
        return tab.modIDs.filter { members.contains($0) }.count
    }

    /// Tabs for the bar: with a set chosen, only tabs that have some of its mods (and the open tab).
    var visibleTabs: [ModTab] {
        guard selectedSet != nil else { return tabs }
        return tabs.filter { $0.id == selectedTabID || count(in: $0) > 0 }
    }

    /// A new, empty set, chosen at once.
    @discardableResult
    func addSet(named name: String) -> ModSet {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        var unique = trimmed.isEmpty ? "New Set" : trimmed
        var n = 2
        while sets.contains(where: { $0.name == unique }) { unique = "\(trimmed.isEmpty ? "New Set" : trimmed) \(n)"; n += 1 }
        let set = ModSet(name: unique)
        sets.append(set)
        selectSet(set.id)
        return set
    }

    func selectSet(_ id: ModSet.ID?) {
        selectedSetID = id
        // The open tab may have nothing in the new set.
        if let tab = selectedTab, id != nil, count(in: tab) == 0 { selectedTabID = nil }
    }

    func renameSet(_ id: ModSet.ID, to name: String) {
        guard let i = sets.firstIndex(where: { $0.id == id }) else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { sets[i].name = trimmed }
    }

    /// What happens to a deleted set's mods.
    enum SetDeletion { case keepMods, deleteOnlyInThisSet, deleteEverywhere }

    /// A set's mods split into those in no other set and those also in another set.
    func setMembers(_ id: ModSet.ID) -> (onlyHere: [QuickMod.ID], shared: [QuickMod.ID]) {
        guard let set = sets.first(where: { $0.id == id }) else { return ([], []) }
        let others = Set(sets.filter { $0.id != id }.flatMap(\.modIDs))
        let existing = set.modIDs.filter { index(of: $0) != nil }
        return (existing.filter { !others.contains($0) }, existing.filter { others.contains($0) })
    }

    /// Deletes the set, and its mods as chosen. Returns how many mods were deleted.
    @discardableResult
    func deleteSet(_ id: ModSet.ID, mods deletion: SetDeletion = .keepMods) -> Int {
        let members = setMembers(id)
        let doomed: [QuickMod.ID] = switch deletion {
        case .keepMods: []
        case .deleteOnlyInThisSet: members.onlyHere
        case .deleteEverywhere: members.onlyHere + members.shared
        }
        sets.removeAll { $0.id == id }
        if selectedSetID == id { selectedSetID = nil }
        for modID in doomed {
            remove(id: modID)
            stack.removeAll { $0 == modID }
        }
        return doomed.count
    }

    func contains(_ modID: QuickMod.ID, inSet setID: ModSet.ID) -> Bool {
        sets.first { $0.id == setID }?.modIDs.contains(modID) ?? false
    }

    func add(_ modIDs: [QuickMod.ID], toSet setID: ModSet.ID) {
        guard let i = sets.firstIndex(where: { $0.id == setID }) else { return }
        for id in modIDs where !sets[i].modIDs.contains(id) { sets[i].modIDs.append(id) }
    }

    func remove(_ modID: QuickMod.ID, fromSet setID: ModSet.ID) {
        guard let i = sets.firstIndex(where: { $0.id == setID }) else { return }
        sets[i].modIDs.removeAll { $0 == modID }
    }

    func toggle(_ modID: QuickMod.ID, inSet setID: ModSet.ID) {
        if contains(modID, inSet: setID) { remove(modID, fromSet: setID) } else { add([modID], toSet: setID) }
    }

    /// New mods join the chosen set.
    func joinSelectedSet(_ modID: QuickMod.ID) {
        if let setID = selectedSetID { add([modID], toSet: setID) }
    }

    // MARK: Tabs

    @discardableResult
    func addTab() -> ModTab {
        var name = "New Tab"
        var n = 2
        while tabs.contains(where: { $0.name == name }) { name = "New Tab \(n)"; n += 1 }
        let tab = ModTab(name: name)
        tabs.append(tab)
        return tab
    }

    func renameTab(_ id: ModTab.ID, to name: String) {
        guard let i = tabs.firstIndex(where: { $0.id == id }) else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        tabs[i].name = trimmed.isEmpty ? "Untitled" : trimmed
    }

    /// Deletes the tab only; its mods stay in the library.
    func deleteTab(_ id: ModTab.ID) {
        tabs.removeAll { $0.id == id }
        if selectedTabID == id { selectedTabID = nil }
    }

    /// Moves a tab so it sits where `target` is now.
    func moveTab(_ id: ModTab.ID, before target: ModTab.ID) {
        guard id != target, let from = tabs.firstIndex(where: { $0.id == id }) else { return }
        let tab = tabs.remove(at: from)
        let to = tabs.firstIndex(where: { $0.id == target }) ?? tabs.count
        tabs.insert(tab, at: to)
    }

    func moveTabToEnd(_ id: ModTab.ID) {
        guard let from = tabs.firstIndex(where: { $0.id == id }) else { return }
        tabs.append(tabs.remove(at: from))
    }

    func contains(_ modID: QuickMod.ID, in tabID: ModTab.ID) -> Bool {
        tabs.first { $0.id == tabID }?.modIDs.contains(modID) ?? false
    }

    func add(_ modID: QuickMod.ID, to tabID: ModTab.ID) {
        guard let i = tabs.firstIndex(where: { $0.id == tabID }), !tabs[i].modIDs.contains(modID) else { return }
        tabs[i].modIDs.append(modID)
    }

    func remove(_ modID: QuickMod.ID, from tabID: ModTab.ID) {
        guard let i = tabs.firstIndex(where: { $0.id == tabID }) else { return }
        tabs[i].modIDs.removeAll { $0 == modID }
    }

    func toggle(_ modID: QuickMod.ID, in tabID: ModTab.ID) {
        if contains(modID, in: tabID) { remove(modID, from: tabID) } else { add(modID, to: tabID) }
    }

    func tabNames(for modID: QuickMod.ID) -> [String] {
        tabs.filter { $0.modIDs.contains(modID) }.map(\.name)
    }

    /// Handles a drop onto a tab: a mod ("mod:<id>") joins it, a tab ("tab:<id>") moves before it.
    @discardableResult
    func handleDrop(_ payload: String, onto tabID: ModTab.ID?) -> Bool {
        if payload.hasPrefix("tab:"), let id = UUID(uuidString: String(payload.dropFirst(4))) {
            if let tabID { moveTab(id, before: tabID) } else { return false }
            return true
        }
        if payload.hasPrefix("mod:"), let id = UUID(uuidString: String(payload.dropFirst(4))), let tabID {
            add(id, to: tabID)
            return true
        }
        return false
    }
}
