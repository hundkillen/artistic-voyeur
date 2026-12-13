import SwiftUI

/// Saved rules as rows: use or not, edit, delete. For a generator's lessons and the general analysis rules.
struct LearnedRuleRows: View {
    @Binding var rules: [TargetLesson]

    var body: some View {
        ForEach($rules) { $rule in
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Toggle("Use this rule", isOn: $rule.isOn)
                    .labelsHidden()
                    .toggleStyle(.checkbox)
                TextField("Rule", text: $rule.text, axis: .vertical)
                    .labelsHidden()
                    .textFieldStyle(.plain)
                    .foregroundStyle(rule.isOn ? .primary : .secondary)
                Button("Delete Rule", systemImage: "trash") { rules.removeAll { $0.id == rule.id } }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .help("Delete this rule")
            }
        }
    }
}

/// A suggested rule with Save and Skip.
struct LearnedSuggestionCard: View {
    let title: String
    let text: String
    let detail: String
    var canSave = true
    /// nil = already answered, no buttons.
    var answer: ((Bool) -> Void)?

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: "lightbulb.fill").foregroundStyle(.yellow).font(.title3)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.headline)
                Text(text).font(.callout).textSelection(.enabled)
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            if let answer {
                Button("Skip") { answer(false) }.buttonStyle(.glass)
                Button("Save") { answer(true) }.buttonStyle(.glassProminent).disabled(!canSave)
            }
        }
        .padding(12)
        .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 14))
    }
}

/// The suggestion that's waiting for an answer, if any: what the analysis often misses.
struct AnalysisRuleSuggestion: View {
    private let learning = AnalysisLearning.shared

    var body: some View {
        if let suggestion = learning.suggestion {
            LearnedSuggestionCard(title: "Often missed in your images", text: suggestion.text,
                                  detail: "Seen on \(suggestion.images) images. Save it to use it in every new analysis, for all generators.") {
                learning.answer(save: $0)
            }
        }
    }
}

/// Settings → Analysis Prompt: the general rules and what they're based on.
struct AnalysisRulesSection: View {
    @Bindable private var learning = AnalysisLearning.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Learned from results").font(.headline)
            Text("When Compare & Improve finds the same miss on several images, it suggests a rule here. Saved rules are sent with every analysis, for all generators.")
                .font(.callout)
                .foregroundStyle(.secondary)
            AnalysisRuleSuggestion()
            if !learning.rules.isEmpty {
                VStack(alignment: .leading, spacing: 10) { LearnedRuleRows(rules: $learning.rules) }
                    .padding(12)
                    .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 10))
            }
            HStack {
                Toggle("Look for rules", isOn: $learning.isOn)
                    .help("Collects what comparisons say was missed, as text on this Mac, and makes a small text-only AI call after every \(AnalysisLearning.imagesPerCheck) new images.")
                Spacer()
                if learning.imageCount > 0 {
                    Text("Notes from \(learning.imageCount) image\(learning.imageCount == 1 ? "" : "s")")
                        .font(.callout).foregroundStyle(.secondary)
                    Button("Forget Notes") { learning.forgetMisses() }
                        .buttonStyle(.glass)
                        .help("Forget what was collected. Saved rules stay.")
                }
            }
        }
    }
}
