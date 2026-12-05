import AppKit
import Observation

/// Your saved characters (characters.json) and their thumbnails (Characters/<id>.jpg).
@MainActor
@Observable
final class CharacterStore {
    private static let fileName = "characters.json"

    var characters: [SavedCharacter] {
        didSet { AppFiles.save(characters, to: Self.fileName) }
    }

    init() {
        characters = AppFiles.load([SavedCharacter].self, from: Self.fileName) ?? []
    }

    private static var folder: URL {
        let dir = AppFiles.directory.appending(path: "Characters", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    func add(_ character: SavedCharacter, thumbnail: NSImage? = nil) {
        var character = character
        if let thumbnail, let data = Self.jpeg(thumbnail, maxSide: 256) {
            let file = "\(character.id.uuidString).jpg"
            try? data.write(to: Self.folder.appending(path: file), options: .atomic)
            character.thumbFile = file
        }
        characters.append(character)
    }

    func update(_ character: SavedCharacter) {
        guard let i = characters.firstIndex(where: { $0.id == character.id }) else { return }
        characters[i] = character
    }

    func delete(_ id: SavedCharacter.ID) {
        if let file = characters.first(where: { $0.id == id })?.thumbFile {
            try? FileManager.default.removeItem(at: Self.folder.appending(path: file))
        }
        characters.removeAll { $0.id == id }
        thumbCache[id] = nil
    }

    @ObservationIgnored private var thumbCache: [SavedCharacter.ID: NSImage] = [:]

    func thumbnail(_ character: SavedCharacter) -> NSImage? {
        if let cached = thumbCache[character.id] { return cached }
        guard let file = character.thumbFile,
              let image = NSImage(contentsOf: Self.folder.appending(path: file)) else { return nil }
        thumbCache[character.id] = image
        return image
    }

    private static func jpeg(_ image: NSImage, maxSide: CGFloat) -> Data? {
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let scale = min(1, maxSide / CGFloat(max(cg.width, cg.height)))
        let size = CGSize(width: CGFloat(cg.width) * scale, height: CGFloat(cg.height) * scale)
        guard let ctx = CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8,
                                  bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        ctx.interpolationQuality = .high
        ctx.draw(cg, in: CGRect(origin: .zero, size: size))
        guard let scaled = ctx.makeImage() else { return nil }
        return NSBitmapImageRep(cgImage: scaled).representation(using: .jpeg, properties: [.compressionFactor: 0.85])
    }
}
