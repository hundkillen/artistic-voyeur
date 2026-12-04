import Foundation
import Observation

/// Quick mods, saved to mods.json whenever they change.
@MainActor
@Observable
final class ModStore {
    private static let fileName = "mods.json"

    var mods: [QuickMod] {
        didSet { AppFiles.save(mods, to: Self.fileName) }
    }

    /// Set to a mod's ID to make the Mods settings tab select it when it opens.
    var pendingSelection: QuickMod.ID?

    init() {
        mods = AppFiles.load([QuickMod].self, from: Self.fileName) ?? QuickMod.defaults
    }

    func index(of id: QuickMod.ID?) -> Int? {
        guard let id else { return nil }
        return mods.firstIndex { $0.id == id }
    }

    @discardableResult
    func add(_ mod: QuickMod? = nil) -> QuickMod {
        let new = mod ?? QuickMod(name: uniqueName("New Mod"), rules: "Describe what this mod should change in the prompt.")
        mods.append(new)
        return new
    }

    func duplicate(_ mod: QuickMod) -> QuickMod {
        var copy = mod
        copy.id = UUID()
        copy.name = uniqueName("\(mod.name) Copy")
        mods.insert(copy, at: (mods.firstIndex(of: mod) ?? mods.count - 1) + 1)
        return copy
    }

    func remove(id: QuickMod.ID) {
        mods.removeAll { $0.id == id }
    }

    func move(from source: IndexSet, to destination: Int) {
        mods.move(fromOffsets: source, toOffset: destination)
    }

    /// Adds back any starter mods that are missing (by name) and resets their rules. Custom mods stay.
    func restoreStarterMods() {
        for starter in QuickMod.defaults {
            if let i = mods.firstIndex(where: { $0.name == starter.name }) {
                let id = mods[i].id
                mods[i] = starter
                mods[i].id = id
            } else {
                mods.append(starter)
            }
        }
    }

    func search(_ query: String) -> [QuickMod] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return mods }
        return mods.filter {
            $0.name.lowercased().contains(q) || $0.summary.lowercased().contains(q)
                || $0.category.lowercased().contains(q) || $0.rules.lowercased().contains(q)
        }
    }

    func uniqueName(_ base: String) -> String {
        var name = base
        var n = 2
        while mods.contains(where: { $0.name == name }) { name = "\(base) \(n)"; n += 1 }
        return name
    }
}
