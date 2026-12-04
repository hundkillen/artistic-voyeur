import AppKit
import Observation

/// Saved analyses, one folder each under Application Support/Artistic Voyeur/History:
/// entry.json (record and timelines), image.jpg (up to 4096px) and thumb.jpg.
@MainActor
@Observable
final class HistoryStore {
    /// Newest first.
    private(set) var entries: [HistoryEntry] = []
    @ObservationIgnored private var thumbnails: [UUID: NSImage] = [:]

    private let root: URL = {
        let dir = AppFiles.directory.appending(path: "History", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    init() {
        let folders = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        entries = folders.compactMap { folder in
            guard let data = try? Data(contentsOf: folder.appending(path: "entry.json")) else { return nil }
            return try? decoder.decode(HistoryEntry.self, from: data)
        }
        .sorted { $0.updatedAt > $1.updatedAt }
    }

    func folder(for id: UUID) -> URL { root.appending(path: id.uuidString, directoryHint: .isDirectory) }
    func imageURL(for id: UUID) -> URL { folder(for: id).appending(path: "image.jpg") }

    func entry(_ id: UUID?) -> HistoryEntry? {
        guard let id else { return nil }
        return entries.first { $0.id == id }
    }

    func hasImage(_ id: UUID) -> Bool {
        FileManager.default.fileExists(atPath: imageURL(for: id).path)
    }

    func thumbnail(for id: UUID) -> NSImage? {
        if let cached = thumbnails[id] { return cached }
        let image = NSImage(contentsOf: folder(for: id).appending(path: "thumb.jpg"))
        thumbnails[id] = image
        return image
    }

    /// Saves the record; writes the image files the first time.
    func save(_ entry: HistoryEntry, image: LoadedImage?) {
        let dir = folder(for: entry.id)
        let fm = FileManager.default
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        if let image, !fm.fileExists(atPath: imageURL(for: entry.id).path) {
            try? image.archive.write(to: imageURL(for: entry.id), options: .atomic)
            if let thumb = ImageProcessor.thumbnailJPEG(from: image.archive) {
                try? thumb.write(to: dir.appending(path: "thumb.jpg"), options: .atomic)
            }
        }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        if let data = try? encoder.encode(entry) {
            try? data.write(to: dir.appending(path: "entry.json"), options: .atomic)
        }
        if let i = entries.firstIndex(where: { $0.id == entry.id }) { entries.remove(at: i) }
        entries.insert(entry, at: entries.firstIndex { $0.updatedAt <= entry.updatedAt } ?? entries.count)
    }

    /// Loads the stored image for an entry (off the main thread).
    func loadImage(for entry: HistoryEntry) async throws -> LoadedImage {
        let url = imageURL(for: entry.id)
        let name = entry.sourceName
        let size = (entry.pixelWidth, entry.pixelHeight)
        return try await Task.detached(priority: .userInitiated) {
            guard let data = try? Data(contentsOf: url) else { throw ImageLoadError.unreadable }
            return try ImageProcessor.load(data: data, name: name, originalSize: size)
        }.value
    }

    func delete(_ ids: Set<UUID>) {
        for id in ids {
            try? FileManager.default.removeItem(at: folder(for: id))
            thumbnails[id] = nil
        }
        entries.removeAll { ids.contains($0.id) }
    }

    func deleteAll() {
        delete(Set(entries.map(\.id)))
    }

    /// Bytes used by all saved analyses.
    func storageUsed() -> Int64 {
        let keys: Set<URLResourceKey> = [.totalFileAllocatedSizeKey, .isRegularFileKey]
        guard let walker = FileManager.default.enumerator(at: root, includingPropertiesForKeys: Array(keys)) else { return 0 }
        var total: Int64 = 0
        for case let url as URL in walker {
            guard let values = try? url.resourceValues(forKeys: keys), values.isRegularFile == true else { continue }
            total += Int64(values.totalFileAllocatedSize ?? 0)
        }
        return total
    }
}
