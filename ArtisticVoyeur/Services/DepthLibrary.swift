import AppKit
import Foundation
import ImageIO
import Observation
import UniformTypeIdentifiers

/// A folder of depth maps made on this Mac, with a small index (depth-index.json) of where each came from.
/// Folders are remembered with security-scoped bookmarks. Nothing here is ever uploaded.
@MainActor
@Observable
final class DepthLibrary {
    static let shared = DepthLibrary()

    struct Item: Identifiable, Codable, Hashable, Sendable {
        var id = UUID()
        /// File name of the map inside the library folder.
        var file: String
        var sourceName: String?
        /// Full path of the source photo (to skip it next time and show it on hover).
        var sourcePath: String?
        var sourceModified: Date?
        var created = Date()
    }

    struct Run: Equatable {
        var total = 0
        var done = 0
        var made = 0
        var skipped = 0
        var failed = 0
        var current: String?
        var currentImage: CGImage?
        var isFinished = false

        static func == (a: Run, b: Run) -> Bool {
            a.total == b.total && a.done == b.done && a.current == b.current && a.isFinished == b.isFinished
        }
    }

    private(set) var folder: URL?
    private(set) var items: [Item] = []
    private(set) var run: Run?
    var isRunning: Bool { task != nil }

    private var task: Task<Void, Never>?
    private static let folderKey = "depthLibraryBookmark"
    private static let sourcesKey = "depthSourceBookmarks"
    private static let indexName = "depth-index.json"

    private init() {
        if let data = UserDefaults.standard.data(forKey: Self.folderKey), let url = Self.resolve(data) {
            folder = url
            loadIndex()
        }
    }

    // MARK: Folders

    /// Asks where depth maps are saved (once; can be changed).
    @discardableResult
    func chooseFolder() -> Bool {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Use This Folder"
        panel.message = "Choose (or create) a folder for your depth maps, e.g. “Depth Maps”."
        guard panel.runModal() == .OK, let url = panel.url,
              let bookmark = try? url.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil)
        else { return false }
        UserDefaults.standard.set(bookmark, forKey: Self.folderKey)
        folder = url
        loadIndex()
        return true
    }

    private static func resolve(_ data: Data) -> URL? {
        var stale = false
        guard let url = try? URL(resolvingBookmarkData: data, options: .withSecurityScope, relativeTo: nil, bookmarkDataIsStale: &stale)
        else { return nil }
        return url
    }

    /// Runs `body` with access to the library folder.
    func withFolder<T>(_ body: (URL) throws -> T) rethrows -> T? {
        guard let folder else { return nil }
        let scoped = folder.startAccessingSecurityScopedResource()
        defer { if scoped { folder.stopAccessingSecurityScopedResource() } }
        return try body(folder)
    }

    func url(for item: Item) -> URL? { folder?.appending(path: item.file) }

    // MARK: Index

    private func loadIndex() {
        items = withFolder { folder -> [Item] in
            guard let data = try? Data(contentsOf: folder.appending(path: Self.indexName)) else { return [] }
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            let list = (try? decoder.decode([Item].self, from: data)) ?? []
            // Drop entries whose map was deleted in Finder.
            return list.filter { FileManager.default.fileExists(atPath: folder.appending(path: $0.file).path(percentEncoded: false)) }
        } ?? []
    }

    private func saveIndex() {
        withFolder { folder in
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            if let data = try? encoder.encode(items) { try? data.write(to: folder.appending(path: Self.indexName), options: .atomic) }
        }
    }

    // MARK: Making maps

    static func imageURLs(in folder: URL, recursive: Bool) -> [URL] {
        let fm = FileManager.default
        let keys: [URLResourceKey] = [.contentTypeKey, .isRegularFileKey]
        var urls: [URL] = []
        if recursive {
            let enumerator = fm.enumerator(at: folder, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles, .skipsPackageDescendants])
            while let url = enumerator?.nextObject() as? URL { urls.append(url) }
        } else {
            urls = (try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles])) ?? []
        }
        return urls
            .filter { (try? $0.resourceValues(forKeys: [.contentTypeKey]).contentType?.conforms(to: .image)) == true }
            .filter { !$0.lastPathComponent.hasSuffix("-depth.png") }
            .sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
    }

    /// Makes depth maps for every image in `source` (on this Mac), skipping ones already done.
    func makeMaps(from source: URL, recursive: Bool) {
        guard !isRunning, folder != nil, DepthModelStore.shared.isReady else { return }
        if let bookmark = try? source.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil) {
            var sources = UserDefaults.standard.dictionary(forKey: Self.sourcesKey) as? [String: Data] ?? [:]
            sources[source.path(percentEncoded: false)] = bookmark
            UserDefaults.standard.set(sources, forKey: Self.sourcesKey)
        }
        TaskSound.shared.begin()
        task = Task { [weak self] in
            guard let self else { TaskSound.shared.end(succeeded: nil); return }
            let scoped = source.startAccessingSecurityScopedResource()
            defer {
                TaskSound.shared.end(succeeded: Task.isCancelled ? nil : true)
                if scoped { source.stopAccessingSecurityScopedResource() }
                self.run?.isFinished = true
                self.run?.current = nil
                self.task = nil
            }
            let urls = Self.imageURLs(in: source, recursive: recursive)
            run = Run(total: urls.count)
            for url in urls {
                if Task.isCancelled { break }
                let path = url.path(percentEncoded: false)
                let modified = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
                if let existing = items.first(where: { $0.sourcePath == path }),
                   existing.sourceModified == modified, withFolder({ FileManager.default.fileExists(atPath: $0.appending(path: existing.file).path(percentEncoded: false)) }) == true {
                    run?.skipped += 1
                    run?.done += 1
                    continue
                }
                run?.current = url.lastPathComponent
                do {
                    guard let image = Self.upright(url, maxSide: 2048) else { throw DepthEstimatorError.failed }
                    run?.currentImage = image
                    let map = try await DepthEstimator.depthMap(for: image, maxSide: 1536)
                    guard let png = ReferenceVision.pngData(map) else { throw DepthEstimatorError.failed }
                    try add(png: png, sourceName: url.lastPathComponent, sourcePath: path, sourceModified: modified)
                    run?.made += 1
                } catch {
                    run?.failed += 1
                }
                run?.done += 1
            }
        }
    }

    func stop() { task?.cancel() }
    func dismissRun() { if !isRunning { run = nil } }

    /// Saves a map into the folder and the index (replacing an older map of the same source).
    private func add(png: Data, sourceName: String?, sourcePath: String?, sourceModified: Date?) throws {
        try withFolder { folder in
            let fm = FileManager.default
            if let sourcePath, let old = items.firstIndex(where: { $0.sourcePath == sourcePath }) {
                try? fm.removeItem(at: folder.appending(path: items[old].file))
                items.remove(at: old)
            }
            let base = ((sourceName ?? "Depth") as NSString).deletingPathExtension
            var name = "\(base)-depth.png"
            var n = 2
            while fm.fileExists(atPath: folder.appending(path: name).path(percentEncoded: false)) {
                name = "\(base) \(n)-depth.png"
                n += 1
            }
            try png.write(to: folder.appending(path: name), options: .atomic)
            items.append(Item(file: name, sourceName: sourceName, sourcePath: sourcePath, sourceModified: sourceModified))
        }
        saveIndex()
    }

    enum SaveResult { case saved, alreadyThere, cancelled, failed }

    /// Saves one map made elsewhere in the app (at Analyze or on a reference). Asks for the library folder the
    /// first time; an identical map from the same source is not saved twice.
    func save(png: Data, sourceName: String?) -> SaveResult {
        if folder == nil, !chooseFolder() { return .cancelled }
        let duplicate = items.contains { item in
            item.sourceName == sourceName && withFolder({ (try? Data(contentsOf: $0.appending(path: item.file))) == png }) == true
        }
        if duplicate { return .alreadyThere }
        do {
            try add(png: png, sourceName: sourceName, sourcePath: nil, sourceModified: nil)
            return .saved
        } catch {
            return .failed
        }
    }

    /// Copies depth PNGs you already have into the library.
    func importMaps() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = true
        panel.message = "Choose depth maps to add to the library."
        guard panel.runModal() == .OK else { return }
        for url in panel.urls {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            guard let image = Self.upright(url, maxSide: 4096), let png = ReferenceVision.pngData(image) else { continue }
            try? add(png: png, sourceName: url.lastPathComponent, sourcePath: nil, sourceModified: nil)
        }
    }

    /// Moves maps to the Trash (so it can be undone in Finder).
    func delete(_ ids: Set<Item.ID>) {
        withFolder { folder in
            for item in items where ids.contains(item.id) {
                try? FileManager.default.trashItem(at: folder.appending(path: item.file), resultingItemURL: nil)
            }
        }
        items.removeAll { ids.contains($0.id) }
        saveIndex()
    }

    func reveal(_ ids: Set<Item.ID>) {
        let urls = items.filter { ids.contains($0.id) }.compactMap(url(for:))
        withFolder { _ in NSWorkspace.shared.activateFileViewerSelecting(urls) }
    }

    func pngData(_ item: Item) -> Data? {
        withFolder { folder in try? Data(contentsOf: folder.appending(path: item.file)) } ?? nil
    }

    // MARK: Thumbnails

    nonisolated static func upright(_ url: URL, maxSide: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxSide,
        ] as CFDictionary)
    }

    private let cache = NSCache<NSString, CGImage>()

    func thumbnail(_ item: Item, side: Int = 360) -> CGImage? {
        let key = "map:\(item.file)" as NSString
        if let hit = cache.object(forKey: key) { return hit }
        let image = withFolder { Self.upright($0.appending(path: item.file), maxSide: side) } ?? nil
        if let image { cache.setObject(image, forKey: key) }
        return image
    }

    /// The source photo, if it's still there and its folder was used here before.
    func sourceThumbnail(_ item: Item, side: Int = 240) -> CGImage? {
        guard let path = item.sourcePath else { return nil }
        let key = "src:\(path)" as NSString
        if let hit = cache.object(forKey: key) { return hit }
        let sources = UserDefaults.standard.dictionary(forKey: Self.sourcesKey) as? [String: Data] ?? [:]
        guard let (_, bookmark) = sources.first(where: { path.hasPrefix($0.key) }), let root = Self.resolve(bookmark) else { return nil }
        let scoped = root.startAccessingSecurityScopedResource()
        defer { if scoped { root.stopAccessingSecurityScopedResource() } }
        guard let image = Self.upright(URL(fileURLWithPath: path), maxSide: side) else { return nil }
        cache.setObject(image, forKey: key)
        return image
    }
}
