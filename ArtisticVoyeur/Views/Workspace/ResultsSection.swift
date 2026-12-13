import AppKit
import SwiftUI

/// The generated prompts of one kind (image or video), one card per target.
struct ResultsSection: View {
    var kind: AnalysisController.CardKind = .image
    var emptyHint: String?
    /// The mod buttons (Help me make a mod…) in the header row, under the Quick Mods.
    var showsModActions = false
    @Environment(AnalysisController.self) private var controller
    @Environment(ModStore.self) private var mods
    @Environment(TargetStore.self) private var targets
    @Environment(SettingsStore.self) private var settings

    @State private var showingDraft = false
    @State private var showingProfile = false

    private let columns = [GridItem(.adaptive(minimum: 380), spacing: 20, alignment: .top)]

    private var cards: [PromptResult] { controller.cards(kind, in: targets.targets) }

    /// Placeholders only for the targets of this kind that are being written.
    private var pendingNames: [String] {
        controller.pendingTargetNames.filter { name in
            (targets.targets.first { $0.name == name }?.isVideo ?? false) == (kind == .video)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) { content }
            .frame(maxWidth: .infinity, alignment: .leading)
            .sheet(isPresented: $showingProfile) { ProfileAddSheet() }
            .sheet(isPresented: $showingDraft) {
                ModDraftSheet { added in
                    if let tab = mods.selectedTabID { mods.add(added.id, to: tab) }
                    // Drafted from the Video tab: a video mod.
                    if kind == .video, let i = mods.index(of: added.id), mods.mods[i].kind == .image { mods.mods[i].kind = .video }
                }
            }
    }

    @ViewBuilder
    private var content: some View {
        if controller.isAnalyzing, !pendingNames.isEmpty {
            VStack(alignment: .leading, spacing: 16) {
                header
                LazyVGrid(columns: columns, spacing: 20) {
                    ForEach(pendingNames, id: \.self) { name in
                        PlaceholderCard(targetName: name)
                    }
                }
            }
        } else if !cards.isEmpty {
            VStack(alignment: .leading, spacing: 16) {
                header
                LazyVGrid(columns: columns, spacing: 20) {
                    ForEach(cards) { card in
                        ResultCardView(result: binding(for: card))
                    }
                }
            }
        } else {
            if showsModActions { modActions(wraps: true) }
            HStack(spacing: 12) {
                Image(systemName: kind == .video ? "film" : "text.bubble")
                    .font(.title2)
                    .foregroundStyle(.tertiary)
                Text(emptyHint ?? (kind == .video
                     ? "Your video prompts will appear here."
                     : "Your prompts will appear here after you analyze the image."))
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(.vertical, 28)
        }
    }

    /// A live binding to one card (looked up by id, so filtering never binds to the wrong card).
    private func binding(for card: PromptResult) -> Binding<PromptResult> {
        Binding {
            controller.results.first { $0.id == card.id } ?? card
        } set: { new in
            if let i = controller.results.firstIndex(where: { $0.id == card.id }) { controller.results[i] = new }
        }
    }

    private func modActions(wraps: Bool) -> some View {
        ModActionButtons(showingDraft: $showingDraft, showingProfile: $showingProfile, wraps: wraps)
    }

    @ViewBuilder
    private var header: some View {
        if showsModActions {
            // All on one line when it fits, otherwise the mod buttons on a line of their own above.
            ViewThatFits(in: .horizontal) {
                titleRow(withActions: true)
                VStack(alignment: .leading, spacing: 14) {
                    modActions(wraps: true)
                    titleRow(withActions: false)
                }
            }
        } else {
            titleRow(withActions: false)
        }
    }

    private func titleRow(withActions: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(kind == .video ? "Video Prompts" : "Prompts")
                .font(.title2.weight(.semibold))
            if let via = viaText, !controller.isAnalyzing {
                Text(via)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 10)
            if withActions { modActions(wraps: false) }
            if !cards.isEmpty {
                TranslateMenu(title: "Translate all to…", note: "Most image generators work best with English prompts.") { language in
                    controller.translatePrompts(Set(cards.map(\.id)), to: language, targets: targets.targets, settings: settings)
                }
                .disabled(controller.isBusy)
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
        cards.map { result in
            var block = "## \(result.targetName)\n\(result.prompt)"
            if let negative = result.negativePrompt { block += "\n\nNegative prompt: \(negative)" }
            return block
        }.joined(separator: "\n\n")
    }
}

struct ResultCardView: View {
    @Binding var result: PromptResult
    @Environment(AnalysisController.self) private var controller
    @Environment(ModStore.self) private var mods
    @Environment(TargetStore.self) private var targets
    @Environment(SettingsStore.self) private var settings

    private enum Field { case prompt, negative }
    @State private var showingMakeMod = false
    @State private var showingCamera = false
    @State private var showingVariations = false
    @State private var showingCharacters = false
    @State private var showingMidjourney = false
    @State private var showingAddAction = false
    @Environment(CharacterStore.self) private var characters
    @Environment(\.openSettings) private var openSettings
    @State private var isAddingResult = false
    @State private var comparing: GeneratedImage.ID?
    @State private var isResultDropTarget = false
    @AppStorage("promptViewMode") private var viewMode: PromptViewMode = .text
    @FocusState private var focus: Field?
    @State private var promptSelection: TextSelection?
    /// The last non-empty selection in the prompt (kept when the field loses focus to the button).
    @State private var selectedPhrase: String?
    @State private var editingVariable: PromptVariable?

    @ViewBuilder private var promptBody: some View {
        switch viewMode {
        case .text:
            TextField("Prompt", text: $result.prompt, selection: $promptSelection, axis: .vertical)
                .textFieldStyle(.plain)
                .font(.body)
                .lineSpacing(3)
                .lineLimit(4...24)
                .focused($focus, equals: .prompt)
                .padding(12)
                .background(.background.opacity(0.55), in: .rect(cornerRadius: 12))
                .overlay(alignment: .bottomTrailing) {
                    if let phrase = selectedPhrase {
                        Button {
                            editingVariable = PromptVariable(name: "", options: [], current: phrase)
                        } label: {
                            Label("Make Variable", systemImage: "curlybraces")
                                .font(.callout.weight(.medium))
                        }
                        .buttonStyle(.glass)
                        .controlSize(.small)
                        .padding(8)
                        .help("Turn “\(phrase)” into a variable you can swap or randomize")
                        .transition(.opacity.combined(with: .scale(scale: 0.9)))
                    }
                }
                .onChange(of: promptSelection) { _, selection in
                    guard focus == .prompt else { return }
                    withAnimation(.snappy(duration: 0.2)) { selectedPhrase = Self.phrase(in: result.prompt, selection: selection) }
                }
                .onChange(of: result.prompt) { _, prompt in
                    if let phrase = selectedPhrase, !prompt.contains(phrase) { selectedPhrase = nil }
                }
        case .organized, .highlight:
            Group {
                if let organized = result.currentOrganization {
                    if viewMode == .organized {
                        OrganizedSectionsView(cardID: result.id, organized: organized)
                    } else {
                        HighlightedPromptView(organized: organized)
                    }
                } else {
                    OrganizeStatusView(card: result)
                }
            }
            // One quiet AI call per prompt text, only when this view is shown.
            .task(id: result.prompt) {
                try? await Task.sleep(for: .milliseconds(300))
                guard !Task.isCancelled else { return }
                controller.organize(result.id, settings: settings)
            }
        }
    }

    /// The selected text, if it's a sensible phrase to turn into a variable.
    static func phrase(in prompt: String, selection: TextSelection?) -> String? {
        guard let selection, case .selection(let range) = selection.indices,
              range.lowerBound >= prompt.startIndex, range.upperBound <= prompt.endIndex else { return nil }
        let text = String(prompt[range]).trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
        return (2...160).contains(text.count) ? text : nil
    }

    private var isApplying: Bool { controller.applyingMod?.cardIDs.contains(result.id) ?? false }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 8) {
                if isVideoCard {
                    Image(systemName: "film")
                        .foregroundStyle(.secondary)
                        .help("Video prompt")
                }
                Text(result.targetName)
                    .font(.headline)
                    .lineLimit(1)
                Spacer(minLength: 8)
                PromptViewModePicker(mode: $viewMode)
                ImageActionsMenu(card: result) { isAddingResult = true }
                    .disabled(controller.isBusy)
                TranslateMenu(title: "Translate this prompt to…", iconOnly: true,
                              note: "Most image generators work best with English prompts.") { language in
                    controller.translatePrompts([result.id], to: language, targets: targets.targets, settings: settings)
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .disabled(controller.isBusy)
                modsMenu
                CopyButton(label: "Copy", text: result.prompt)
                    .contextMenu {
                        Button("Copy as /imagine…") { showingMidjourney = true }
                    }
            }

            if !result.appliedMods.isEmpty {
                ModTags(names: result.appliedMods)
            }

            if result.hasFaceLock {
                FaceLockTag(name: result.characterName, seed: result.characterSeed)
            }

            promptBody

            if let variables = result.variables, !variables.isEmpty {
                VariablesBar(card: result, variables: variables) { editingVariable = $0 }
            }

            ResultImagesStrip(card: result) { comparing = $0 }

            if result.negativePrompt != nil {
                HStack(alignment: .firstTextBaseline) {
                    Text("Negative prompt")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Menu {
                        Section("Add from library") {
                            ForEach(NegativeStore.shared.presets) { preset in
                                Button(preset.name) { controller.addNegatives(preset, to: result.id) }
                            }
                        }
                        Button("Edit Library…") {
                            UserDefaults.standard.set(SettingsTab.negatives.rawValue, forKey: SettingsTab.storageKey)
                            openSettings()
                        }
                    } label: {
                        Image(systemName: "text.badge.minus")
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .help("Add saved negative terms")
                    CopyButton(label: "Copy", text: result.negativePrompt ?? "")
                }
                TextField("Negative prompt", text: negativeBinding, axis: .vertical)
                    .textFieldStyle(.plain)
                    .font(.callout)
                    .lineLimit(2...10)
                    .focused($focus, equals: .negative)
                    .padding(10)
                    .background(.background.opacity(0.55), in: .rect(cornerRadius: 10))
            }

            // Footer: rating and history on one row, details below, so nothing gets squeezed.
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    PromptRatingBar(rating: $result.rating)
                        .fixedSize()
                    OutcomePicker(outcome: $result.outcome)
                    if let earlier = result.earlierRating {
                        Text("v\(earlier.version): \(earlier.rating)/10")
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.tertiary)
                            .help("This version isn't rated yet. v\(earlier.version) got \(earlier.rating)/10.")
                    }
                    Spacer(minLength: 8)
                    if hasHistory {
                        historyControls
                            .fixedSize()
                    }
                }
                HStack(spacing: 6) {
                    if let limit = wordLimit, wordCount > limit {
                        Button {
                            controller.shorten(result.id, targets: targets.targets, settings: settings)
                        } label: {
                            Label("\(wordCount)/\(limit) words · Shorten", systemImage: "exclamationmark.triangle.fill")
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(.orange)
                        .disabled(controller.isBusy)
                        .help("\(result.targetName) reads about \(limit) words; the rest may be ignored. Click to shorten (keeps the old version).")
                    } else {
                        Text("\(wordCount) words")
                    }
                    if let cause = result.hasUncommittedEdit ? "Edited" : result.currentCause {
                        Text("·")
                        Text(cause).truncationMode(.tail)
                    }
                }
                .font(.caption)
                .foregroundStyle(.tertiary)
                .lineLimit(1)
            }
        }
        .padding(18)
        .background(.regularMaterial, in: .rect(cornerRadius: 22))
        .overlay {
            RoundedRectangle(cornerRadius: 22)
                .strokeBorder(.separator.opacity(0.6), lineWidth: 0.5)
        }
        .overlay {
            if isApplying, let name = controller.applyingMod?.name {
                ApplyingOverlay(modName: name, provider: controller.workingWith)
            }
        }
        .disabled(isApplying)
        .sheet(isPresented: $showingMakeMod) { ModFromPromptSheet(prompt: result.prompt) }
        .sheet(item: $editingVariable) { variable in
            VariableEditorSheet(variable: variable, prompt: result.prompt) { saved in
                controller.addVariable(saved, to: result.id)
                selectedPhrase = nil
            }
        }
        .sheet(isPresented: $showingCamera) { CameraSheet(cardID: result.id) }
        .sheet(isPresented: $showingVariations) { VariationsSheet(cardID: result.id) }
        .sheet(isPresented: $showingAddAction) { AddActionSheet(cardID: result.id) }
        .sheet(isPresented: $showingMidjourney) {
            MidjourneySheet(prompt: result.prompt, negative: result.negativePrompt,
                            aspect: controller.image.map { $0.aspectRatio.description })
        }
        .sheet(isPresented: $showingCharacters) { CharactersSheet(cardIDs: [result.id]) }
        .sheet(item: Binding(get: { comparing.map(CompareItem.init) }, set: { comparing = $0?.id })) { item in
            CompareSheet(cardID: result.id, generatedID: item.id)
        }
        .fileImporter(isPresented: $isAddingResult, allowedContentTypes: [.image]) { picked in
            if case .success(let url) = picked { controller.addResultImage(.file(url), to: result.id) }
        }
        // Drop an image you made (e.g. on grok.com) on the card to compare it with the original.
        .onDrop(of: ImageImporter.dropTypes, isTargeted: $isResultDropTarget) { providers in
            Task {
                if let source = await ImageImporter.source(from: providers) { controller.addResultImage(source, to: result.id) }
            }
            return true
        }
        .overlay {
            if isResultDropTarget {
                RoundedRectangle(cornerRadius: 22).strokeBorder(Color.accentColor, lineWidth: 2.5)
                    .overlay { Label("Drop a result to compare", systemImage: "photo.badge.arrow.down").font(.headline).padding(10).glassEffect(.regular, in: .capsule) }
                    .allowsHitTesting(false)
            }
        }
        .onChange(of: controller.lastGenerated?.image) { _, new in
            if let new, controller.lastGenerated?.card == result.id { comparing = new }
        }
        .onChange(of: focus) { old, new in
            if old != nil, new == nil { result.commitManualEdit() }
        }
        .animation(.smooth(duration: 0.25), value: isApplying)
    }

    /// Only shown once a prompt has changed at least once.
    private var hasHistory: Bool {
        result.versions.count > 1 || result.hasUncommittedEdit
    }

    private var versionCount: Int {
        result.versions.count + (result.hasUncommittedEdit ? 1 : 0)
    }

    /// A labelled "History" pill (opens the timeline) with back/forward steps beside it.
    private var historyControls: some View {
        GlassEffectContainer(spacing: 4) {
            HStack(spacing: 4) {
                Button {
                    withAnimation(.snappy) { result.undo() }
                } label: {
                    Image(systemName: "chevron.backward")
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: .circle)
                .disabled(!(result.canUndo || (result.hasUncommittedEdit && !result.versions.isEmpty)))
                .help("Go back to the previous version")

                Button {
                    controller.showTimeline(for: result.id)
                } label: {
                    Label {
                        Text(result.hasUncommittedEdit
                             ? "History · \(versionCount)"
                             : "History · v\(result.versionIndex + 1)/\(result.versions.count)")
                            .monospacedDigit()
                            .lineLimit(1)
                            .fixedSize()
                    } icon: {
                        Image(systemName: "clock.arrow.circlepath")
                    }
                    .font(.caption.weight(.medium))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: .capsule)
                .help("Show every version of this prompt")

                Button {
                    withAnimation(.snappy) { result.redo() }
                } label: {
                    Image(systemName: "chevron.forward")
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: .circle)
                .disabled(!result.canRedo)
                .help("Go forward to the next version")
            }
        }
        .font(.caption.weight(.semibold))
    }

    private var modsMenu: some View {
        Menu {
            Button("Add Action…") { showingAddAction = true }
            if !isVideoCard, controller.references.contains(where: { !$0.aspects.isEmpty }) {
                Button("Apply References") {
                    controller.applyReferences(to: [result.id], targets: targets.targets, settings: settings)
                }
            }
            Button("Change Camera…") { showingCamera = true }
            Button("Variations…") { showingVariations = true }
            if !isVideoCard {
                Button("Make Video Prompt…") { controller.startVideo(from: result.id) }
            }
            Button("Copy as Midjourney /imagine…") { showingMidjourney = true }
            Menu("Insert Character") {
                ForEach(characters.characters) { character in
                    Button(character.name) {
                        controller.insertCharacter(character, into: [result.id], targets: targets.targets, settings: settings)
                    }
                }
                if !characters.characters.isEmpty { Divider() }
                Button("Manage Characters…") { showingCharacters = true }
            }
            Button("Make Mod from This Prompt…") { showingMakeMod = true }
            if let variables = result.variables, !variables.isEmpty {
                Button("Copy as Template with [Slots]") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(PromptVariable.template(result.prompt, variables: variables), forType: .string)
                }
            }
            Divider()
            if !mods.stack.isEmpty {
                Button("Apply Stack (\(mods.stackedMods.map(\.name).joined(separator: " → ")))") {
                    controller.applyStackAsking(mods.stackedMods, to: [result.id], targets: targets.targets, settings: settings)
                }
                Divider()
            }
            let kind: AnalysisController.CardKind = isVideoCard ? .video : .image
            let fitting = mods.mods.filter { $0.kind.fits(kind) }
            let favorites = fitting.filter { $0.rating >= 4 }
                .sorted { $0.rating == $1.rating ? $0.name < $1.name : $0.rating > $1.rating }
            if !favorites.isEmpty {
                Section("Favorites") {
                    ForEach(favorites) { mod in modButton(mod) }
                }
            }
            Section("Apply to this prompt only") {
                ForEach(fitting.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }) { mod in
                    modButton(mod)
                }
            }
        } label: {
            Image(systemName: "wand.and.stars")
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .disabled(controller.isBusy)
        .help("Mods, camera and variations for this prompt")
    }

    private func modButton(_ mod: QuickMod) -> some View {
        Button {
            mods.recordUse(mod.id)
            controller.applyAsking(mod, to: [result.id], targets: targets.targets, settings: settings)
        } label: {
            Label {
                Text(mod.rating > 0 ? "\(mod.name)  " + String(repeating: "★", count: mod.rating) : mod.name)
            } icon: { ModIcon(mod: mod) }
        }
    }

    private var negativeBinding: Binding<String> {
        Binding(get: { result.negativePrompt ?? "" }, set: { result.negativePrompt = $0 })
    }

    private var isVideoCard: Bool {
        targets.targets.first { $0.name == result.targetName }?.isVideo ?? false
    }

    private var wordLimit: Int? {
        targets.targets.first { $0.name == result.targetName }?.effectiveWordLimit
    }

    private var wordCount: Int {
        result.prompt.split(whereSeparator: \.isWhitespace).count
    }
}

/// Chips for a card's variables: pick an option, edit, remove, or randomize them all.
private struct VariablesBar: View {
    let card: PromptResult
    let variables: [PromptVariable]
    let edit: (PromptVariable) -> Void
    @Environment(AnalysisController.self) private var controller

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            FlowLayout(spacing: 6) {
                ForEach(variables) { variable in chip(variable) }
            }
            Spacer(minLength: 0)
            if variables.contains(where: { !$0.isMissing(in: card.prompt) && $0.options.count > 1 }) {
                Button {
                    controller.randomizeVariables(on: card.id)
                } label: {
                    Label("Randomize", systemImage: "shuffle")
                }
                .buttonStyle(.glass)
                .controlSize(.small)
                .help("Pick another option for every variable")
            }
        }
    }

    private func chip(_ variable: PromptVariable) -> some View {
        let now = variable.present(in: card.prompt)
        return Menu {
            Section(variable.name) {
                ForEach(variable.options, id: \.self) { option in
                    Button {
                        controller.setVariable(variable.id, to: option, on: card.id)
                    } label: {
                        if option == now { Label(option, systemImage: "checkmark") } else { Text(option) }
                    }
                    .disabled(now == nil)
                }
            }
            Divider()
            Button("Edit Variable…") { edit(variable) }
            Button("Remove Variable", role: .destructive) { controller.removeVariable(variable.id, from: card.id) }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "curlybraces").imageScale(.small)
                Text(variable.name).fontWeight(.semibold)
                Text(now ?? "not in prompt").foregroundStyle(.secondary).lineLimit(1)
            }
            .font(.caption)
        }
        .menuStyle(.button)
        .buttonStyle(.glass)
        .controlSize(.small)
        .fixedSize()
        .opacity(now == nil ? 0.5 : 1)
        .help(now == nil ? "This phrase was edited out of the prompt. Edit the variable or remove it." : "Swap “\(variable.name)” for another option")
    }
}

/// Names a variable and lists its options; the AI can suggest some.
private struct VariableEditorSheet: View {
    @State var variable: PromptVariable
    let prompt: String
    let save: (PromptVariable) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(AnalysisController.self) private var controller
    @Environment(SettingsStore.self) private var settings
    @State private var optionsText = ""
    @State private var isSuggesting = false
    @State private var suggestError: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(variable.name.isEmpty ? "Make Variable" : "Edit Variable").font(.title2.bold())
                Text("“\(variable.current)” becomes a slot you can swap or randomize. Copies always use the plain chosen text.")
                    .font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Form {
                TextField("Name", text: $variable.name, prompt: Text("e.g. hair color"))
                Section {
                    TextEditor(text: $optionsText)
                        .font(.body)
                        .frame(minHeight: 120)
                        .scrollContentBackground(.hidden)
                } header: {
                    Text("Options, one per line")
                } footer: {
                    Text("The current phrase is always kept as an option.").foregroundStyle(.secondary)
                }
            }
            .formStyle(.grouped)
            .scrollDisabled(true)

            if let suggestError {
                Label(suggestError, systemImage: "exclamationmark.triangle").font(.callout).foregroundStyle(.orange)
            }

            HStack {
                Button {
                    suggest()
                } label: {
                    if isSuggesting {
                        ProgressView().controlSize(.small)
                    } else {
                        Label("Suggest with AI", systemImage: "sparkles")
                    }
                }
                .buttonStyle(.glass)
                .disabled(isSuggesting)
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Save") {
                    var saved = variable
                    saved.name = saved.name.trimmingCharacters(in: .whitespacesAndNewlines)
                    if saved.name.isEmpty { saved.name = "variable" }
                    saved.options = options
                    save(saved)
                    dismiss()
                }
                .buttonStyle(.glassProminent)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 460)
        .onAppear { optionsText = variable.options.filter { $0 != variable.current }.joined(separator: "\n") }
    }

    private var options: [String] {
        var seen: Set<String> = [variable.current]
        var list = [variable.current]
        for line in optionsText.split(whereSeparator: \.isNewline) {
            let option = line.trimmingCharacters(in: .whitespaces)
            if !option.isEmpty, seen.insert(option).inserted { list.append(option) }
        }
        return list
    }

    private func suggest() {
        isSuggesting = true
        suggestError = nil
        Task {
            defer { isSuggesting = false }
            do {
                let answer = try await controller.suggestVariableOptions(phrase: variable.current, prompt: prompt, settings: settings)
                if variable.name.trimmingCharacters(in: .whitespaces).isEmpty { variable.name = answer.name }
                let existing = Set(options)
                let extra = answer.options.filter { !existing.contains($0) }
                optionsText = (optionsText.isEmpty ? [] : [optionsText]).joined() + (optionsText.isEmpty ? "" : "\n") + extra.joined(separator: "\n")
            } catch {
                suggestError = error.localizedDescription
            }
        }
    }
}

/// Small tags naming the mods baked into a prompt.
private struct ModTags: View {
    let names: [String]
    @Environment(ModStore.self) private var mods

    var body: some View {
        FlowLayout(spacing: 6) {
            ForEach(Array(names.enumerated()), id: \.offset) { _, name in
                let mod = mods.mods.first { $0.name == name }
                HStack(spacing: 4) {
                    if let mod { ModIcon(mod: mod) }
                    Text(name)
                }
                .font(.caption.weight(.medium))
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background((mod?.color ?? .secondary).opacity(0.18), in: .capsule)
                .foregroundStyle(mod?.color ?? .secondary)
            }
        }
    }
}

/// "Face locked: Mira · Seed 123456": the card carries a character's locked face sentence.
private struct FaceLockTag: View {
    let name: String?
    let seed: UInt32?

    var body: some View {
        HStack(spacing: 8) {
            Label(name.map { "Face locked: \($0)" } ?? "Face locked", systemImage: "lock.fill")
                .help("This character's face sentence is kept word for word through mods, chat and other changes.")
            if let seed {
                Text("·").foregroundStyle(.tertiary)
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(String(seed), forType: .string)
                } label: {
                    Label("Seed \(String(seed))", systemImage: "doc.on.doc")
                }
                .buttonStyle(.borderless)
                .help("Copy the seed, for the seed field in your generator")
            }
        }
        .font(.caption.weight(.medium))
        .foregroundStyle(.teal)
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(Color.teal.opacity(0.14), in: .capsule)
    }
}

/// Shown over a card while a mod rewrites it.
private struct ApplyingOverlay: View {
    let modName: String
    let provider: AIProviderKind?

    var body: some View {
        RoundedRectangle(cornerRadius: 22)
            .fill(.ultraThinMaterial)
            .overlay {
                VStack(spacing: 10) {
                    ProgressView()
                        .controlSize(.small)
                    Text("Applying \(modName)…")
                        .font(.headline)
                    if let provider {
                        Text("with \(provider.displayName)")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .transition(.opacity)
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

/// Rate a prompt 1–10 with small dots. Clicking the current score clears it.
/// Three small marks for how the prompt did in the generator: Works, Weak, Refused.
struct OutcomePicker: View {
    @Binding var outcome: PromptOutcome?

    var body: some View {
        HStack(spacing: 2) {
            ForEach(PromptOutcome.allCases, id: \.self) { item in
                let isOn = outcome == item
                Button {
                    withAnimation(.snappy(duration: 0.2)) { outcome = isOn ? nil : item }
                } label: {
                    Image(systemName: item.symbol)
                        .font(.callout)
                        .foregroundStyle(isOn ? AnyShapeStyle(color(item)) : AnyShapeStyle(.tertiary))
                        .frame(width: 22, height: 20)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .help(item.help + (isOn ? " (click to clear)" : ""))
                .accessibilityLabel(item.title)
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 2)
        .glassEffect(.regular, in: .capsule)
        .fixedSize()
    }

    private func color(_ item: PromptOutcome) -> Color {
        switch item {
        case .works: .green
        case .weak: .yellow
        case .refused: .red
        }
    }
}

struct PromptRatingBar: View {
    @Binding var rating: Int?
    @State private var hovered: Int?

    var body: some View {
        HStack(spacing: 3) {
            ForEach(1...10, id: \.self) { value in
                let shown = hovered ?? rating ?? 0
                Circle()
                    .fill(value <= shown ? color(for: shown) : Color.secondary.opacity(0.25))
                    .frame(width: 8, height: 8)
                    .contentShape(.rect.inset(by: -3))
                    .onTapGesture { rating = rating == value ? nil : value }
                    .onHover { inside in hovered = inside ? value : (hovered == value ? nil : hovered) }
            }
            Text(rating.map { "\($0)/10" } ?? "Rate")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 34, alignment: .leading)
        }
        .help("Rate this version of the prompt 1–10. Each version keeps its own rating; ratings teach Surprise Me your taste.")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(rating.map { "Rated \($0) of 10" } ?? "Not rated")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: rating = min((rating ?? 0) + 1, 10)
            case .decrement: rating = (rating ?? 1) <= 1 ? nil : (rating ?? 1) - 1
            @unknown default: break
            }
        }
    }

    private func color(for value: Int) -> Color {
        value >= 8 ? .green : value >= 5 ? .accentColor : .orange
    }
}

private struct CompareItem: Identifiable { let id: GeneratedImage.ID }
