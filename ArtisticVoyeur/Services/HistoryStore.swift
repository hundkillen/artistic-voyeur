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

    func referenceURL(entry: UUID, reference: UUID) -> URL {
        folder(for: entry).appending(path: "ref-\(reference.uuidString).jpg")
    }

    /// Writes reference images that aren't saved yet, and removes ones no longer used.
    func saveReferences(_ images: [UUID: LoadedImage], for entry: HistoryEntry) {
        let fm = FileManager.default
        let keep = Set((entry.references ?? []).map(\.id))
        for (id, image) in images where keep.contains(id) {
            let url = referenceURL(entry: entry.id, reference: id)
            if !fm.fileExists(atPath: url.path) { try? image.archive.write(to: url, options: .atomic) }
        }
        let files = (try? fm.contentsOfDirectory(at: folder(for: entry.id), includingPropertiesForKeys: nil)) ?? []
        for file in files where file.lastPathComponent.hasPrefix("ref-") {
            let raw = file.deletingPathExtension().lastPathComponent.dropFirst(4)
            if let id = UUID(uuidString: String(raw)), !keep.contains(id) { try? fm.removeItem(at: file) }
        }
        // Casting boards have no main image: use the first reference as the sidebar thumbnail.
        let thumbURL = folder(for: entry.id).appending(path: "thumb.jpg")
        if !hasImage(entry.id), !fm.fileExists(atPath: thumbURL.path),
           let first = entry.references?.first, let image = images[first.id],
           let thumb = ImageProcessor.thumbnailJPEG(from: image.archive) {
            try? thumb.write(to: thumbURL, options: .atomic)
            thumbnails[entry.id] = nil
        }
    }

    func loadReferenceImages(for entry: HistoryEntry) async -> [UUID: LoadedImage] {
        var result: [UUID: LoadedImage] = [:]
        for ref in entry.references ?? [] {
            let url = referenceURL(entry: entry.id, reference: ref.id)
            let name = ref.sourceName
            let size = (ref.pixelWidth, ref.pixelHeight)
            if let image = try? await Task.detached(priority: .userInitiated, operation: {
                guard let data = try? Data(contentsOf: url) else { throw ImageLoadError.unreadable }
                return try ImageProcessor.load(data: data, name: name, originalSize: size)
            }).value {
                result[ref.id] = image
            }
        }
        return result
    }

    func generatedURL(entry: UUID, fileName: String) -> URL { folder(for: entry).appending(path: fileName) }

    @discardableResult
    func saveGenerated(_ data: Data, entry: UUID, fileName: String) -> Bool {
        try? FileManager.default.createDirectory(at: folder(for: entry), withIntermediateDirectories: true)
        return (try? data.write(to: generatedURL(entry: entry, fileName: fileName), options: .atomic)) != nil
    }

    @ObservationIgnored private var generatedCache: [String: NSImage] = [:]

    func generatedImage(entry: UUID, fileName: String) -> NSImage? {
        let key = "\(entry)/\(fileName)"
        if let cached = generatedCache[key] { return cached }
        let image = NSImage(contentsOf: generatedURL(entry: entry, fileName: fileName))
        generatedCache[key] = image
        return image
    }

    func deleteGenerated(entry: UUID, fileName: String) {
        try? FileManager.default.removeItem(at: generatedURL(entry: entry, fileName: fileName))
        generatedCache["\(entry)/\(fileName)"] = nil
    }

    func hasThumbnail(_ id: UUID) -> Bool {
        FileManager.default.fileExists(atPath: folder(for: id).appending(path: "thumb.jpg").path)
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
    /// All tags in use, sorted.
    var allTags: [String] {
        Array(Set(entries.flatMap { $0.tags ?? [] })).sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    /// Changes tags without moving the entry in the list.
    func setTags(_ change: (inout [String]) -> Void, for ids: Set<UUID>) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        for id in ids {
            guard let i = entries.firstIndex(where: { $0.id == id }) else { continue }
            var tags = entries[i].tags ?? []
            change(&tags)
            var seen = Set<String>()
            tags = tags.map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }
            entries[i].tags = tags.isEmpty ? nil : tags
            if let data = try? encoder.encode(entries[i]) {
                try? data.write(to: folder(for: id).appending(path: "entry.json"), options: .atomic)
            }
        }
    }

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
