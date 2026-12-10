import Foundation
import Observation

/// Images collected one by one from the browser ("Add to Style Collection" in the Chrome extension) for
/// Make a Style from Images. Only addresses are kept (style-collection.json) until used or cleared.
@MainActor
@Observable
final class StyleCollection {
    static let shared = StyleCollection()
    private static let fileName = "style-collection.json"

    struct Item: Codable, Hashable {
        var image: URL
        var page: URL?
    }

    private(set) var items: [Item] = [] {
        didSet { AppFiles.save(items, to: Self.fileName) }
    }

    private init() {
        items = AppFiles.load([Item].self, from: Self.fileName) ?? []
    }

    /// Adds an image address; false when it's already there.
    @discardableResult
    func add(_ image: URL, page: URL?) -> Bool {
        guard !items.contains(where: { $0.image == image }) else { return false }
        items.append(Item(image: image, page: page))
        return true
    }

    func remove(_ image: URL) {
        items.removeAll { $0.image == image }
    }

    func clear() { items = [] }
}
