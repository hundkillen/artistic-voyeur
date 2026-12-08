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
    /// Multi-pick: options are ticked, then applied together with Apply (N). [] = let the AI choose.
    var multiple = false
    var preselected: [String] = []
    var onPickMany: (([String]) -> Void)?

    @State private var custom = ""
    /// Ticked variants, in the order they were ticked.
    @State private var selected: [String] = []
    /// Your own variants typed in this time (multi-pick).
    @State private var extra: [String] = []
    @State private var contentHeight: CGFloat = 0
    @FocusState private var customFocused: Bool

    /// Past this the question and options scroll, so the buttons below always show.
    private let maxScrollHeight: CGFloat = 460

    /// Sentence-long answers read better as full-width rows than as capsules.
    private var usesRows: Bool { shownOptions.contains { $0.count > 28 } }

    private var isMulti: Bool { multiple && onPickMany != nil }
    private var shownOptions: [String] { options + extra }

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
                    TextField("Own…", text: $custom, prompt: Text(isMulti ? "Add your own" : options.isEmpty ? "Type your answer" : "Or type your own"))
                        .textFieldStyle(.roundedBorder)
                        .focused($customFocused)
                        .onSubmit(useCustom)
                    if isMulti {
                        Button("Add", action: useCustom)
                            .buttonStyle(.glass)
                            .disabled(custom.trimmingCharacters(in: .whitespaces).isEmpty)
                    } else {
                        Button("Use", action: useCustom)
                            .buttonStyle(.glassProminent)
                            .disabled(custom.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
            }

            HStack {
                Button {
                    if isMulti { onPickMany?([]) } else { onPick(nil) }
                } label: {
                    Label("Let AI Choose", systemImage: "sparkles")
                }
                .buttonStyle(.glass)
                Spacer()
                Button("Cancel", action: onCancel)
                    .keyboardShortcut(.cancelAction)
                if isMulti {
                    Button("Apply (\(selected.count))") { onPickMany?(selected) }
                        .buttonStyle(.glassProminent)
                        .keyboardShortcut(.defaultAction)
                        .disabled(selected.isEmpty)
                }
            }
        }
        .padding(18)
        .frame(width: width)
        .onAppear {
            if isMulti {
                extra = preselected.filter { !options.contains($0) }
                selected = preselected
            }
            if options.isEmpty { customFocused = true }
        }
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

            if !shownOptions.isEmpty {
                if isMulti {
                    Text("Tick as many as you like; they're applied together.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                GlassEffectContainer(spacing: 6) {
                    if usesRows {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(shownOptions, id: \.self) { option in optionButton(option, row: true) }
                        }
                    } else {
                        FlowLayout(spacing: 6) {
                            ForEach(shownOptions, id: \.self) { option in optionButton(option, row: false) }
                        }
                    }
                }
            }
        }
    }

    private func optionButton(_ option: String, row: Bool) -> some View {
        let isLast = isMulti ? selected.contains(option) : option == lastChoice
        return Button {
            if isMulti { toggle(option) } else { onPick(option) }
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                if isMulti {
                    Image(systemName: isLast ? "checkmark.circle.fill" : "circle")
                        .imageScale(.small)
                }
                Text(option)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .font(.callout.weight(.medium))
            .frame(maxWidth: row ? .infinity : nil, alignment: .leading)
            .padding(.horizontal, row ? 12 : 11)
            .padding(.vertical, row ? 8 : 5)
            .foregroundStyle(isLast ? Color.white : Color.primary)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .glassEffect(isLast ? .regular.tint(.accentColor).interactive() : .regular.interactive(),
                     in: row ? AnyShape(.rect(cornerRadius: 12)) : AnyShape(.capsule))
        .help(isMulti ? option : isLast ? "Picked last time" : option)
        .accessibilityAddTraits(isMulti && isLast ? .isSelected : [])
    }

    private func toggle(_ option: String) {
        if let i = selected.firstIndex(of: option) { selected.remove(at: i) } else { selected.append(option) }
    }

    private func useCustom() {
        let text = custom.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        if isMulti {
            if !shownOptions.contains(text) { extra.append(text) }
            if !selected.contains(text) { selected.append(text) }
            custom = ""
        } else {
            onPick(text)
        }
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
            width: 520,
            multiple: question.allowsMultiple,
            preselected: question.lastChoices,
            onPickMany: question.resumeMany.map { resume in
                { answers in
                    controller.pendingModQuestion = nil
                    if let id = question.modID, !answers.isEmpty { mods.setLastChoices(answers, for: id) }
                    resume(answers)
                }
            }
        )
    }
}
