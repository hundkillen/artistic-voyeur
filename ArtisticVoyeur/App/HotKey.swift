import AppKit
import Carbon.HIToolbox
import SwiftUI

/// A global keyboard shortcut (Carbon key code + modifiers).
struct HotKey: Codable, Equatable {
    var keyCode: UInt32
    var carbonModifiers: UInt32
    /// The key as typed, e.g. "A".
    var key: String

    /// ⌃⌥A: free in Finder, Safari and Chrome (⌃⌘A is Finder's Make Alias, ⌥⌘A is used by some apps).
    static let `default` = HotKey(keyCode: UInt32(kVK_ANSI_A), carbonModifiers: UInt32(controlKey | optionKey), key: "A")

    var display: String {
        var s = ""
        if carbonModifiers & UInt32(controlKey) != 0 { s += "⌃" }
        if carbonModifiers & UInt32(optionKey) != 0 { s += "⌥" }
        if carbonModifiers & UInt32(shiftKey) != 0 { s += "⇧" }
        if carbonModifiers & UInt32(cmdKey) != 0 { s += "⌘" }
        return s + key
    }

    init(keyCode: UInt32, carbonModifiers: UInt32, key: String) {
        self.keyCode = keyCode
        self.carbonModifiers = carbonModifiers
        self.key = key
    }

    /// From a key press; nil unless it has ⌘, ⌃ or ⌥ (a bare key would block typing everywhere).
    init?(event: NSEvent) {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        guard !flags.intersection([.command, .control, .option]).isEmpty else { return nil }
        var mods: UInt32 = 0
        if flags.contains(.command) { mods |= UInt32(cmdKey) }
        if flags.contains(.control) { mods |= UInt32(controlKey) }
        if flags.contains(.option) { mods |= UInt32(optionKey) }
        if flags.contains(.shift) { mods |= UInt32(shiftKey) }
        let key = Self.keyName(event)
        guard !key.isEmpty else { return nil }
        self.init(keyCode: UInt32(event.keyCode), carbonModifiers: mods, key: key)
    }

    private static func keyName(_ event: NSEvent) -> String {
        switch Int(event.keyCode) {
        case kVK_Space: return "Space"
        case kVK_Return: return "↩"
        case kVK_F1...kVK_F20: return "F" + String(event.keyCode)
        default: return (event.charactersIgnoringModifiers ?? "").uppercased().trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }
}

/// Click, then press the new shortcut (Esc cancels).
struct ShortcutRecorder: View {
    @Binding var shortcut: HotKey
    @State private var recording = false
    @State private var monitor: Any?

    var body: some View {
        HStack(spacing: 8) {
            Button {
                recording ? stop() : start()
            } label: {
                Text(recording ? "Press keys…" : shortcut.display)
                    .font(.body.monospaced())
                    .frame(minWidth: 90)
            }
            .buttonStyle(.glass)
            if shortcut != .default && !recording {
                Button("Reset") { shortcut = .default }
                    .buttonStyle(.borderless)
            }
        }
        .onDisappear(perform: stop)
    }

    private func start() {
        recording = true
        // Pause the current shortcut so pressing it records instead of firing.
        QuickAnalyze.shared.setHotKey(enabled: false, shortcut: shortcut)
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == UInt16(kVK_Escape) { stop(); return nil }
            if let new = HotKey(event: event) { shortcut = new; stop() }
            return nil
        }
    }

    private func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        if recording {
            recording = false
            QuickAnalyze.shared.setHotKey(enabled: true, shortcut: shortcut)
        }
    }
}
