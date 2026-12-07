import Foundation

/// Changes made by the AI on the user's behalf (Ask AI in the mod editor, Tom's tools), each undoable.
///
/// The list (what, when, by whom) is kept in change-log.json; the undo steps live for this launch only.
/// Every change is also registered with the window's undo manager, so ⌘Z undoes it.
@MainActor
@Observable
final class ChangeLog {
    static let shared = ChangeLog()

    struct Entry: Identifiable, Codable, Hashable, Sendable {
        var id = UUID()
        var date = Date()
        /// "Ask AI" or the assistant's name.
        var source: String
        var summary: String
        var undone = false
    }

    private static let fileName = "change-log.json"
    private static let keep = 500

    private(set) var entries: [Entry]
    @ObservationIgnored private var undoers: [Entry.ID: () -> Void] = [:]
    @ObservationIgnored private var redoers: [Entry.ID: () -> Void] = [:]

    private init() {
        entries = AppFiles.load([Entry].self, from: Self.fileName) ?? []
    }

    /// Records a change that was just applied. `undo` puts things back; `redo` applies it again.
    @discardableResult
    func record(source: String, summary: String, undoManager: UndoManager?, undo: @escaping () -> Void, redo: @escaping () -> Void) -> Entry.ID {
        let entry = Entry(source: source, summary: summary)
        entries.append(entry)
        if entries.count > Self.keep { entries.removeFirst(entries.count - Self.keep) }
        undoers[entry.id] = undo
        redoers[entry.id] = redo
        save()
        register(entry.id, undoing: true, with: undoManager, name: summary)
        return entry.id
    }

    func canUndo(_ id: Entry.ID) -> Bool {
        undoers[id] != nil && entries.first { $0.id == id }?.undone == false
    }

    func canRedo(_ id: Entry.ID) -> Bool {
        redoers[id] != nil && entries.first { $0.id == id }?.undone == true
    }

    func isUndone(_ id: Entry.ID) -> Bool { entries.first { $0.id == id }?.undone ?? false }

    func undo(_ id: Entry.ID, undoManager: UndoManager? = nil) {
        guard canUndo(id), let i = entries.firstIndex(where: { $0.id == id }) else { return }
        undoers[id]?()
        entries[i].undone = true
        save()
        register(id, undoing: false, with: undoManager, name: entries[i].summary)
    }

    func redo(_ id: Entry.ID, undoManager: UndoManager? = nil) {
        guard canRedo(id), let i = entries.firstIndex(where: { $0.id == id }) else { return }
        redoers[id]?()
        entries[i].undone = false
        save()
        register(id, undoing: true, with: undoManager, name: entries[i].summary)
    }

    func clear() {
        entries = []
        undoers = [:]
        redoers = [:]
        save()
    }

    private func register(_ id: Entry.ID, undoing: Bool, with undoManager: UndoManager?, name: String) {
        guard let undoManager else { return }
        undoManager.registerUndo(withTarget: self) { log in
            MainActor.assumeIsolated {
                if undoing { log.undo(id, undoManager: undoManager) } else { log.redo(id, undoManager: undoManager) }
            }
        }
        undoManager.setActionName(name.count > 40 ? String(name.prefix(39)) + "…" : name)
    }

    private func save() {
        AppFiles.save(entries, to: Self.fileName)
    }
}
