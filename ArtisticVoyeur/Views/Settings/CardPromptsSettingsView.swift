import SwiftUI

/// Builds the exact card instructions for the current card, for previews.
@MainActor
enum CardPromptPreview {
    static func locked(_ kind: PromptBuilder.CardPromptKind, controller: AnalysisController, traits: TraitStore, settings: SettingsStore) -> String {
        switch kind {
        case .generate: PromptBuilder.cardGenerateLocked(card: controller.card, appearance: controller.appearanceText,
                                                         language: settings.cardLanguage, translateTags: settings.translateTags)
        case .regenerate: PromptBuilder.cardRegenerateLocked(field: .bio, card: controller.card, appearance: controller.appearanceText,
                                                             language: settings.cardLanguage)
        case .scan: PromptBuilder.cardScanLocked(traits: traits.traits)
        case .extract: PromptBuilder.cardExtractLocked(existing: controller.card.customTraits)
        }
    }

    static func full(_ kind: PromptBuilder.CardPromptKind, controller: AnalysisController, traits: TraitStore, settings: SettingsStore) -> String {
        let guidance = settings.cardPrompt(kind)
        switch kind {
        case .generate:
            return PromptBuilder.cardGenerateInstructions(card: controller.card, appearance: controller.appearanceText, guidance: guidance,
                                                          language: settings.cardLanguage, translateTags: settings.translateTags)
        case .regenerate:
            return PromptBuilder.cardRegenerateInstructions(field: .bio, card: controller.card, appearance: controller.appearanceText, guidance: guidance,
                                                            language: settings.cardLanguage)
        case .scan:
            return PromptBuilder.cardTraitScanInstructions(traits: traits.traits, guidance: guidance)
        case .extract:
            return PromptBuilder.cardTraitExtractInstructions(existing: controller.card.customTraits, guidance: guidance)
        }
    }
}

/// Settings → Card Prompts: edit the instructions each character card action sends.
struct CardPromptsSettingsView: View {
    @Environment(SettingsStore.self) private var settings
    @Environment(AnalysisController.self) private var controller
    @Environment(TraitStore.self) private var traits
    @AppStorage("cardPromptKind") private var kindRaw = PromptBuilder.CardPromptKind.generate.rawValue
    @State private var showPreview = false

    private var kind: PromptBuilder.CardPromptKind { .init(rawValue: kindRaw) ?? .generate }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Picker("Prompt", selection: $kindRaw) {
                    ForEach(PromptBuilder.CardPromptKind.allCases) { kind in
                        Text(kind.title).tag(kind.rawValue)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()

                VStack(alignment: .leading, spacing: 4) {
                    Text("\(kind.title) instructions").font(.headline)
                    Text(kind.explanation).foregroundStyle(.secondary)
                }

                TextEditor(text: Binding(
                    get: { settings.cardPrompt(kind) },
                    set: { settings.setCardPrompt($0, for: kind) }
                ))
                .font(.system(.body, design: .monospaced))
                .scrollContentBackground(.hidden)
                .padding(10)
                .frame(minHeight: 220)
                .background(.background, in: .rect(cornerRadius: 10))
                .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(.separator, lineWidth: 0.5) }

                HStack {
                    if settings.isCardPromptCustomized(kind) {
                        Label("Edited", systemImage: "pencil")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Restore Default") { settings.restoreCardPrompt(kind) }
                        .buttonStyle(.glass)
                        .disabled(!settings.isCardPromptCustomized(kind))
                }

                VStack(alignment: .leading, spacing: 8) {
                    Label("Added automatically (locked)", systemImage: "lock.fill")
                        .font(.headline)
                    Text("Always appended: your traits, hints and the image description, the JSON reply format the app needs, and two fixed rules: characters must be adults, and real people are never identified from a photo.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    PromptText(text: CardPromptPreview.locked(kind, controller: controller, traits: traits, settings: settings))
                        .foregroundStyle(.secondary)
                        .frame(maxHeight: 220)
                }

                DisclosureGroup("Preview full prompt", isExpanded: $showPreview) {
                    let text = CardPromptPreview.full(kind, controller: controller, traits: traits, settings: settings)
                    VStack(alignment: .trailing, spacing: 8) {
                        PromptText(text: text).frame(height: 300)
                        CopyButton(label: "Copy", text: text)
                    }
                    .padding(.top, 8)
                }
                .font(.headline)
            }
            .padding(20)
        }
    }
}

/// "View Prompt" from the Character Card tab: the exact text for the current card.
struct CardPromptSheet: View {
    @Environment(SettingsStore.self) private var settings
    @Environment(AnalysisController.self) private var controller
    @Environment(TraitStore.self) private var traits
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openSettings) private var openSettings
    @AppStorage(SettingsTab.storageKey) private var settingsTab: SettingsTab = .providers
    @AppStorage("cardPromptKind") private var kindRaw = PromptBuilder.CardPromptKind.generate.rawValue

    var body: some View {
        let kind = PromptBuilder.CardPromptKind(rawValue: kindRaw) ?? .generate
        let text = CardPromptPreview.full(kind, controller: controller, traits: traits, settings: settings)

        VStack(alignment: .leading, spacing: 14) {
            Text("Character card prompts").font(.title2.weight(.semibold))
            Picker("Prompt", selection: $kindRaw) {
                ForEach(PromptBuilder.CardPromptKind.allCases) { kind in
                    Text(kind.title).tag(kind.rawValue)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            Text("The exact text sent to \(settings.activeProvider.displayName) with your image, for the current card.")
                .foregroundStyle(.secondary)
            PromptText(text: text)
            HStack {
                Button("Edit in Settings…") {
                    settingsTab = .cardPrompts
                    dismiss()
                    openSettings()
                }
                .buttonStyle(.glass)
                Spacer()
                CopyButton(label: "Copy", text: text)
                Button("Done") { dismiss() }
                    .buttonStyle(.glassProminent)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 700, height: 620)
    }
}
