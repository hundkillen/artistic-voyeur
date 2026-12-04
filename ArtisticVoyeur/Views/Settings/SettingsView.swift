import SwiftUI

enum SettingsTab: String {
    case providers, targets, mods, analysisPrompt
    static let storageKey = "settingsTab"
}

struct SettingsView: View {
    @AppStorage(SettingsTab.storageKey) private var selection: SettingsTab = .providers

    var body: some View {
        TabView(selection: $selection) {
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
