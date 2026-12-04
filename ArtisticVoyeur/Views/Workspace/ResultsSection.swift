import AppKit
import SwiftUI

/// The generated prompts, one card per target.
struct ResultsSection: View {
    @Environment(AnalysisController.self) private var controller

    private let columns = [GridItem(.adaptive(minimum: 380), spacing: 20, alignment: .top)]

    var body: some View {
        @Bindable var controller = controller

        if controller.isAnalyzing {
            VStack(alignment: .leading, spacing: 16) {
                header
                LazyVGrid(columns: columns, spacing: 20) {
                    ForEach(controller.pendingTargetNames, id: \.self) { name in
                        PlaceholderCard(targetName: name)
                    }
                }
            }
        } else if !controller.results.isEmpty {
            VStack(alignment: .leading, spacing: 16) {
                header
                LazyVGrid(columns: columns, spacing: 20) {
                    ForEach($controller.results) { $result in
                        ResultCardView(result: $result)
                    }
                }
            }
        } else {
            HStack(spacing: 12) {
                Image(systemName: "text.bubble")
                    .font(.title2)
                    .foregroundStyle(.tertiary)
                Text("Your prompts will appear here after you analyze the image.")
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(.vertical, 28)
        }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text("Prompts")
                .font(.title2.weight(.semibold))
            if let via = viaText, !controller.isAnalyzing {
                Text(via)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if !controller.results.isEmpty {
                CopyButton(label: "Copy All", text: allPromptsText)
            }
        }
    }

    /// e.g. "via Grok (Claude declined)".
    private var viaText: String? {
        guard let provider = controller.resultProvider else { return nil }
        let declined = controller.resultDeclined
        guard !declined.isEmpty else { return "via \(provider.displayName)" }
        let names = ListFormatter.localizedString(byJoining: declined.map(\.displayName))
        return "via \(provider.displayName) (\(names) declined)"
    }

    private var allPromptsText: String {
        controller.results.map { result in
            var block = "## \(result.targetName)\n\(result.prompt)"
            if let negative = result.negativePrompt { block += "\n\nNegative prompt: \(negative)" }
            return block
        }.joined(separator: "\n\n")
    }
}

struct ResultCardView: View {
    @Binding var result: PromptResult

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text(result.targetName)
                    .font(.headline)
                Spacer()
                CopyButton(label: "Copy", text: result.prompt)
            }

            TextField("Prompt", text: $result.prompt, axis: .vertical)
                .textFieldStyle(.plain)
                .font(.body)
                .lineSpacing(3)
                .lineLimit(4...24)
                .padding(12)
                .background(.background.opacity(0.55), in: .rect(cornerRadius: 12))

            if result.negativePrompt != nil {
                HStack(alignment: .firstTextBaseline) {
                    Text("Negative prompt")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    CopyButton(label: "Copy", text: result.negativePrompt ?? "")
                }
                TextField("Negative prompt", text: negativeBinding, axis: .vertical)
                    .textFieldStyle(.plain)
                    .font(.callout)
                    .lineLimit(2...10)
                    .padding(10)
                    .background(.background.opacity(0.55), in: .rect(cornerRadius: 10))
            }

            Text("\(wordCount) words")
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
        .padding(18)
        .background(.regularMaterial, in: .rect(cornerRadius: 22))
        .overlay {
            RoundedRectangle(cornerRadius: 22)
                .strokeBorder(.separator.opacity(0.6), lineWidth: 0.5)
        }
    }

    private var negativeBinding: Binding<String> {
        Binding(get: { result.negativePrompt ?? "" }, set: { result.negativePrompt = $0 })
    }

    private var wordCount: Int {
        result.prompt.split(whereSeparator: \.isWhitespace).count
    }
}

/// A grey stand-in card shown while waiting for the model.
private struct PlaceholderCard: View {
    let targetName: String

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(targetName)
                .font(.headline)
            Text(String(repeating: "A detailed prompt describing the subject, light and color of the image. ", count: 3))
                .redacted(reason: .placeholder)
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.background.opacity(0.55), in: .rect(cornerRadius: 12))
        }
        .padding(18)
        .background(.regularMaterial, in: .rect(cornerRadius: 22))
        .phaseAnimator([0.55, 1.0]) { view, opacity in
            view.opacity(opacity)
        } animation: { _ in .easeInOut(duration: 1.1) }
    }
}

/// Copies text and briefly confirms with a checkmark.
struct CopyButton: View {
    var label: String
    var text: String
    @State private var copied = false

    var body: some View {
        Button {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
            copied = true
            Task {
                try? await Task.sleep(for: .seconds(1.6))
                copied = false
            }
        } label: {
            Label(copied ? "Copied" : label, systemImage: copied ? "checkmark" : "doc.on.doc")
                .contentTransition(.symbolEffect(.replace))
        }
        .buttonStyle(.glass)
        .controlSize(.small)
        .disabled(text.isEmpty)
    }
}
