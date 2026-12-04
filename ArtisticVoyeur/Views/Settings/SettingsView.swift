import SwiftUI

enum SettingsTab: String {
    case providers, targets, analysisPrompt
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
            Tab("Analysis Prompt", systemImage: "text.quote", value: SettingsTab.analysisPrompt) {
                AnalysisPromptSettingsView()
            }
        }
        .scenePadding(.minimum)
        .frame(width: 720, height: 600)
    }
}
