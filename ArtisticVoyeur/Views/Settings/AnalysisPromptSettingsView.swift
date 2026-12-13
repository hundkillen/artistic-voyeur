import SwiftUI

/// Edit the guidance part of the analysis prompt; the technical parts stay locked.
struct AnalysisPromptSettingsView: View {
    @Environment(SettingsStore.self) private var settings
    @Environment(TargetStore.self) private var targets
    @Environment(AnalysisController.self) private var controller
    @State private var showPreview = false
    @AppStorage("dismissedGuidanceV2") private var dismissedNewDefault = false

    var body: some View {
        @Bindable var settings = settings

        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Analysis instructions")
                        .font(.headline)
                    Text("What the AI should look for and how detailed to be. Sent at the start of every analysis.")
                        .foregroundStyle(.secondary)
                }

                if settings.isGuidanceCustomized && !dismissedNewDefault {
                    HStack(alignment: .top, spacing: 12) {
                        Image(systemName: "sparkles")
                            .foregroundStyle(Color.accentColor)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("A more detailed default is available")
                                .font(.callout.weight(.semibold))
                            Text("It adds lighting patterns, light direction and color temperature, lens estimates, neutral body proportions and pose angles. Your edited text is kept unless you switch.")
                                .font(.callout)
                                .foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 8)
                        Button("Use New Default") { settings.restoreDefaultGuidance() }
                            .buttonStyle(.glassProminent)
                        Button("Keep Mine") { dismissedNewDefault = true }
                            .buttonStyle(.glass)
                    }
                    .padding(12)
                    .background(.background.secondary, in: .rect(cornerRadius: 12))
                }

                TextEditor(text: $settings.analysisGuidance)
                    .font(.system(.body, design: .monospaced))
                    .scrollContentBackground(.hidden)
                    .padding(10)
                    .frame(minHeight: 240)
                    .background(.background, in: .rect(cornerRadius: 10))
                    .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(.separator, lineWidth: 0.5) }

                HStack {
                    LanguagePickerMenu(selection: $settings.analysisLanguage, label: "Output language")
                        .help("Language the prompts are written in. Most image generators work best with English.")
                    if settings.isGuidanceCustomized {
                        Label("Edited", systemImage: "pencil")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Restore Default") { settings.restoreDefaultGuidance() }
                        .buttonStyle(.glass)
                        .disabled(!settings.isGuidanceCustomized)
                }

                AnalysisRulesSection()

                VStack(alignment: .leading, spacing: 8) {
                    Label("Added automatically (locked)", systemImage: "lock.fill")
                        .font(.headline)
                    Text("So your edits can't stop results from loading, the app always appends: the Tasteful line (when on), the image size, the body-orientation and likeness rules, each checked target with its style rules (edit those in the Targets tab), and the strict JSON reply format.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    PromptText(text: lockedText)
                        .foregroundStyle(.secondary)
                        .frame(maxHeight: 220)
                }

                DisclosureGroup("Preview full prompt", isExpanded: $showPreview) {
                    VStack(alignment: .trailing, spacing: 8) {
                        PromptText(text: fullText)
                            .frame(height: 320)
                        CopyButton(label: "Copy", text: fullText)
                    }
                    .padding(.top, 8)
                }
                .font(.headline)
            }
            .padding(20)
        }
    }

    private var lockedText: String {
        PromptBuilder.lockedSection(targets: targets.enabledTargets, image: controller.image, tasteful: settings.tasteful, language: settings.analysisLanguage)
    }

    private var fullText: String {
        PromptBuilder.analysisInstructions(
            targets: targets.enabledTargets, image: controller.image,
            tasteful: settings.tasteful, guidance: settings.guidanceWithRules,
            language: settings.analysisLanguage
        )
    }
}

/// Read-only, selectable monospaced text in a scrolling box.
struct PromptText: View {
    let text: String

    var body: some View {
        ScrollView {
            Text(text)
                .font(.system(.callout, design: .monospaced))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
        }
        .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 10))
    }
}

/// The exact prompt that Analyze would send right now, opened from the main window.
struct PromptPreviewSheet: View {
    @Environment(SettingsStore.self) private var settings
    @Environment(TargetStore.self) private var targets
    @Environment(AnalysisController.self) private var controller
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openSettings) private var openSettings
    @AppStorage(SettingsTab.storageKey) private var settingsTab: SettingsTab = .providers

    var body: some View {
        let text = PromptBuilder.analysisInstructions(
            targets: targets.enabledTargets, image: controller.image,
            tasteful: settings.tasteful, guidance: settings.guidanceWithRules,
            language: settings.analysisLanguage
        )

        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Analysis prompt")
                    .font(.title2.weight(.semibold))
                Text("The exact text sent to \(settings.activeProvider.displayName) with your image, for the targets you've checked.")
                    .foregroundStyle(.secondary)
            }

            PromptText(text: text)

            HStack {
                Button("Edit in Settings…") {
                    settingsTab = .analysisPrompt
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
        .frame(width: 680, height: 600)
    }
}
