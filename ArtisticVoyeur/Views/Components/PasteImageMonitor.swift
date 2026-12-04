import AppKit
import SwiftUI

/// Makes ⌘V paste an image into this window, unless a text field is being edited
/// (then ⌘V pastes text as usual).
struct PasteImageMonitor: NSViewRepresentable {
    var onPaste: () -> Bool

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        context.coordinator.install(view: view)
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        context.coordinator.onPaste = onPaste
    }

    static func dismantleNSView(_ nsView: NSView, coordinator: Coordinator) {
        coordinator.uninstall()
    }

    func makeCoordinator() -> Coordinator { Coordinator(onPaste: onPaste) }

    final class Coordinator {
        var onPaste: () -> Bool
        private var monitor: Any?
        private weak var view: NSView?

        init(onPaste: @escaping () -> Bool) { self.onPaste = onPaste }

        func install(view: NSView) {
            self.view = view
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self,
                      event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
                      event.charactersIgnoringModifiers?.lowercased() == "v",
                      let window = self.view?.window, event.window === window,
                      !(window.firstResponder is NSText),
                      ImageImporter.clipboardHasImage
                else { return event }
                return self.onPaste() ? nil : event
            }
        }

        func uninstall() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
        }
    }
}
