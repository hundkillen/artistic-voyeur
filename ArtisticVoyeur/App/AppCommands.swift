import SwiftUI

/// Menu bar commands and their keyboard shortcuts.
/// (⌘V for pasting an image is handled by `PasteImageMonitor` so text fields keep normal paste.)
struct AppCommands: Commands {
    let controller: AnalysisController
    let targets: TargetStore
    let settings: SettingsStore

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("New Analysis") { controller.clear() }
                .keyboardShortcut("n")
        }
        CommandGroup(after: .newItem) {
            Button("Open Image…") { controller.isImporterPresented = true }
                .keyboardShortcut("o")
            Button("Paste Image") { controller.pasteFromClipboard() }
                .keyboardShortcut("v", modifiers: [.command, .shift])

            Divider()

            Button("Analyze Image") { controller.analyze(targets: targets.targets, settings: settings) }
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(controller.image == nil || controller.isBusy)
            Button("Stop") { controller.cancelAnalysis() }
                .keyboardShortcut(".", modifiers: .command)
                .disabled(!controller.isBusy)

            Divider()

            Button("Show Timeline") { controller.showTimeline(for: nil) }
                .keyboardShortcut("t", modifiers: [.command, .option])
                .disabled(controller.results.isEmpty)

            Divider()

            Button("Close Image") { controller.clear() }
                .disabled(controller.image == nil)
        }
    }
}
