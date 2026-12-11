import SwiftUI

/// Prompt Insights ("What Do They Share?"): one AI call over the prompts you marked, for all generators or one.
/// Works vs Weak gives the writing habits behind your hits (and a mod). For one generator, Refused prompts are
/// included to spot wording that gets allowed content refused, with neutral alternatives; explicit content is only
/// labelled, never rewritten. Only prompt text is sent.
struct CommonThreadsSheet: View {
    @Environment(AnalysisController.self) private var controller
    @Environment(HistoryStore.self) private var history
    @Environment(ModStore.self) private var store
    @Environment(TargetStore.self) private var targetStore
    @Environment(SettingsStore.self) private var settings
    @Environment(\.dismiss) private var dismiss
    @Environment(\.undoManager) private var undoManager

    /// nil = all generators.
    @State private var generator: String?
    @State private var answer: AnalysisController.CommonThreads?
    @State private var draft: QuickMod?
    @State private var isWorking = false
    @State private var errorText: String?
    @State private var tipsApplied: ChangeLog.Entry.ID?

    struct Samples {
        var works: [String] = []
        var weak: [String] = []
        var refused: [String] = []
    }

    /// Newest first, without duplicates: up to 20 Works, 8 Weak and (for one generator) 15 Refused.
    static func samples(in entries: [HistoryEntry], generator: String? = nil) -> Samples {
        var samples = Samples()
        var seen = Set<String>()
        for entry in entries.sorted(by: { $0.updatedAt > $1.updatedAt }) {
            for result in entry.results where generator == nil || result.targetName == generator {
                for marked in result.markedVersions.reversed() {
                    let prompt = marked.prompt.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !prompt.isEmpty, seen.insert(prompt).inserted else { continue }
                    switch marked.outcome {
                    case .works: if samples.works.count < 20 { samples.works.append(prompt) }
                    case .weak: if samples.weak.count < 8 { samples.weak.append(prompt) }
                    case .refused: if generator != nil, samples.refused.count < 15 { samples.refused.append(prompt) }
                    }
                }
            }
        }
        return samples
    }

    /// Generators that have marked prompts, most marks first.
    static func markedGenerators(in entries: [HistoryEntry]) -> [(name: String, count: Int)] {
        var counts: [String: Int] = [:]
        for entry in entries {
            for result in entry.results where !result.markedVersions.isEmpty { counts[result.targetName, default: 0] += 1 }
        }
        return counts.map { ($0.key, $0.value) }
            .sorted { $0.count == $1.count ? $0.name < $1.name : $0.count > $1.count }
    }

    /// Enough to compare: two hits, or (for one generator) a hit and a refusal.
    static func canRun(_ samples: Samples) -> Bool {
        samples.works.count >= 2 || (samples.works.count >= 1 && !samples.refused.isEmpty)
    }

    var body: some View {
        let samples = Self.samples(in: history.entries, generator: generator)
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Label("Prompt Insights", systemImage: "sparkle.magnifyingglass")
                    .font(.title2.weight(.semibold))
                Text(description(samples))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack(spacing: 10) {
                Picker("Generator", selection: $generator) {
                    Text("All Generators").tag(String?.none)
                    Divider()
                    ForEach(Self.markedGenerators(in: history.entries), id: \.name) { item in
                        Text("\(item.name) (\(item.count))").tag(Optional(item.name))
                    }
                }
                .fixedSize()
                .disabled(isWorking)
                .onChange(of: generator) {
                    answer = nil
                    draft = nil
                    tipsApplied = nil
                }

                Button {
                    run(samples)
                } label: {
                    Label(answer == nil ? "Find Insights" : "Look Again", systemImage: "sparkles")
                }
                .buttonStyle(.glassProminent)
                .disabled(isWorking || !Self.canRun(samples))
                if isWorking { ProgressView().controlSize(.small) }
                Spacer(minLength: 0)
            }
            if let errorText {
                Label(errorText, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange).font(.callout)
            }

            if let answer {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        if !answer.summary.isEmpty {
                            Text(answer.summary).font(.body)
                        }
                        findings("Your hits share", answer.patterns, symbol: "checkmark.circle.fill", color: .green)
                        findings("The weak ones", answer.avoid, symbol: "minus.circle.fill", color: .yellow)
                        triggers(answer.triggers)
                        findings("Over the line here (not rewritten)", answer.notAllowed, symbol: "nosign", color: .red)
                        tipsSection(answer.tips)
                        if draft != nil {
                            Divider()
                            Label("Mod that writes prompts this way", systemImage: "wand.and.stars").font(.headline)
                            ModEditorForm(mod: Binding(get: { draft! }, set: { draft = $0 }), showsTabs: false)
                        }
                    }
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                ContentUnavailableView {
                    Label("Ready when you are", systemImage: "checkmark.seal")
                } description: {
                    Text(Self.canRun(samples)
                         ? "One AI call looks for what your marked prompts have in common. Only the prompt text is sent."
                         : "Mark prompts on their cards (Works, Weak, Refused). You need at least two marked Works\(generator == nil ? "" : ", or one Works and one Refused for this generator").")
                }
                .frame(maxHeight: .infinity)
            }

            HStack {
                Spacer()
                Button("Close") { dismiss() }.keyboardShortcut(.cancelAction)
                if draft != nil {
                    Button("Add Mod") {
                        guard var mod = draft else { return }
                        mod.name = store.uniqueName(mod.name.trimmingCharacters(in: .whitespaces).isEmpty ? "New Mod" : mod.name)
                        store.add(mod, toTab: store.selectedTabID)
                        controller.showToast(.init(message: "Mod “\(mod.name)” saved", entryID: nil))
                        dismiss()
                    }
                    .buttonStyle(.glassProminent)
                    .keyboardShortcut(.defaultAction)
                    .disabled(isWorking)
                }
            }
        }
        .padding(24)
        .frame(width: 680, height: answer == nil ? 420 : 780)
        .animation(.smooth, value: answer == nil)
    }

    private func description(_ samples: Samples) -> String {
        var parts = ["\(samples.works.count) marked Works"]
        if !samples.weak.isEmpty { parts.append("\(samples.weak.count) Weak") }
        if generator != nil, !samples.refused.isEmpty { parts.append("\(samples.refused.count) Refused") }
        let list = ListFormatter.localizedString(byJoining: parts)
        return generator == nil
            ? "Compares \(list) across all generators. Pick one generator to also learn which wording gets allowed content refused there."
            : "Compares \(list) for \(generator!): what your hits share, and which words seem to get allowed content refused, with neutral alternatives."
    }

    @ViewBuilder
    private func triggers(_ items: [AnalysisController.CommonThreads.Trigger]) -> some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("Wording that seems to trigger refusals").font(.headline)
                Text("For allowed content only: the same image, described more neutrally.")
                    .font(.caption).foregroundStyle(.secondary)
                ForEach(items, id: \.self) { item in
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text("“\(item.phrase)”").strikethrough(color: .orange)
                            Image(systemName: "arrow.right").foregroundStyle(.secondary).imageScale(.small)
                            Text("“\(item.alternative)”").fontWeight(.medium)
                        }
                        if !item.note.isEmpty {
                            Text(item.note).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.background.opacity(0.5), in: .rect(cornerRadius: 10))
                }
            }
        }
    }

    @ViewBuilder
    private func tipsSection(_ tips: String) -> some View {
        if let name = generator, !tips.isEmpty, let index = targetStore.targets.firstIndex(where: { $0.name == name }) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Tips for \(name)").font(.headline)
                Text(tips)
                HStack {
                    if let tipsApplied {
                        Label("Added to the style rules", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                        Button("Undo") {
                            ChangeLog.shared.undo(tipsApplied, undoManager: undoManager)
                            self.tipsApplied = nil
                        }
                        .buttonStyle(.glass)
                    } else {
                        Button {
                            applyTips(tips, to: targetStore.targets[index].id, name: name)
                        } label: {
                            Label("Add to \(name)'s Style Rules", systemImage: "text.badge.plus")
                        }
                        .buttonStyle(.glass)
                    }
                }
                .controlSize(.small)
            }
        }
    }

    private func applyTips(_ tips: String, to id: GeneratorTarget.ID, name: String) {
        guard let i = targetStore.index(of: id) else { return }
        let before = targetStore.targets[i].styleRules
        let after = before.trimmingCharacters(in: .whitespacesAndNewlines) + "\n\nLearned from your marked prompts: " + tips
        let store = targetStore
        func put(_ rules: String) { if let i = store.index(of: id) { store.targets[i].styleRules = rules } }
        put(after)
        tipsApplied = ChangeLog.shared.record(
            source: "Prompt Insights", summary: "Tips added to \(name)'s style rules", undoManager: undoManager,
            undo: { put(before) }, redo: { put(after) }
        )
    }

    @ViewBuilder
    private func findings(_ title: String, _ items: [String], symbol: String, color: Color) -> some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text(title).font(.headline)
                ForEach(items, id: \.self) { item in
                    Label {
                        Text(item)
                    } icon: {
                        Image(systemName: symbol).foregroundStyle(color)
                    }
                }
            }
        }
    }

    private func run(_ samples: Samples) {
        isWorking = true
        errorText = nil
        Task {
            defer { isWorking = false }
            do {
                let found = try await controller.commonThreads(works: samples.works, weak: samples.weak, refused: samples.refused,
                                                               generator: generator, settings: settings)
                withAnimation(.smooth) {
                    answer = found
                    draft = found.mod
                    tipsApplied = nil
                }
            } catch {
                let presented = PresentedError(error)
                errorText = [presented.title, presented.suggestion].compactMap { $0 }.joined(separator: ". ")
            }
        }
    }
}
