import AppKit
import Observation

/// Pictures you give mods to use instead of their icon. Each is a centered square crop, 256 px, saved as
/// `ModThumbnails/<mod id>.png` in Application Support. They stay on this Mac and are never sent to the AI.
@MainActor
@Observable
final class ModThumbnails {
    static let shared = ModThumbnails()
    static let folderName = "ModThumbnails"
    static let side = 256

    /// Bumped on every change so views showing thumbnails redraw.
    private(set) var revision = 0
    @ObservationIgnored private var cache: [UUID: NSImage] = [:]
    @ObservationIgnored private var missing: Set<UUID> = []

    static var directory: URL {
        let dir = AppFiles.directory.appending(path: folderName, directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func url(for id: UUID) -> URL { Self.directory.appending(path: "\(id.uuidString).png") }

    func image(for id: UUID) -> NSImage? {
        _ = revision
        if let image = cache[id] { return image }
        guard !missing.contains(id) else { return nil }
        guard let image = NSImage(contentsOf: url(for: id)) else { missing.insert(id); return nil }
        cache[id] = image
        return image
    }

    func has(_ id: UUID) -> Bool { image(for: id) != nil }

    /// Crops, shrinks and saves a picture as the mod's thumbnail. Returns false if it isn't a readable image.
    @discardableResult
    func set(_ image: NSImage, for id: UUID) -> Bool {
        guard let png = Self.squarePNG(from: image) else { return false }
        do {
            try png.write(to: url(for: id), options: .atomic)
        } catch {
            return false
        }
        cache[id] = NSImage(data: png)
        missing.remove(id)
        revision += 1
        return true
    }

    @discardableResult
    func set(_ data: Data, for id: UUID) -> Bool {
        guard let image = NSImage(data: data) else { return false }
        return set(image, for: id)
    }

    /// Pastes the image on the clipboard. Returns false if there is none.
    @discardableResult
    func paste(for id: UUID) -> Bool {
        guard let image = NSImage(pasteboard: .general) else { return false }
        return set(image, for: id)
    }

    func remove(_ id: UUID) {
        try? FileManager.default.removeItem(at: url(for: id))
        cache[id] = nil
        missing.insert(id)
        revision += 1
    }

    /// After Import Settings replaced the files.
    func reload() {
        cache = [:]
        missing = []
        revision += 1
    }

    static var clipboardHasImage: Bool {
        NSPasteboard.general.canReadObject(forClasses: [NSImage.self], options: nil)
    }

    /// A centered square crop at `side` px, as PNG.
    static func squarePNG(from image: NSImage) -> Data? {
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let edge = min(cg.width, cg.height)
        guard edge > 0,
              let cropped = cg.cropping(to: CGRect(x: (cg.width - edge) / 2, y: (cg.height - edge) / 2, width: edge, height: edge)),
              let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        context.interpolationQuality = .high
        context.draw(cropped, in: CGRect(x: 0, y: 0, width: side, height: side))
        guard let result = context.makeImage() else { return nil }
        return NSBitmapImageRep(cgImage: result).representation(using: .png, properties: [:])
    }

    /// A round copy at a fixed point size, for places that can't clip (menus).
    static func round(_ image: NSImage, points: CGFloat) -> NSImage {
        NSImage(size: NSSize(width: points, height: points), flipped: false) { rect in
            NSBezierPath(ovalIn: rect).addClip()
            image.draw(in: rect)
            return true
        }
    }
}
