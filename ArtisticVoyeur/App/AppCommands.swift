import SwiftUI

/// Menu bar commands and their keyboard shortcuts.
/// (⌘V for pasting an image is handled by `PasteImageMonitor` so text fields keep normal paste.)
struct AppCommands: Commands {
    let controller: AnalysisController
    let targets: TargetStore
    let settings: SettingsStore
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("New Image Analysis") { controller.newSession(.image) }
                .keyboardShortcut("n")
                .disabled(controller.isBusy)
            Button("Create Prompt (from Text)") { controller.newSession(.text) }
                .keyboardShortcut("n", modifiers: [.command, .option])
                .disabled(controller.isBusy)
            Button("New from References") { controller.newSession(.references) }
                .keyboardShortcut("n", modifiers: [.command, .shift])
                .disabled(controller.isBusy)
        }
        CommandGroup(before: .sidebar) {
            ForEach(Array(AnalysisController.WorkspaceTab.allCases.enumerated()), id: \.element) { index, tab in
                Button(tab.title) { controller.workspaceTab = tab }
                    .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")))
                    .disabled(!controller.hasWork || controller.isComposingText)
            }
            Divider()
        }
        CommandGroup(after: .newItem) {
            Button("Open Image…") { controller.isImporterPresented = true }
                .keyboardShortcut("o")
            Button("Import Character Card…") { controller.isImporterPresented = true }
            Button("Paste Image") { controller.pasteFromClipboard() }
                .keyboardShortcut("v", modifiers: [.command, .shift])
            Button("Analyze Folder…") { controller.isBatchPresented = true }
            Button("Make a Style from Images…") { controller.styleSeed = StyleSeed() }
            Button("Depth Library…") { openWindow(id: "depthLibrary") }
                .keyboardShortcut("d", modifiers: [.command, .option])

            Divider()

            Button("Export Settings…") { SettingsTransfer.exportWithPanel() }
            Button("Import Settings…") { SettingsTransfer.importWithPanel() }

            Divider()

            Button(controller.image == nil && controller.sourceText != nil ? "Adapt Again" : "Analyze Image") {
                if controller.image == nil, let text = controller.sourceText {
                    controller.adaptText(text, expand: false, targets: targets.targets, settings: settings)
                } else {
                    controller.analyze(targets: targets.targets, settings: settings)
                }
            }
            .keyboardShortcut(.return, modifiers: .command)
            // While a new text is being written, ⌘↩ belongs to Adapt to Targets on the start page.
            .disabled(!controller.hasWork || controller.isComposingText || controller.isBusy)
            Button("Stop") { controller.cancelAnalysis() }
                .keyboardShortcut(".", modifiers: .command)
                .disabled(!controller.isBusy)

            Divider()

            Button("Chat with \(settings.displayAssistantName)") { controller.showChat() }
                .keyboardShortcut("a", modifiers: [.command, .shift])
                .disabled(controller.results.isEmpty)
            Button(settings.showHistory ? "Hide History" : "Show History") { settings.showHistory.toggle() }
                .keyboardShortcut("h", modifiers: [.command, .shift])
            Button("Show Timeline") { controller.showTimeline(for: nil) }
                .keyboardShortcut("t", modifiers: [.command, .option])
                .disabled(controller.results.isEmpty)

            Divider()

            Button("Close Image") { controller.clear() }
                .disabled(controller.image == nil)
        }
    }
}
