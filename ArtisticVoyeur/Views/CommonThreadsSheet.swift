import SwiftUI

/// "What do my working prompts have in common?": one AI call over the prompts you marked Works
/// (compared with the Weak ones), with a drafted mod you can save.
struct CommonThreadsSheet: View {
    @Environment(AnalysisController.self) private var controller
    @Environment(HistoryStore.self) private var history
    @Environment(ModStore.self) private var store
    @Environment(SettingsStore.self) private var settings
    @Environment(\.dismiss) private var dismiss

    @State private var answer: AnalysisController.CommonThreads?
    @State private var draft: QuickMod?
    @State private var isWorking = false
    @State private var errorText: String?

    /// Up to 20 working and 8 weak prompts, newest first, without duplicates.
    static func samples(in entries: [HistoryEntry]) -> (works: [String], weak: [String]) {
        var works: [String] = [], weak: [String] = [], seen = Set<String>()
        for entry in entries.sorted(by: { $0.updatedAt > $1.updatedAt }) {
            for result in entry.results {
                let prompt = result.prompt.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !prompt.isEmpty, seen.insert(prompt).inserted else { continue }
                if result.outcome == .works, works.count < 20 { works.append(prompt) }
                if result.outcome == .weak, weak.count < 8 { weak.append(prompt) }
            }
        }
        return (works, weak)
    }

    var body: some View {
        let samples = Self.samples(in: history.entries)
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Label("What your working prompts share", systemImage: "sparkle.magnifyingglass")
                    .font(.title2.weight(.semibold))
                Text("Looks at \(samples.works.count) prompts you marked Works\(samples.weak.isEmpty ? "" : ", compared with \(samples.weak.count) marked Weak"). Refused prompts are left out.")
                    .foregroundStyle(.secondary)
            }

            HStack {
                Button {
                    run(samples)
                } label: {
                    Label(answer == nil ? "Find Common Threads" : "Look Again", systemImage: "sparkles")
                }
                .buttonStyle(.glassProminent)
                .disabled(isWorking || samples.works.count < 2)
                if isWorking { ProgressView().controlSize(.small) }
                if let errorText {
                    Label(errorText, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange).font(.callout)
                }
            }

            if let answer {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        if !answer.summary.isEmpty {
                            Text(answer.summary).font(.body)
                        }
                        findings("They share", answer.patterns, symbol: "checkmark.circle.fill", color: .green)
                        findings("The weak ones", answer.avoid, symbol: "minus.circle.fill", color: .yellow)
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
                    Text(samples.works.count < 2
                         ? "Mark at least two prompts as Works (the ✓ seal on a card) to compare them."
                         : "One AI call finds the habits behind your hits and drafts a mod from them.")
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
        .frame(width: 640, height: answer == nil ? 380 : 760)
        .animation(.smooth, value: answer == nil)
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

    private func run(_ samples: (works: [String], weak: [String])) {
        isWorking = true
        errorText = nil
        Task {
            defer { isWorking = false }
            do {
                let found = try await controller.commonThreads(works: samples.works, weak: samples.weak, settings: settings)
                withAnimation(.smooth) {
                    answer = found
                    draft = found.mod
                }
            } catch {
                let presented = PresentedError(error)
                errorText = [presented.title, presented.suggestion].compactMap { $0 }.joined(separator: ". ")
            }
        }
    }
}
