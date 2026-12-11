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
                .onAppear {
                    QuickAnalyze.shared.configure(controller: controller, targets: targets, settings: settings)
                    controller.characters = characters
                }
        }
        .defaultSize(width: 1240, height: 820)
        .commands {
            AppCommands(controller: controller, targets: targets, settings: settings)
        }

        Window("Depth Library", id: "depthLibrary") {
            DepthLibraryView()
                .environment(controller)
                .environment(settings)
        }
        .defaultSize(width: 900, height: 640)

        MenuBarExtra("Artistic Voyeur", systemImage: "eye", isInserted: Binding(
            get: { settings.showMenuBarIcon }, set: { settings.showMenuBarIcon = $0 }
        )) {
            Button("Analyze Copied Image") { QuickAnalyze.shared.analyzeClipboard() }
            Button("Analyze Folder…") {
                NSApp.activate()
                controller.isBatchPresented = true
            }
            Divider()
            Button("Open Artistic Voyeur") {
                NSApp.activate()
                NSApp.windows.first { $0.title == "Artistic Voyeur" }?.makeKeyAndOrderFront(nil)
            }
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
