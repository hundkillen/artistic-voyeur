import AppKit

/// Image bytes ready to send to a provider (already downscaled and re-encoded).
struct EncodedImage: Sendable {
    let data: Data
    let mediaType: String

    var base64: String { data.base64EncodedString() }
    var dataURL: String { "data:\(mediaType);base64,\(base64)" }
}

/// The image currently being worked on.
struct LoadedImage: Identifiable, @unchecked Sendable {
    let id = UUID()
    /// Display copy (at most the encoded size).
    let preview: NSImage
    let encoded: EncodedImage
    /// Good-quality copy kept in History (JPEG, at most 4096px).
    let archive: Data
    /// Size of the original image, in pixels, upright.
    let pixelWidth: Int
    let pixelHeight: Int
    let sourceName: String?
    /// Camera settings from the file's EXIF, when it has them.
    var camera: CameraInfo? = nil

    var aspectRatio: AspectRatio { AspectRatio(width: pixelWidth, height: pixelHeight) }
}

/// A simplified aspect ratio such as 16:9, snapped to a common ratio when close.
struct AspectRatio: Sendable, CustomStringConvertible {
    let width: Int
    let height: Int

    init(width: Int, height: Int) {
        guard width > 0, height > 0 else { self.width = 1; self.height = 1; return }
        let common: [(Int, Int)] = [
            (1, 1), (5, 4), (4, 5), (4, 3), (3, 4), (3, 2), (2, 3),
            (16, 10), (10, 16), (16, 9), (9, 16), (21, 9), (9, 21), (2, 1), (1, 2), (3, 1),
        ]
        let actual = Double(width) / Double(height)
        let best = common.min { abs(Double($0.0) / Double($0.1) - actual) < abs(Double($1.0) / Double($1.1) - actual) }!
        func gcd(_ a: Int, _ b: Int) -> Int { b == 0 ? a : gcd(b, a % b) }
        let d = gcd(width, height)
        let exact = (width / d, height / d)
        if abs(Double(best.0) / Double(best.1) - actual) / actual >= 0.03, max(exact.0, exact.1) <= 32 {
            // An unusual but simple ratio (e.g. 7:5): keep it exactly.
            self.width = exact.0
            self.height = exact.1
        } else {
            self.width = best.0
            self.height = best.1
        }
    }

    var description: String { "\(width):\(height)" }

    var orientation: String {
        width == height ? "square" : (width > height ? "landscape" : "portrait")
    }
}
