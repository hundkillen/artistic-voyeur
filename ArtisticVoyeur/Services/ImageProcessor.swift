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
    /// Longest side of the copy kept in History.
    static let archiveLongSide = 4096

    static func load(url: URL) throws -> LoadedImage {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url) else { throw ImageLoadError.unreadable }
        return try load(data: data, name: url.lastPathComponent)
    }

    /// `originalSize` overrides the reported pixel size (used when reopening a History copy).
    static func load(data: Data, name: String?, originalSize: (Int, Int)? = nil) throws -> LoadedImage {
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

        // History copy: the original when it's already a small enough JPEG, otherwise up to 4096px.
        let archive: Data
        let isJPEG = (CGImageSourceGetType(source) as String?) == UTType.jpeg.identifier
        if isJPEG && longSide > 0 && longSide <= archiveLongSide {
            archive = data
        } else if longSide <= maxLongSide {
            archive = encodeJPEG(flattened, quality: 0.92) ?? jpeg
        } else {
            var big = options
            big[kCGImageSourceThumbnailMaxPixelSize] = min(archiveLongSide, longSide)
            let large = CGImageSourceCreateThumbnailAtIndex(source, 0, big as CFDictionary).flatMap { flattenOnWhite($0) ?? $0 }
            archive = large.flatMap { encodeJPEG($0, quality: 0.92) } ?? jpeg
        }

        if let originalSize { (width, height) = originalSize }

        return LoadedImage(
            preview: NSImage(cgImage: scaled, size: NSSize(width: scaled.width, height: scaled.height)),
            encoded: EncodedImage(data: jpeg, mediaType: "image/jpeg"),
            archive: archive,
            pixelWidth: width,
            pixelHeight: height,
            sourceName: name,
            camera: CameraInfo(properties: props)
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

    /// A smaller copy for requests that send many images at once (e.g. Make a Style from Images).
    static func encoded(_ data: Data, maxSide: Int) -> EncodedImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxSide,
        ]
        guard let scaled = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
              let jpeg = encodeJPEG(flattenOnWhite(scaled) ?? scaled)
        else { return nil }
        return EncodedImage(data: jpeg, mediaType: "image/jpeg")
    }

    /// A small JPEG for the History sidebar.
    static func thumbnailJPEG(from data: Data, maxSide: Int = 256) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxSide,
        ]
        guard let thumb = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return encodeJPEG(thumb, quality: 0.8)
    }

    private static func encodeJPEG(_ image: CGImage, quality: Double = jpegQuality) -> Data? {
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else {
            return nil
        }
        CGImageDestinationAddImage(dest, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return data as Data
    }
}
