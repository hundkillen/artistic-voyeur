import AppKit
import ImageIO
import UniformTypeIdentifiers

enum ImageLoadError: LocalizedError {
    case unreadable
    case noImageFound

    var errorDescription: String? {
        switch self {
        case .unreadable: "That file isn't an image Artistic Voyeur can read"
        case .noImageFound: "There's no image on the clipboard"
        }
    }

    var recoverySuggestion: String? {
        switch self {
        case .unreadable: "Try a JPEG, PNG, HEIC, WebP or TIFF image."
        case .noImageFound: "Copy an image (or an image file in Finder) and paste again."
        }
    }
}

/// Decodes, downscales and re-encodes images for sending to a provider.
enum ImageProcessor {
    /// Longest side, in pixels, of the image sent to the model.
    static let maxLongSide = 2000
    static let jpegQuality = 0.85

    static func load(url: URL) throws -> LoadedImage {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url) else { throw ImageLoadError.unreadable }
        return try load(data: data, name: url.lastPathComponent)
    }

    static func load(data: Data, name: String?) throws -> LoadedImage {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              CGImageSourceGetCount(source) > 0
        else { throw ImageLoadError.unreadable }

        // Original size, corrected for EXIF rotation.
        let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] ?? [:]
        var width = props[kCGImagePropertyPixelWidth] as? Int ?? 0
        var height = props[kCGImagePropertyPixelHeight] as? Int ?? 0
        if let orientation = props[kCGImagePropertyOrientation] as? UInt32, (5...8).contains(orientation) {
            swap(&width, &height)
        }

        let longSide = max(width, height)
        let target = longSide > 0 ? min(maxLongSide, longSide) : maxLongSide
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: target,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        guard let scaled = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            throw ImageLoadError.unreadable
        }
        if width == 0 || height == 0 { width = scaled.width; height = scaled.height }

        let flattened = flattenOnWhite(scaled) ?? scaled
        guard let jpeg = encodeJPEG(flattened) else { throw ImageLoadError.unreadable }

        return LoadedImage(
            preview: NSImage(cgImage: scaled, size: NSSize(width: scaled.width, height: scaled.height)),
            encoded: EncodedImage(data: jpeg, mediaType: "image/jpeg"),
            pixelWidth: width,
            pixelHeight: height,
            sourceName: name
        )
    }

    /// JPEG has no transparency; draw onto white so transparent areas don't turn black.
    private static func flattenOnWhite(_ image: CGImage) -> CGImage? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(
                data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0,
                space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
              )
        else { return nil }
        let rect = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        ctx.setFillColor(CGColor(gray: 1, alpha: 1))
        ctx.fill(rect)
        ctx.interpolationQuality = .high
        ctx.draw(image, in: rect)
        return ctx.makeImage()
    }

    private static func encodeJPEG(_ image: CGImage) -> Data? {
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else {
            return nil
        }
        CGImageDestinationAddImage(dest, image, [kCGImageDestinationLossyCompressionQuality: jpegQuality] as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return data as Data
    }
}
