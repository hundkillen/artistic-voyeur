import SwiftUI

@main
struct ArtisticVoyeurApp: App {
    @State private var targets = TargetStore()
    @State private var settings = SettingsStore()
    @State private var history: HistoryStore
    @State private var controller: AnalysisController
    @State private var mods = ModStore()
    @State private var traits = TraitStore()
    @State private var aspects = AspectStore()
    @State private var characters = CharacterStore()

    init() {
        let history = HistoryStore()
        _history = State(initialValue: history)
        _controller = State(initialValue: AnalysisController(history: history))
    }

    var body: some Scene {
        Window("Artistic Voyeur", id: "main") {
            ContentView()
                .environment(targets)
                .environment(settings)
                .environment(controller)
                .environment(mods)
                .environment(history)
                .environment(traits)
                .environment(aspects)
                .environment(characters)
                .frame(minWidth: 860, minHeight: 580)
                .onAppear { QuickAnalyze.shared.configure(controller: controller, targets: targets, settings: settings) }
        }
        .defaultSize(width: 1240, height: 820)
        .commands {
            AppCommands(controller: controller, targets: targets, settings: settings)
        }

        Settings {
            SettingsView()
                .environment(targets)
                .environment(settings)
                .environment(controller)
                .environment(mods)
                .environment(history)
                .environment(traits)
                .environment(aspects)
                .environment(characters)
        }
    }
}
