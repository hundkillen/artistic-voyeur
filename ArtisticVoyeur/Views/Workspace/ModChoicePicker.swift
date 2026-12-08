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

    /// 380 in the chip popover; the AI's questions get a wider sheet.
    var width: CGFloat = 380

    @State private var custom = ""
    @State private var contentHeight: CGFloat = 0
    @FocusState private var customFocused: Bool

    /// Past this the question and options scroll, so the buttons below always show.
    private let maxScrollHeight: CGFloat = 460

    /// Sentence-long answers read better as full-width rows than as capsules.
    private var usesRows: Bool { options.contains { $0.count > 28 } }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ScrollView {
                questionAndOptions
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
            }
            .frame(height: min(max(contentHeight, 1), maxScrollHeight))
            .scrollBounceBehavior(.basedOnSize)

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
        .frame(width: width)
        .onAppear { if options.isEmpty { customFocused = true } }
    }

    private var questionAndOptions: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.headline)
                    .fixedSize(horizontal: false, vertical: true)
                if let subtitle {
                    Text(subtitle)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if !options.isEmpty {
                GlassEffectContainer(spacing: 6) {
                    if usesRows {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(options, id: \.self) { option in optionButton(option, row: true) }
                        }
                    } else {
                        FlowLayout(spacing: 6) {
                            ForEach(options, id: \.self) { option in optionButton(option, row: false) }
                        }
                    }
                }
            }
        }
    }

    private func optionButton(_ option: String, row: Bool) -> some View {
        let isLast = option == lastChoice
        return Button { onPick(option) } label: {
            Text(option)
                .font(.callout.weight(.medium))
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: row ? .infinity : nil, alignment: .leading)
                .padding(.horizontal, row ? 12 : 11)
                .padding(.vertical, row ? 8 : 5)
                .foregroundStyle(isLast ? Color.white : Color.primary)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .glassEffect(isLast ? .regular.tint(.accentColor).interactive() : .regular.interactive(),
                     in: row ? AnyShape(.rect(cornerRadius: 12)) : AnyShape(.capsule))
        .help(isLast ? "Picked last time" : option)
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
            onCancel: { controller.pendingModQuestion = nil },
            width: 520
        )
    }
}
