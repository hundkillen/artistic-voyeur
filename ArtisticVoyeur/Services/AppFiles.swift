import Foundation

/// Small JSON persistence helper for files in Application Support.
/// (Inside the sandbox this lives in ~/Library/Containers/com.elias.ArtisticVoyeur/.)
enum AppFiles {
    static var directory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = base.appending(path: "Artistic Voyeur", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    static func url(_ name: String) -> URL { directory.appending(path: name) }

    static func load<T: Decodable>(_ type: T.Type, from name: String) -> T? {
        guard let data = try? Data(contentsOf: url(name)) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    static func save<T: Encodable>(_ value: T, to name: String) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(value) else { return }
        try? data.write(to: url(name), options: .atomic)
    }

    /// Writes a small text file (debug notes such as the last unreadable reply).
    static func saveText(_ text: String, to name: String) {
        try? text.write(to: url(name), atomically: true, encoding: .utf8)
    }
}
