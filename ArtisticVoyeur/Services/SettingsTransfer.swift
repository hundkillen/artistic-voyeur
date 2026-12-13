import AppKit
import UniformTypeIdentifiers

/// Saves your setup (mods and tabs, targets, traits, reference tags, negatives, characters, camera and
/// app settings) to one file, and loads it back. API keys stay in the Keychain and are never exported.
@MainActor
enum SettingsTransfer {
    static let fileExtension = "avsettings"

    /// JSON files in Application Support that make up your setup.
    private static let files = ["mods.json", "targets.json", "traits.json", "aspects.json", "negatives.json", "characters.json", "expressions.json",
                                "analysis-learning.json"]

    /// UserDefaults keys that are settings (not window state). No secrets live in UserDefaults.
    private static let defaultsKeys = [
        "activeProvider", "modProvider", "modelOverrides", "autoFallback", "fallbackOrder", "tasteful", "analysisGuidance",
        "assistantName", "chatProvider", "chatSeesImage", "cardPrompts", "cardLanguage", "translateTags",
        "analysisLanguage", "cardCreator", "imageProvider", "imageModels", "imageQuality", "prices",
        "showHistory", "privateHistory", "lockHistory", "globalShortcut", "hotKey", "showMenuBarIcon", "lastCameraSetup", "midjourneyParams",
        "promptViewMode", "modMinRating", "modSort", "variationCount", "variationWild", "expandShortIdeas",
        "animateTarget", "animateMotion", "animateCamera", "animateSeconds", "animateSound",
    ]

    struct Bundle: Codable {
        var version = 1
        var exported = Date()
        var files: [String: Data] = [:]
        /// Property-list encoded UserDefaults values.
        var defaults: [String: Data] = [:]
        /// Character thumbnails (Characters/<file>).
        var characterImages: [String: Data] = [:]
        /// Mod thumbnails (ModThumbnails/<file>). Optional so older files still open.
        var modThumbnails: [String: Data]?
    }

    static func makeBundle() -> Bundle {
        var bundle = Bundle()
        for name in files {
            if let data = try? Data(contentsOf: AppFiles.url(name)) { bundle.files[name] = data }
        }
        for key in defaultsKeys {
            if let value = UserDefaults.standard.object(forKey: key),
               let data = try? PropertyListSerialization.data(fromPropertyList: value, format: .binary, options: 0) {
                bundle.defaults[key] = data
            }
        }
        let characters = AppFiles.directory.appending(path: "Characters", directoryHint: .isDirectory)
        for url in (try? FileManager.default.contentsOfDirectory(at: characters, includingPropertiesForKeys: nil)) ?? [] {
            if let data = try? Data(contentsOf: url) { bundle.characterImages[url.lastPathComponent] = data }
        }
        var thumbnails: [String: Data] = [:]
        for url in (try? FileManager.default.contentsOfDirectory(at: ModThumbnails.directory, includingPropertiesForKeys: nil)) ?? []
        where url.pathExtension == "png" {
            if let data = try? Data(contentsOf: url) { thumbnails[url.lastPathComponent] = data }
        }
        if !thumbnails.isEmpty { bundle.modThumbnails = thumbnails }
        return bundle
    }

    static func encode(_ bundle: Bundle) throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(bundle)
    }

    static func decode(_ data: Data) throws -> Bundle {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(Bundle.self, from: data)
    }

    /// Writes the bundle's files and settings. The app must restart to load them.
    static func apply(_ bundle: Bundle) {
        for (name, data) in bundle.files where files.contains(name) {
            try? data.write(to: AppFiles.url(name), options: .atomic)
        }
        for (key, data) in bundle.defaults where defaultsKeys.contains(key) {
            if let value = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) {
                UserDefaults.standard.set(value, forKey: key)
            }
        }
        let characters = AppFiles.directory.appending(path: "Characters", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: characters, withIntermediateDirectories: true)
        for (name, data) in bundle.characterImages where !name.contains("/") {
            try? data.write(to: characters.appending(path: name), options: .atomic)
        }
        for (name, data) in bundle.modThumbnails ?? [:] where !name.contains("/") && name.hasSuffix(".png") {
            try? data.write(to: ModThumbnails.directory.appending(path: name), options: .atomic)
        }
        ModThumbnails.shared.reload()
    }

    // MARK: UI

    static func exportWithPanel() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType(filenameExtension: fileExtension) ?? .json]
        panel.nameFieldStringValue = "Artistic Voyeur Settings.\(fileExtension)"
        panel.message = "Tip: save it in iCloud Drive to bring it to another Mac. API keys are not included."
        guard panel.runModal() == .OK, let url = panel.url, let data = try? encode(makeBundle()) else { return }
        try? data.write(to: url, options: .atomic)
    }

    /// Asks for a file, confirms, keeps a backup of the current setup, applies the file and restarts.
    static func importWithPanel() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType(filenameExtension: fileExtension) ?? .json, .json]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard let data = try? Data(contentsOf: url), let bundle = try? decode(data) else {
            let alert = NSAlert()
            alert.messageText = "This isn't an Artistic Voyeur settings file"
            alert.informativeText = "Choose a .\(fileExtension) file made with Export Settings."
            alert.runModal()
            return
        }
        let alert = NSAlert()
        alert.messageText = "Replace your setup with this file?"
        alert.informativeText = "Mods and tabs, targets, traits, reference tags, negatives, characters and settings are replaced (exported \(bundle.exported.formatted(date: .abbreviated, time: .shortened))). History and API keys stay. A backup of your current setup is saved first, and Artistic Voyeur restarts."
        alert.addButton(withTitle: "Replace and Restart")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return }

        let backups = AppFiles.directory.appending(path: "Backups", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: backups, withIntermediateDirectories: true)
        let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
        if let current = try? encode(makeBundle()) {
            try? current.write(to: backups.appending(path: "before-import-\(stamp).\(fileExtension)"), options: .atomic)
        }
        apply(bundle)
        relaunch()
    }

    private static func relaunch() {
        let config = NSWorkspace.OpenConfiguration()
        config.createsNewApplicationInstance = true
        let appURL = Foundation.Bundle.main.bundleURL
        NSWorkspace.shared.openApplication(at: appURL, configuration: config) { _, _ in
            DispatchQueue.main.async { NSApp.terminate(nil) }
        }
    }
}
