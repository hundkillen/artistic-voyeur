import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// The card's image menu: open the prompt in Grok/ChatGPT (free with a subscription), generate in the app
/// (priced), or add a result image you made elsewhere.
struct ImageActionsMenu: View {
    let card: PromptResult
    var onAddFromFile: () -> Void
    @Environment(AnalysisController.self) private var controller
    @Environment(SettingsStore.self) private var settings

    var body: some View {
        Menu {
            Section("Make the image (prompt is copied)") {
                Button { open("https://grok.com/imagine", host: "grok.com", service: "Grok") } label: { Label("Open in Grok", systemImage: "bolt") }
                Button { open("https://chatgpt.com/", host: "chatgpt.com", service: "ChatGPT") } label: { Label("Open in ChatGPT", systemImage: "circle.hexagongrid") }
            }
            Section("Generate here (uses your API)") {
                Button {
                    controller.generateImage(for: card.id, settings: settings)
                } label: {
                    Label("Generate with \(settings.imageProvider.displayName)\(priceText)", systemImage: "sparkles")
                }
            }
            Section("Compare a result with the original") {
                Button("Add Result Image…", action: onAddFromFile)
                Button("Paste Result Image") {
                    if let source = ImageImporter.clipboardSource() { controller.addResultImage(source, to: card.id) }
                }
            }
        } label: {
            Image(systemName: "photo.badge.plus")
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Make an image from this prompt, or add one to compare with the original")
    }

    private var priceText: String {
        guard let price = settings.imagePriceEstimate else { return "" }
        return String(format: " (≈ $%.2f)", price)
    }

    private func open(_ url: String, host: String, service: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(card.prompt, forType: .string)
        controller.showToast(.init(message: "Prompt copied, paste with ⌘V in \(service)", entryID: nil))
        if let link = URL(string: url) { BrowserTabs.open(link, matching: host) }
    }
}

/// Small thumbnails of a card's result images; click to compare.
struct ResultImagesStrip: View {
    let card: PromptResult
    var onOpen: (GeneratedImage.ID) -> Void
    @Environment(AnalysisController.self) private var controller

    var body: some View {
        let images = card.generations ?? []
        if !images.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(images.reversed()) { generated in
                        Button { onOpen(generated.id) } label: {
                            ZStack(alignment: .bottomTrailing) {
                                if let image = controller.generatedImage(generated) {
                                    Image(nsImage: image).resizable().scaledToFill()
                                } else {
                                    Rectangle().fill(.quaternary)
                                }
                                if let rating = generated.rating {
                                    Text("\(rating)").font(.caption2.bold()).foregroundStyle(.white)
                                        .padding(4).background(.black.opacity(0.55), in: .circle).padding(3)
                                }
                            }
                            .frame(width: 64, height: 64)
                            .clipShape(.rect(cornerRadius: 10))
                        }
                        .buttonStyle(.plain)
                        .help(generated.provider.map { "Made with \($0.displayName) · click to compare" } ?? "Your result · click to compare")
                    }
                }
            }
        }
    }
}

/// Original vs result side by side, with Compare → differences → "Make it more like".
struct CompareSheet: View {
    let cardID: PromptResult.ID
    @State var generatedID: GeneratedImage.ID
    @Environment(AnalysisController.self) private var controller
    @Environment(TargetStore.self) private var targets
    @Environment(SettingsStore.self) private var settings
    @Environment(\.dismiss) private var dismiss
    @State private var isComparing = false
    @State private var errorText: String?

    private var card: PromptResult? { controller.results.first { $0.id == cardID } }
    private var generated: GeneratedImage? { card?.generations?.first { $0.id == generatedID } }
    /// The latest comparison of this result, kept with the card.
    private var round: ImproveRound? { card?.latestRound(of: generatedID) }
    /// Applied rounds this result can tell something about.
    private var earlier: [ImproveRound] { generated.flatMap { card?.roundsBefore($0) } ?? [] }
    /// The card was changed after the comparison, so applying the fix would replace those changes.
    private var isOutdated: Bool {
        guard let round, let card else { return false }
        return card.prompt != round.basePrompt && card.prompt != round.prompt
    }
    private var note: String { (generated?.note ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
    /// The user wrote something after the comparison: compare again before applying.
    private var hasNewNote: Bool {
        guard let round, round.appliedAt == nil else { return false }
        return !note.isEmpty && note != (round.note ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Compare with the original").font(.title2.weight(.semibold))
                Spacer()
                if let card, (card.generations?.count ?? 0) > 1 {
                    Picker("Result", selection: $generatedID) {
                        ForEach(Array((card.generations ?? []).enumerated()), id: \.element.id) { index, g in
                            Text("Result \(index + 1)").tag(g.id)
                        }
                    }
                    .labelsHidden()
                    .fixedSize()
                }
            }

            HStack(spacing: 14) {
                imageColumn(title: "Original", image: controller.image?.preview)
                imageColumn(title: generated?.provider.map { "Result · \($0.displayName)" } ?? "Result · added by you",
                            image: generated.flatMap { controller.generatedImage($0) })
            }
            .frame(height: round == nil ? 300 : 220)

            if let generated {
                HStack {
                    Text("Your rating").font(.callout).foregroundStyle(.secondary)
                    PromptRatingBar(rating: Binding(get: { generated.rating },
                                                    set: { controller.rateGenerated(generatedID, on: cardID, rating: $0) }))
                    Spacer()
                    Button("Show in Finder") {
                        if let url = controller.generatedURL(generated) { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                    }
                    Button("Delete", role: .destructive) {
                        controller.deleteGenerated(generatedID, from: cardID)
                        dismiss()
                    }
                }
                .buttonStyle(.glass)
                .controlSize(.small)
            }

            if generated != nil {
                WhatsWrongField(text: Binding(get: { generated?.note ?? "" },
                                              set: { controller.noteGenerated(generatedID, on: cardID, note: $0) }))
                    .disabled(isComparing)
            }

            if round != nil || !earlier.isEmpty || AnalysisLearning.shared.suggestion != nil {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        AnalysisRuleSuggestion()
                        if let round { RoundDetails(round: round, cardID: cardID) }
                        if !earlier.isEmpty { EarlierRounds(rounds: earlier) { controller.forgetRounds(on: cardID) } }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(height: round == nil ? 90 : 250)
                .scrollBounceBehavior(.basedOnSize)
            }
            if hasNewNote {
                Label("Compare Again to include what you wrote.", systemImage: "info.circle")
                    .font(.callout).foregroundStyle(.secondary)
            } else if isOutdated {
                Label("The prompt has changed since this comparison. Compare Again keeps your changes; Apply Fix replaces them (the old version stays in the Timeline).",
                      systemImage: "info.circle")
                    .font(.callout).foregroundStyle(.secondary)
            }
            if let errorText {
                Label(errorText, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange).font(.callout)
            }

            HStack {
                if controller.image == nil {
                    Text("Comparing needs an original image (this session started from text).")
                        .font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                Button("Close") { dismiss() }.keyboardShortcut(.cancelAction)
                if let round {
                    if hasNewNote {
                        applyButton(round).buttonStyle(.glass)
                        compareAgainButton.buttonStyle(.glassProminent).keyboardShortcut(.defaultAction)
                    } else {
                        compareAgainButton.buttonStyle(.glass)
                        applyButton(round).buttonStyle(.glassProminent).keyboardShortcut(.defaultAction)
                    }
                } else {
                    Button {
                        runCompare()
                    } label: {
                        if isComparing { ProgressView().controlSize(.small) } else { Label("Compare & Improve", systemImage: "wand.and.stars") }
                    }
                    .buttonStyle(.glassProminent)
                    .disabled(isComparing || controller.image == nil || generated == nil)
                    .keyboardShortcut(.defaultAction)
                }
            }
        }
        .padding(24)
        .frame(width: 820)
        .onChange(of: generatedID) { errorText = nil }
    }

    private var compareAgainButton: some View {
        Button { runCompare() } label: {
            if isComparing { ProgressView().controlSize(.small) } else { Text("Compare Again") }
        }
        .disabled(isComparing || controller.image == nil)
    }

    private func applyButton(_ round: ImproveRound) -> some View {
        Button("Apply Fix") { controller.applyFix(round, to: cardID); dismiss() }
            .disabled(isComparing || card?.prompt == round.prompt)
            .help("Save the improved prompt as a new version (then make the image again)")
    }

    private func imageColumn(title: String, image: NSImage?) -> some View {
        VStack(spacing: 6) {
            Group {
                if let image { Image(nsImage: image).resizable().scaledToFit() }
                else { Rectangle().fill(.quaternary).overlay { Text("No image").foregroundStyle(.secondary) } }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipShape(.rect(cornerRadius: 12))
            Text(title).font(.caption).foregroundStyle(.secondary)
        }
    }

    private func runCompare() {
        guard let generated else { return }
        isComparing = true
        errorText = nil
        Task {
            defer { isComparing = false }
            do {
                try await controller.compare(generated, cardID: cardID, targets: targets.targets, settings: settings)
            } catch {
                let p = PresentedError(error)
                errorText = [p.title, p.suggestion].compactMap { $0 }.joined(separator: ". ")
            }
        }
    }
}

/// What a comparison found, what it changed, and the lesson it suggests.
struct RoundDetails: View {
    let round: ImproveRound
    let cardID: PromptResult.ID
    @Environment(AnalysisController.self) private var controller
    @Environment(TargetStore.self) private var targets

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let lesson = round.lesson, let state = round.lessonState, state != .skipped {
                LearnedSuggestionCard(
                    title: "Learned about \(round.generator)", text: lesson,
                    detail: state == .saved ? "Saved. Change or delete it in Settings → Targets." : "Save it to use it in every new prompt for \(round.generator).",
                    canSave: targets.targets.contains { $0.name == round.generator },
                    answer: state == .suggested ? { controller.answerLesson(round, on: cardID, save: $0, targets: targets) } : nil
                )
            }
            if !(round.better + round.unchanged + round.worse).isEmpty {
                VStack(alignment: .leading, spacing: 5) {
                    Text("Since last time").font(.headline)
                    list(round.better, "checkmark.circle.fill", .green, "Better")
                    list(round.unchanged, "equal.circle.fill", .orange, "Unchanged")
                    list(round.worse, "arrow.down.circle.fill", .red, "Worse")
                }
            }
            if !round.differences.isEmpty {
                VStack(alignment: .leading, spacing: 5) {
                    Text("What's different").font(.headline)
                    list(round.differences, "arrow.right.circle", .secondary, "Different")
                }
            }
            if !round.changes.isEmpty {
                VStack(alignment: .leading, spacing: 5) {
                    Text("What was changed").font(.headline)
                    list(round.changes, "pencil.circle", .secondary, "Changed")
                }
            }
            VStack(alignment: .leading, spacing: 5) {
                Text("Improved prompt").font(.headline)
                PromptText(text: round.prompt).frame(height: 120)
            }
        }
    }

    private func list(_ items: [String], _ symbol: String, _ color: Color, _ kind: String) -> some View {
        ForEach(Array(items.enumerated()), id: \.offset) { _, item in
            Label { Text(item) } icon: { Image(systemName: symbol).foregroundStyle(color).accessibilityLabel(kind) }
                .font(.callout)
                .help(kind)
        }
    }
}

/// The card's memory: what earlier rounds tried, sent along with the next comparison.
struct EarlierRounds: View {
    let rounds: [ImproveRound]
    var forget: () -> Void

    var body: some View {
        DisclosureGroup("Remembers \(rounds.count) earlier round\(rounds.count == 1 ? "" : "s")") {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(Array(rounds.enumerated()), id: \.element.id) { index, round in
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Round \(index + 1) · \(round.generator)").font(.callout.weight(.semibold))
                        ForEach(Array(round.changes.enumerated()), id: \.offset) { _, change in
                            Text("• " + change).font(.callout).foregroundStyle(.secondary)
                        }
                    }
                }
                Button("Forget These Rounds", role: .destructive, action: forget)
                    .buttonStyle(.glass)
                    .controlSize(.small)
                    .help("The next comparison starts over. Your prompts, images and saved lessons stay.")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 6)
        }
        .font(.callout)
    }
}

/// The user's own words about the result, with buttons for the usual suspects.
struct WhatsWrongField: View {
    @Binding var text: String
    @FocusState private var isFocused: Bool

    static let topics = ["Pose", "Body shape", "Face", "Hands", "Camera angle", "Light", "Colors", "Clothes", "Background"]

    /// Adds "Topic: " to what's written, on its own after a comma.
    static func adding(_ topic: String, to text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return topic + ": " }
        return trimmed + (trimmed.hasSuffix(",") || trimmed.hasSuffix(".") ? " " : ", ") + topic.lowercased() + ": "
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text("What's wrong?").font(.headline)
                Text("Optional, any language. These points are fixed first.").font(.callout).foregroundStyle(.secondary)
            }
            TextField("What's wrong?", text: $text, prompt: Text("Back isn't arched enough, body mass too slim…"), axis: .vertical)
                .labelsHidden()
                .textFieldStyle(.plain)
                .lineLimit(1...3)
                .focused($isFocused)
                .padding(10)
                .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 10))
            FlowLayout(spacing: 6) {
                ForEach(Self.topics, id: \.self) { topic in
                    Button(topic) {
                        text = Self.adding(topic, to: text)
                        isFocused = true
                    }
                    .buttonStyle(.glass)
                    .controlSize(.small)
                }
            }
        }
    }
}
