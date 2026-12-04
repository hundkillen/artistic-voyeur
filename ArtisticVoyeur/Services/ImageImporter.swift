import AppKit
import UniformTypeIdentifiers

/// Gets image data out of the clipboard and drag-and-drop.
enum ImageImporter {
    enum Source {
        case file(URL)
        case data(Data, name: String?)
    }

    // MARK: Clipboard

    static func clipboardSource(_ pasteboard: NSPasteboard = .general) -> Source? {
        // A copied image file (e.g. from Finder) comes first: its pasteboard also holds the file's icon.
        let options: [NSPasteboard.ReadingOptionKey: Any] = [
            .urlReadingFileURLsOnly: true,
            .urlReadingContentsConformToTypes: [UTType.image.identifier],
        ]
        if let url = (pasteboard.readObjects(forClasses: [NSURL.self], options: options) as? [URL])?.first {
            return .file(url)
        }
        for type in pasteboard.types ?? [] {
            guard let uti = UTType(type.rawValue), uti.conforms(to: .image),
                  let data = pasteboard.data(forType: type)
            else { continue }
            return .data(data, name: nil)
        }
        return nil
    }

    static var clipboardHasImage: Bool { clipboardSource() != nil }

    // MARK: Drag and drop

    static let dropTypes: [UTType] = [.fileURL, .image, .url]

    static func source(from providers: [NSItemProvider]) async -> Source? {
        for provider in providers {
            if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier),
               let url = await loadURL(provider), url.isFileURL {
                return .file(url)
            }
            if let type = provider.registeredTypeIdentifiers.first(where: { UTType($0)?.conforms(to: .image) == true }),
               let data = await loadData(provider, type: type) {
                return .data(data, name: provider.suggestedName)
            }
            // An image dragged from a browser may only carry its web address.
            if provider.canLoadObject(ofClass: URL.self), let url = await loadURL(provider),
               url.scheme == "https" || url.scheme == "http",
               let (data, _) = try? await URLSession.shared.data(from: url) {
                return .data(data, name: url.lastPathComponent)
            }
        }
        return nil
    }

    private static func loadURL(_ provider: NSItemProvider) async -> URL? {
        await withCheckedContinuation { continuation in
            _ = provider.loadObject(ofClass: URL.self) { url, _ in continuation.resume(returning: url) }
        }
    }

    private static func loadData(_ provider: NSItemProvider, type: String) async -> Data? {
        await withCheckedContinuation { continuation in
            _ = provider.loadDataRepresentation(forTypeIdentifier: type) { data, _ in
                continuation.resume(returning: data)
            }
        }
    }
}
