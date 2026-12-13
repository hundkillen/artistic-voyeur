import SwiftUI

enum SettingsTab: String {
    case general, providers, usage, targets, mods, negatives, traits, referenceTags, analysisPrompt, cardPrompts
    static let storageKey = "settingsTab"
}

struct SettingsView: View {
    @AppStorage(SettingsTab.storageKey) private var selection: SettingsTab = .providers

    var body: some View {
        TabView(selection: $selection) {
            Tab("General", systemImage: "gearshape", value: SettingsTab.general) {
                GeneralSettingsView()
            }
            Tab("Providers", systemImage: "key", value: SettingsTab.providers) {
                ProvidersSettingsView()
            }
            Tab("Usage", systemImage: "chart.bar", value: SettingsTab.usage) {
                UsageSettingsView()
            }
            Tab("Targets", systemImage: "scope", value: SettingsTab.targets) {
                TargetsSettingsView()
            }
            Tab("Quick Mods", systemImage: "wand.and.stars", value: SettingsTab.mods) {
                ModsSettingsView()
            }
            Tab("Negatives", systemImage: "text.badge.minus", value: SettingsTab.negatives) {
                NegativesSettingsView()
            }
            Tab("Traits", systemImage: "person.crop.rectangle", value: SettingsTab.traits) {
                TraitsSettingsView()
            }
            Tab("Reference Tags", systemImage: "square.on.square", value: SettingsTab.referenceTags) {
                ReferenceTagsSettingsView()
            }
            Tab("Analysis Prompt", systemImage: "text.quote", value: SettingsTab.analysisPrompt) {
                AnalysisPromptSettingsView()
            }
            Tab("Card Prompts", systemImage: "person.text.rectangle", value: SettingsTab.cardPrompts) {
                CardPromptsSettingsView()
            }
        }
        .scenePadding(.minimum)
        .frame(width: 780, height: 640)
    }
}

struct GeneralSettingsView: View {
    @Environment(SettingsStore.self) private var settings
    @Environment(HistoryStore.self) private var history
    @Environment(AnalysisController.self) private var controller
    @State private var storage: Int64 = 0
    @State private var confirmingDeleteAll = false

    var body: some View {
        @Bindable var settings = settings
        Form {
            Section {
                Toggle("Show History sidebar", isOn: $settings.showHistory)
                Toggle("Blur History until hovered", isOn: $settings.privateHistory)
                Toggle("Lock History with Touch ID", isOn: $settings.lockHistory)
            } footer: {
                Text("History is saved automatically. Blur and Touch ID keep it private when others can see your screen.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            Section {
                HStack {
                    Button("Export Settings…") { SettingsTransfer.exportWithPanel() }
                    Button("Import Settings…") { SettingsTransfer.importWithPanel() }
                }
            } header: {
                Text("Move your setup")
            } footer: {
                Text("One file with your mods, tabs, targets, traits, reference tags, negatives, characters and settings. Save it in iCloud Drive to use it on another Mac. API keys and History are not included.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            Section {
                Toggle("Menu bar icon (Analyze Copied Image)", isOn: $settings.showMenuBarIcon)
                Toggle("Shortcut for the copied image, from any app", isOn: $settings.globalShortcut)
                    .onChange(of: settings.globalShortcut) { QuickAnalyze.shared.setHotKey(enabled: settings.globalShortcut, shortcut: settings.hotKey) }
                if settings.globalShortcut {
                    LabeledContent("Shortcut") {
                        ShortcutRecorder(shortcut: $settings.hotKey)
                    }
                    .onChange(of: settings.hotKey) { QuickAnalyze.shared.setHotKey(enabled: settings.globalShortcut, shortcut: settings.hotKey) }
                }
            } header: {
                Text("Quick analyze")
            } footer: {
                Text("In Chrome: install the small extension in the project's ChromeExtension folder, then right-click any image → Analyze in Artistic Voyeur. In Finder or Preview: right-click → Services → Analyze in Artistic Voyeur.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            SoundSettingsSection()

            Section {
                Toggle("Adult content (18+)", isOn: $settings.adultContent)
                LabeledContent("Ages in prompts") { Text("Every prompt with people starts with their ages, 21 or older") }
            } header: {
                Text("Content")
            } footer: {
                Text("Off: prompts stay as today. On: nudity and sex between consenting adults may be described factually, never the appearance of genitals. Always: everyone is 21 or older, nothing youth-coded, no real people in sexual descriptions, no non-consent. The providers decide what they accept; a refusal moves on to the next one. Tasteful, when on, still wins.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            Section {
                TextField("Assistant name", text: $settings.assistantName, prompt: Text("Tom"))
                TextField("Character card creator", text: $settings.cardCreator, prompt: Text("Your name for exported cards"))
                Toggle("Let \(settings.displayAssistantName) see the image when chatting", isOn: $settings.chatSeesImage)
            } header: {
                Text("Chat assistant")
            } footer: {
                Text("Chat replies use the provider picked in the chat panel (or the same one as analysis).")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            Section {
                DepthModelControls()
            } header: {
                Text("Depth maps")
            } footer: {
                Text("Optional. Makes depth maps on this Mac for a more exact pose: at Analyze, or from a reference. Reading depth maps you drop in works without it. " + DepthModelStore.attribution)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            Section {
                LabeledContent("Saved analyses", value: "\(history.entries.count)")
                LabeledContent("Storage used", value: ByteCountFormatter.string(fromByteCount: storage, countStyle: .file))
                HStack {
                    Spacer()
                    Button("Delete All History…", role: .destructive) { confirmingDeleteAll = true }
                        .disabled(history.entries.isEmpty)
                }
            } header: {
                Text("History")
            } footer: {
                Text("Analyses, their images and prompt timelines are stored only on this Mac.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .onAppear { storage = history.storageUsed() }
        .onChange(of: history.entries.count) { storage = history.storageUsed() }
        .confirmationDialog(
            "Delete all history?",
            isPresented: $confirmingDeleteAll
        ) {
            Button("Delete \(history.entries.count) Analyses", role: .destructive) {
                controller.deleteAllHistory()
            }
        } message: {
            Text("This permanently deletes \(history.entries.count) analyses and their images. It can't be undone.")
        }
    }
}

/// The trait library used by "Include Traits" on character cards.
struct TraitsSettingsView: View {
    @Environment(TraitStore.self) private var store
    @State private var newTrait = ""
    @State private var selection: String?
    @State private var editing: String?
    @State private var editText = ""

    var body: some View {
        @Bindable var store = store

        VStack(spacing: 0) {
            List(selection: $selection) {
                ForEach(store.traits, id: \.self) { trait in
                    Group {
                        if editing == trait {
                            TextField("Trait", text: $editText)
                                .textFieldStyle(.plain)
                                .onSubmit {
                                    store.rename(trait, to: editText)
                                    editing = nil
                                }
                                .onExitCommand { editing = nil }
                        } else {
                            Text(trait)
                                .contextMenu {
                                    Button("Rename…") { editing = trait; editText = trait }
                                    Button("Delete", role: .destructive) { store.remove(trait) }
                                }
                                .onTapGesture(count: 2) { editing = trait; editText = trait }
                        }
                    }
                    .tag(trait)
                }
                .onMove { store.move(from: $0, to: $1) }
                .onDelete { offsets in offsets.map { store.traits[$0] }.forEach(store.remove) }
            }
            .listStyle(.inset)
            .onDeleteCommand { if let selection { store.remove(selection) } }

            Divider()

            HStack(spacing: 8) {
                TextField("New trait", text: $newTrait, prompt: Text("New trait"))
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(add)
                Button("Add", action: add)
                    .disabled(newTrait.trimmingCharacters(in: .whitespaces).isEmpty)
                Button("Remove") { if let selection { store.remove(selection) } }
                    .disabled(selection == nil)
                Spacer()
                Button("Restore Starters") { store.restoreStarters() }
            }
            .padding(10)
        }
        .clipShape(.rect(cornerRadius: 12))
        .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(.separator, lineWidth: 0.5) }
        .padding(20)
    }

    private func add() {
        if let added = store.add(newTrait) { selection = added }
        newTrait = ""
    }
}

/// The tags shown on each reference (Pose, Hair…, plus your own).
struct ReferenceTagsSettingsView: View {
    @Environment(AspectStore.self) private var store
    @State private var newTag = ""
    @State private var selection: String?
    @State private var editing: String?
    @State private var editText = ""

    var body: some View {
        VStack(spacing: 0) {
            List(selection: $selection) {
                ForEach(store.aspects, id: \.self) { tag in
                    Group {
                        if editing == tag {
                            TextField("Tag", text: $editText)
                                .textFieldStyle(.plain)
                                .onSubmit { store.rename(tag, to: editText); editing = nil }
                                .onExitCommand { editing = nil }
                        } else {
                            HStack {
                                Text(tag)
                                Spacer()
                                Text(sendsAs(tag)).font(.caption).foregroundStyle(.secondary)
                            }
                            .contextMenu {
                                Button("Rename…") { editing = tag; editText = tag }
                                Button("Delete", role: .destructive) { store.remove(tag) }
                            }
                            .onTapGesture(count: 2) { editing = tag; editText = tag }
                        }
                    }
                    .tag(tag)
                }
                .onMove { store.move(from: $0, to: $1) }
            }
            .listStyle(.inset)
            .onDeleteCommand { if let selection { store.remove(selection) } }

            Divider()

            HStack(spacing: 8) {
                TextField("New tag", text: $newTag, prompt: Text("New tag, e.g. Nails"))
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(add)
                Button("Add", action: add).disabled(newTag.trimmingCharacters(in: .whitespaces).isEmpty)
                Button("Remove") { if let selection { store.remove(selection) } }.disabled(selection == nil)
                Spacer()
                Button("Restore Starters") { store.restoreStarters() }
            }
            .padding(10)
        }
        .clipShape(.rect(cornerRadius: 12))
        .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(.separator, lineWidth: 0.5) }
        .padding(20)
    }

    private func sendsAs(_ tag: String) -> String {
        switch ReferenceAspects.kind(of: tag) {
        case .pose: "stick figure or painting only"
        case .depth: "depth map (pose and 3D shape only)"
        case .head: "head crop"
        case .detail: "close-ups of boxes"
        case .whole: "whole image (covered)"
        }
    }

    private func add() {
        if let added = store.add(newTag) { selection = added }
        newTag = ""
    }
}

/// Settings → General → Sounds: a sound when a task finishes.
private struct SoundSettingsSection: View {
    @AppStorage("taskSoundEnabled") private var enabled = false
    @AppStorage("taskSoundName") private var sound = "Glass"
    @AppStorage("taskSoundBackgroundOnly") private var backgroundOnly = true
    @AppStorage("taskSoundFailure") private var failure = true

    var body: some View {
        Section {
            Toggle("Play a sound when a task finishes", isOn: $enabled)
            LabeledContent("Sound") {
                HStack(spacing: 8) {
                    Picker("Sound", selection: $sound) {
                        ForEach(TaskSound.choices, id: \.self) { Text($0).tag($0) }
                    }
                    .labelsHidden()
                    .fixedSize()
                    Button("Play", systemImage: "play.fill") { TaskSound.play(sound) }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.glass)
                        .help("Preview the sound")
                }
            }
            .disabled(!enabled)
            Toggle("Only when Artistic Voyeur is in the background", isOn: $backgroundOnly)
                .disabled(!enabled)
            Toggle("Play “\(TaskSound.failureSound)” when a task fails", isOn: $failure)
                .disabled(!enabled)
        } header: {
            Text("Sounds")
        } footer: {
            Text("Plays once when everything that's running has finished: analysis, mods, chat changes, research, style drafts, image generation, batches and depth maps. Quick tasks stay silent.")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }
}
