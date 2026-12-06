import AppKit
import Carbon.HIToolbox

/// "Analyze in Artistic Voyeur" from anywhere: the Services / right-click menu and a global shortcut
/// (⌃⌥⌘A analyzes the image on the clipboard).
@MainActor
final class QuickAnalyze: NSObject {
    static let shared = QuickAnalyze()

    private weak var controller: AnalysisController?
    private weak var targets: TargetStore?
    private weak var settings: SettingsStore?
    private var hotKey: EventHotKeyRef?
    private var handler: EventHandlerRef?

    func configure(controller: AnalysisController, targets: TargetStore, settings: SettingsStore) {
        self.controller = controller
        self.targets = targets
        self.settings = settings
        NSApp.servicesProvider = self
        NSUpdateDynamicServices()
        setHotKey(enabled: settings.globalShortcut)
    }

    // MARK: Services menu

    /// Called by macOS for the "Analyze in Artistic Voyeur" service (NSMessage = analyzeImage).
    @objc func analyzeImage(_ pasteboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        // Read the bytes now: the service pasteboard and any file access only last for this call.
        guard let source = ImageImporter.clipboardSource(pasteboard), let data = Self.read(source) else {
            error.pointee = "Artistic Voyeur couldn't read an image from the selection." as NSString
            return
        }
        analyze(data)
    }

    // MARK: Global shortcut

    func setHotKey(enabled: Bool) {
        if let hotKey { UnregisterEventHotKey(hotKey); self.hotKey = nil }
        guard enabled else { return }
        if handler == nil {
            var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
                Task { @MainActor in QuickAnalyze.shared.analyzeClipboard() }
                return noErr
            }, 1, &spec, nil, &handler)
        }
        let id = EventHotKeyID(signature: OSType(0x4156_4F59), id: 1) // "AVOY"
        RegisterEventHotKey(UInt32(kVK_ANSI_A), UInt32(controlKey | optionKey | cmdKey), id,
                            GetApplicationEventTarget(), 0, &hotKey)
    }

    func analyzeClipboard() {
        guard let source = ImageImporter.clipboardSource(), let data = Self.read(source) else {
            NSApp.activate()
            controller?.pasteFromClipboard() // shows "no image found"
            return
        }
        analyze(data)
    }

    // MARK: Shared

    private func analyze(_ data: (Data, String?)) {
        guard let controller, let targets, let settings else { return }
        NSApp.activate()
        NSApp.windows.first { $0.identifier?.rawValue == "main" || $0.title == "Artistic Voyeur" }?.makeKeyAndOrderFront(nil)
        guard !controller.isBusy else { return }
        Task {
            await controller.load(.data(data.0, name: data.1)).value
            if controller.image != nil {
                controller.analyze(targets: targets.targets, settings: settings)
            }
        }
    }

    private static func read(_ source: ImageImporter.Source) -> (Data, String?)? {
        switch source {
        case .data(let data, let name): return (data, name)
        case .file(let url):
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            return (try? Data(contentsOf: url)).map { ($0, url.lastPathComponent) }
        }
    }
}
