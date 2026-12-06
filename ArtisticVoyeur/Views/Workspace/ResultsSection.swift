import AppKit
import SwiftUI

/// The generated prompts, one card per target, with the Quick Mods bar.
struct ResultsSection: View {
    @Environment(AnalysisController.self) private var controller
    @Environment(TargetStore.self) private var targets
    @Environment(SettingsStore.self) private var settings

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
                QuickModsBar()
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
                TranslateMenu(title: "Translate all to…", note: "Most image generators work best with English prompts.") { language in
                    controller.translatePrompts(to: language, targets: targets.targets, settings: settings)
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
        controller.results.map { result in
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
    @State private var showingAnimate = false
    @Environment(CharacterStore.self) private var characters
    @Environment(\.openSettings) private var openSettings
    @State private var isAddingResult = false
    @State private var comparing: GeneratedImage.ID?
    @State private var isResultDropTarget = false
    @AppStorage("promptViewMode") private var viewMode: PromptViewMode = .text
    @FocusState private var focus: Field?

    @ViewBuilder private var promptBody: some View {
        switch viewMode {
        case .text:
            TextField("Prompt", text: $result.prompt, axis: .vertical)
                .textFieldStyle(.plain)
                .font(.body)
                .lineSpacing(3)
                .lineLimit(4...24)
                .focused($focus, equals: .prompt)
                .padding(12)
                .background(.background.opacity(0.55), in: .rect(cornerRadius: 12))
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

            promptBody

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
        .sheet(isPresented: $showingCamera) { CameraSheet(cardID: result.id) }
        .sheet(isPresented: $showingVariations) { VariationsSheet(cardID: result.id) }
        .sheet(isPresented: $showingAnimate) { AnimateSheet(cardID: result.id) }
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
            Button("Change Camera…") { showingCamera = true }
            Button("Variations…") { showingVariations = true }
            if !isVideoCard {
                Button("Animate This…") { showingAnimate = true }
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
            Divider()
            if !mods.stack.isEmpty {
                Button("Apply Stack (\(mods.stackedMods.map(\.name).joined(separator: " → ")))") {
                    controller.applyStackAsking(mods.stackedMods, to: [result.id], targets: targets.targets, settings: settings)
                }
                Divider()
            }
            let favorites = mods.mods.filter { $0.rating >= 4 }
                .sorted { $0.rating == $1.rating ? $0.name < $1.name : $0.rating > $1.rating }
            if !favorites.isEmpty {
                Section("Favorites") {
                    ForEach(favorites) { mod in modButton(mod) }
                }
            }
            Section("Apply to this prompt only") {
                ForEach(mods.mods.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }) { mod in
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
        .help("Rate this prompt 1–10. Ratings teach Surprise Me your taste.")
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
