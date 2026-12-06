import SwiftUI

/// Pick a mod's variant: its options as glass buttons, your own text, or let the AI choose.
/// Used as the chip popover ("Always ask" mods) and as a sheet when the AI asks a question.
struct ModChoicePicker: View {
    let title: String
    var subtitle: String?
    let options: [String]
    let allowsCustom: Bool
    var lastChoice: String?
    var onPick: (String?) -> Void
    var onCancel: () -> Void

    @State private var custom = ""
    @FocusState private var customFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.headline)
                if let subtitle {
                    Text(subtitle)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }

            if !options.isEmpty {
                GlassEffectContainer(spacing: 6) {
                    FlowLayout(spacing: 6) {
                        ForEach(options, id: \.self) { option in
                            let isLast = option == lastChoice
                            Button { onPick(option) } label: {
                                Text(option)
                                    .font(.callout.weight(.medium))
                                    .padding(.horizontal, 11)
                                    .padding(.vertical, 5)
                                    .foregroundStyle(isLast ? Color.white : Color.primary)
                            }
                            .buttonStyle(.plain)
                            .glassEffect(isLast ? .regular.tint(.accentColor).interactive() : .regular.interactive(), in: .capsule)
                            .help(isLast ? "Picked last time" : option)
                        }
                    }
                }
            }

            if allowsCustom {
                HStack(spacing: 8) {
                    TextField("Own…", text: $custom, prompt: Text(options.isEmpty ? "Type your answer" : "Or type your own"))
                        .textFieldStyle(.roundedBorder)
                        .focused($customFocused)
                        .onSubmit(useCustom)
                    Button("Use", action: useCustom)
                        .buttonStyle(.glassProminent)
                        .disabled(custom.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }

            HStack {
                Button {
                    onPick(nil)
                } label: {
                    Label("Let AI Choose", systemImage: "sparkles")
                }
                .buttonStyle(.glass)
                Spacer()
                Button("Cancel", action: onCancel)
                    .keyboardShortcut(.cancelAction)
            }
        }
        .padding(18)
        .frame(width: 380)
        .onAppear { if options.isEmpty { customFocused = true } }
    }

    private func useCustom() {
        let text = custom.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        onPick(text)
    }
}

/// The AI (or an "Always ask" mod in a stack or card menu) asks before rewriting.
struct ModQuestionSheet: View {
    let question: AnalysisController.ModQuestion
    @Environment(AnalysisController.self) private var controller
    @Environment(ModStore.self) private var mods

    var body: some View {
        ModChoicePicker(
            title: question.question,
            subtitle: question.modName,
            options: question.options,
            allowsCustom: question.allowsCustom,
            lastChoice: question.lastChoice,
            onPick: { answer in
                controller.pendingModQuestion = nil
                if let id = question.modID, let answer { mods.setLastChoice(answer, for: id) }
                question.resume(answer)
            },
            onCancel: { controller.pendingModQuestion = nil }
        )
    }
}
