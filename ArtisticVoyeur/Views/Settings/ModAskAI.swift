import SwiftUI

/// One changed field of a mod, for previews ("Strength: Normal → Strong").
struct ModFieldChange: Identifiable, Hashable {
    var id: String { field }
    let field: String
    let old: String
    let new: String
    /// Long text (the rules) is shown as a word diff.
    var isLongText = false

    static func changes(from old: QuickMod, to new: QuickMod) -> [ModFieldChange] {
        var list: [ModFieldChange] = []
        func add(_ field: String, _ a: String, _ b: String, long: Bool = false) {
            if a != b { list.append(ModFieldChange(field: field, old: a, new: b, isLongText: long)) }
        }
        add("Name", old.name, new.name)
        add("Icon", old.icon, new.icon)
        add("Color", old.colorName.capitalized, new.colorName.capitalized)
        add("Summary", old.summary, new.summary)
        add("Strength", QuickMod.strengthName(old.strength), QuickMod.strengthName(new.strength))
        add("Use for", old.kind.title, new.kind.title)
        add("Speed", old.speed?.title ?? "Default", new.speed?.title ?? "Default")
        add("Options", old.options.joined(separator: ", "), new.options.joined(separator: ", "))
        add("Ask", old.askMode.title, new.askMode.title)
        add("Pick several", old.allowsMultiple ? "On" : "Off", new.allowsMultiple ? "On" : "Off")
        add("Changes pose", old.changesPose ? "On" : "Off", new.changesPose ? "On" : "Off")
        add("Changes only", old.aspects.isEmpty ? "Everything" : old.aspects.joined(separator: ", "),
            new.aspects.isEmpty ? "Everything" : new.aspects.joined(separator: ", "))
        add("Own variant", old.allowCustomOption ? "Allowed" : "Off", new.allowCustomOption ? "Allowed" : "Off")
        add("Rules", old.rules, new.rules, long: true)
        return list
    }
}

/// The before → after of a change, compact enough for a chat card or the mod editor.
struct ModChangesList: View {
    let changes: [ModFieldChange]
    var rulesLineLimit: Int? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(changes) { change in
                if change.isLongText {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(change.field).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        Text(Self.diff(change.old, change.new))
                            .font(.callout)
                            .lineLimit(rulesLineLimit)
                            .textSelection(.enabled)
                    }
                } else {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(change.field).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                            .frame(minWidth: 70, alignment: .leading)
                        if !change.old.isEmpty {
                            Text(change.old).strikethrough().foregroundStyle(.secondary)
                            Image(systemName: "arrow.right").font(.caption2).foregroundStyle(.tertiary)
                        }
                        Text(change.new.isEmpty ? "(none)" : change.new).fontWeight(.medium)
                    }
                    .font(.callout)
                }
            }
        }
    }

    /// Green = added, red struck = removed.
    static func diff(_ old: String, _ new: String) -> AttributedString {
        var result = AttributedString()
        for part in WordDiff.diff(from: old, to: new) {
            switch part {
            case .same(let text):
                result += AttributedString(text)
            case .added(let text):
                var a = AttributedString(text)
                a.backgroundColor = Color.green.opacity(0.25)
                result += a
            case .removed(let text):
                var r = AttributedString(text)
                r.strikethroughStyle = .single
                r.foregroundColor = .red
                result += r
            }
        }
        return result
    }
}

/// "Ask AI…" at the bottom of the mod editor: say what to change, preview it, Apply (undoable) or Discard.
struct ModAskAIBar: View {
    @Binding var mod: QuickMod
    @Environment(AnalysisController.self) private var controller
    @Environment(SettingsStore.self) private var settings
    @Environment(ModStore.self) private var store
    @Environment(\.undoManager) private var undoManager
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @AppStorage("fastModDrafts") private var fastDrafts = true
    @State private var request = ""
    @State private var isWorking = false
    @State private var proposal: QuickMod?
    @State private var note: String?
    @State private var errorText: String?
    @State private var applied: ChangeLog.Entry.ID?
    @State private var task: Task<Void, Never>?

    private var changes: [ModFieldChange] {
        proposal.map { ModFieldChange.changes(from: mod, to: $0) } ?? []
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("Ask AI").font(.headline)
                Text("with \(settings.modDrafterName(fast: fastDrafts))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .help("Choose who writes mods in Settings → Providers → Create mods with")
            }
            HStack(spacing: 8) {
                Image(systemName: "sparkles").foregroundStyle(.tint)
                TextField("Ask AI", text: $request, prompt: Text("e.g. make it stronger on lighting, or add a Roger Rabbit option"), axis: .vertical)
                    .textFieldStyle(.plain)
                    .lineLimit(1...3)
                    .onSubmit(ask)
                    .disabled(isWorking)
                if isWorking {
                    ProgressView().controlSize(.small)
                    Button("Stop", systemImage: "stop.fill") { task?.cancel() }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                } else {
                    Button("Ask", systemImage: "arrow.up.circle.fill", action: ask)
                        .labelStyle(.iconOnly)
                        .font(.title2)
                        .buttonStyle(.borderless)
                        .disabled(request.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .keyboardShortcut(.return, modifiers: .command)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .glassEffect(.regular, in: .rect(cornerRadius: 14))

            if let errorText {
                Label(errorText, systemImage: "exclamationmark.triangle.fill")
                    .font(.callout)
                    .foregroundStyle(.orange)
            }

            if let proposal {
                proposalCard(proposal)
                    .transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
            } else if let applied, ChangeLog.shared.entries.contains(where: { $0.id == applied }) {
                HStack(spacing: 8) {
                    let undone = ChangeLog.shared.isUndone(applied)
                    Label(undone ? "Change undone" : "Change applied", systemImage: undone ? "arrow.uturn.backward.circle" : "checkmark.circle.fill")
                        .foregroundStyle(undone ? Color.secondary : Color.green)
                    Spacer()
                    if undone {
                        Button("Redo") { ChangeLog.shared.redo(applied, undoManager: undoManager) }
                    } else {
                        Button("Undo") { ChangeLog.shared.undo(applied, undoManager: undoManager) }
                    }
                }
                .font(.callout)
                .buttonStyle(.glass)
                .controlSize(.small)
            }
        }
        .animation(reduceMotion ? nil : .smooth, value: proposal)
        .onChange(of: mod.id) {
            proposal = nil
            note = nil
            errorText = nil
            applied = nil
        }
    }

    private func proposalCard(_ proposal: QuickMod) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Suggested changes", systemImage: "wand.and.sparkles").font(.subheadline.weight(.semibold))
                Spacer()
            }
            if let note { Text(note).font(.callout).foregroundStyle(.secondary) }
            if changes.isEmpty {
                Text("Nothing would change.").font(.callout).foregroundStyle(.secondary)
            } else {
                ModChangesList(changes: changes)
            }
            HStack {
                Spacer()
                Button("Discard") { self.proposal = nil; note = nil }
                    .buttonStyle(.glass)
                Button("Apply") { apply(proposal) }
                    .buttonStyle(.glassProminent)
                    .disabled(changes.isEmpty)
            }
        }
        .padding(14)
        .background(.regularMaterial, in: .rect(cornerRadius: 14))
        .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(.separator, lineWidth: 0.5) }
    }

    private func ask() {
        let text = request.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isWorking else { return }
        isWorking = true
        errorText = nil
        proposal = nil
        applied = nil
        let base = mod
        task = Task {
            defer { isWorking = false }
            do {
                let answer = try await controller.reviseMod(base, request: text, settings: settings)
                guard !Task.isCancelled, mod.id == base.id else { return }
                proposal = answer.mod
                note = answer.note
            } catch is CancellationError {
            } catch {
                guard !Task.isCancelled else { return }
                let presented = PresentedError(error)
                errorText = [presented.title, presented.suggestion].compactMap { $0 }.joined(separator: ". ")
            }
        }
    }

    /// One undoable step. Mods in the library are undone through the store (so undo works even after
    /// switching to another mod); drafts are undone through the binding.
    private func apply(_ proposal: QuickMod) {
        let before = mod
        var after = proposal
        after.id = before.id
        let summary = "Ask AI: \(request.trimmingCharacters(in: .whitespacesAndNewlines)) (\(before.name))"
        mod = after
        let binding = $mod
        let store = store
        let inLibrary = store.index(of: before.id) != nil
        func put(_ value: QuickMod) {
            if inLibrary {
                if let i = store.index(of: value.id) { store.mods[i] = value }
            } else {
                binding.wrappedValue = value
            }
        }
        applied = ChangeLog.shared.record(
            source: "Ask AI", summary: summary, undoManager: undoManager,
            undo: { put(before) }, redo: { put(after) }
        )
        self.proposal = nil
        note = nil
        request = ""
    }
}
