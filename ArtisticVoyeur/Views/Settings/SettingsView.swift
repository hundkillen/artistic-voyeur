import SwiftUI

enum SettingsTab: String {
    case general, providers, targets, mods, analysisPrompt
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
            Tab("Targets", systemImage: "scope", value: SettingsTab.targets) {
                TargetsSettingsView()
            }
            Tab("Quick Mods", systemImage: "wand.and.stars", value: SettingsTab.mods) {
                ModsSettingsView()
            }
            Tab("Analysis Prompt", systemImage: "text.quote", value: SettingsTab.analysisPrompt) {
                AnalysisPromptSettingsView()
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
                Toggle("Show welcome screen on launch", isOn: $settings.playIntro)
            } footer: {
                Text("Shown when the app opens. Get Started, Skip Intro, Esc or Return close it, and dropping an image starts right away.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            Section {
                TextField("Assistant name", text: $settings.assistantName, prompt: Text("Tom"))
                Toggle("Let \(settings.displayAssistantName) see the image when chatting", isOn: $settings.chatSeesImage)
            } header: {
                Text("Chat assistant")
            } footer: {
                Text("Chat replies use the provider picked in the chat panel (or the same one as analysis).")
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
