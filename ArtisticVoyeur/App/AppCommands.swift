import SwiftUI

/// Menu bar commands and their keyboard shortcuts.
/// (⌘V for pasting an image is handled by `PasteImageMonitor` so text fields keep normal paste.)
struct AppCommands: Commands {
    let controller: AnalysisController
    let targets: TargetStore
    let settings: SettingsStore

    var body: some Commands {
        CommandGroup(after: .newItem) {
            Button("Open Image…") { controller.isImporterPresented = true }
                .keyboardShortcut("o")
            Button("Paste Image") { controller.pasteFromClipboard() }
                .keyboardShortcut("v", modifiers: [.command, .shift])

            Divider()

            Button("Analyze Image") { controller.analyze(targets: targets.targets, settings: settings) }
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(controller.image == nil || controller.isAnalyzing)
            Button("Stop Analyzing") { controller.cancelAnalysis() }
                .keyboardShortcut(".", modifiers: .command)
                .disabled(!controller.isAnalyzing)

            Divider()

            Button("Close Image") { controller.clear() }
                .disabled(controller.image == nil)
        }
    }
}
