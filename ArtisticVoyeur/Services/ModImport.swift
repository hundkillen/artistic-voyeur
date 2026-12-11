import AppKit
import UniformTypeIdentifiers

/// "Import Mods…": adds the mods in an .avmods file to a set (made if needed), without touching other mods.
/// Every source id ever imported is remembered, so importing again adds nothing twice and mods you deleted
/// don't come back. Each mod passes the on-device ContentGuard first.
@MainActor
enum ModImport {
    static let fileExtension = "avmods"
    private static let ledgerKey = "importedModSources"

    struct File: Decodable {
        var format: String
        var version: Int
        var set: String?
        var mods: [Item]
    }

    struct Item: Decodable {
        var sourceID: String
        var mod: QuickMod
        var thumbnail: Data?
    }

    struct Result {
        var added = 0
        var alreadyImported = 0
        var sameExists = 0
        var blocked: [String] = []
        var setName = ""
    }

    static func importWithPanel(into store: ModStore) -> QuickMod.ID? {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType(filenameExtension: fileExtension) ?? .json, .json]
        panel.allowsMultipleSelection = false
        panel.message = "Choose an .\(fileExtension) file. Its mods are added to a set; nothing you have is changed."
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        let alert = NSAlert()
        guard let data = try? Data(contentsOf: url), let file = try? JSONDecoder().decode(File.self, from: data),
              file.format == "artistic-voyeur-mods"
        else {
            alert.messageText = "This isn't a mods file"
            alert.informativeText = "Choose an .\(fileExtension) file."
            alert.runModal()
            return nil
        }
        let (result, firstID) = run(file, into: store)
        alert.messageText = result.added == 0 ? "No new mods" : "Added \(result.added) mod\(result.added == 1 ? "" : "s") to “\(result.setName)”"
        var lines: [String] = []
        if result.alreadyImported > 0 { lines.append("\(result.alreadyImported) were imported before (or deleted by you) and were skipped.") }
        if result.sameExists > 0 { lines.append("\(result.sameExists) already exist with the same name and text.") }
        if !result.blocked.isEmpty { lines.append("Not added (content rules): " + result.blocked.joined(separator: ", ") + ".") }
        alert.informativeText = lines.isEmpty ? "Pick the set in the Quick Mods bar to see them." : lines.joined(separator: "\n")
        alert.runModal()
        return firstID
    }

    static func run(_ file: File, into store: ModStore) -> (Result, QuickMod.ID?) {
        var result = Result()
        var ledger = Set(UserDefaults.standard.stringArray(forKey: ledgerKey) ?? [])
        let name = (file.set?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 } ?? "Imported"
        let set = store.sets.first { $0.name.caseInsensitiveCompare(name) == .orderedSame } ?? store.addSet(named: name)
        store.selectSet(set.id)
        result.setName = set.name
        var firstID: QuickMod.ID?
        for item in file.mods {
            if ledger.contains(item.sourceID) { result.alreadyImported += 1; continue }
            var mod = item.mod
            let rules = mod.rules.trimmingCharacters(in: .whitespacesAndNewlines)
            if store.mods.contains(where: { $0.name == mod.name && $0.rules.trimmingCharacters(in: .whitespacesAndNewlines) == rules }) {
                result.sameExists += 1
                ledger.insert(item.sourceID)
                continue
            }
            if ContentGuard.problem(in: mod.name + "\n" + mod.rules + "\n" + mod.options.joined(separator: "\n")) != nil {
                result.blocked.append(mod.name)
                continue
            }
            mod.id = UUID()
            mod.name = store.uniqueName(mod.name)
            mod.useCount = 0
            mod.lastUsed = nil
            let added = store.add(mod)
            store.add([added.id], toSet: set.id)
            if let thumbnail = item.thumbnail { ModThumbnails.shared.set(thumbnail, for: added.id) }
            ledger.insert(item.sourceID)
            result.added += 1
            if firstID == nil { firstID = added.id }
        }
        UserDefaults.standard.set(Array(ledger).sorted(), forKey: ledgerKey)
        return (result, firstID)
    }
}
