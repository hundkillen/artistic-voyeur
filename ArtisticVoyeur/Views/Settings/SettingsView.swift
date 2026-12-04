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

    var body: some View {
        @Bindable var settings = settings
        Form {
            Section {
                Toggle("Play intro on launch", isOn: $settings.playIntro)
            } footer: {
                Text("A short animation when the app opens. Click or press any key to skip it. With Reduce Motion on, it's a simple fade.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}
