import SwiftUI

@main
struct ArtisticVoyeurApp: App {
    @State private var targets = TargetStore()
    @State private var settings = SettingsStore()
    @State private var controller = AnalysisController()
    @State private var mods = ModStore()

    var body: some Scene {
        Window("Artistic Voyeur", id: "main") {
            ContentView()
                .environment(targets)
                .environment(settings)
                .environment(controller)
                .environment(mods)
                .frame(minWidth: 860, minHeight: 580)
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
        }
    }
}
