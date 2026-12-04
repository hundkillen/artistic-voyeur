import AppKit
import ImageIO
import UniformTypeIdentifiers

/// Reads and writes Character Card PNGs: the card JSON is stored base64-encoded in a
/// tEXt chunk with keyword "chara" (SillyTavern / Chub format). Chunks are written by hand,
/// because ImageIO may drop custom text chunks.
enum CharacterCardPNG {
    enum CardError: LocalizedError {
        case encodeFailed
        var errorDescription: String? { "Couldn't create the PNG" }
    }

    // MARK: Writing

    /// PNG of the image (optionally center-cropped to 2:3, at most 1536px tall) with the card embedded.
    static func makePNG(imageData: Data, card: [String: Any], cropToPortrait: Bool) throws -> Data {
        guard let source = CGImageSourceCreateWithData(imageData as CFData, nil),
              let full = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceCreateThumbnailWithTransform: true,
                  kCGImageSourceThumbnailMaxPixelSize: 2048,
              ] as CFDictionary)
        else { throw CardError.encodeFailed }

        var image = full
        if cropToPortrait, let cropped = portraitCrop(full) { image = cropped }

        let png = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(png, UTType.png.identifier as CFString, 1, nil) else {
            throw CardError.encodeFailed
        }
        CGImageDestinationAddImage(dest, image, nil)
        guard CGImageDestinationFinalize(dest) else { throw CardError.encodeFailed }

        let json = try JSONSerialization.data(withJSONObject: card, options: [.sortedKeys])
        return insertTextChunk(into: png as Data, keyword: "chara", text: json.base64EncodedString())
    }

    /// 2:3 portrait crop, biased toward the top (where faces usually are).
    private static func portraitCrop(_ image: CGImage) -> CGImage? {
        let w = Double(image.width), h = Double(image.height)
        if w / h > 2.0 / 3.0 {
            let newW = h * 2 / 3
            return image.cropping(to: CGRect(x: (w - newW) / 2, y: 0, width: newW, height: h))
        } else {
            let newH = w * 3 / 2
            return image.cropping(to: CGRect(x: 0, y: (h - newH) * 0.2, width: w, height: newH))
        }
    }

    static func insertTextChunk(into png: Data, keyword: String, text: String) -> Data {
        var body = Data(keyword.utf8)
        body.append(0)
        body.append(Data(text.utf8))
        var chunk = Data()
        chunk.append(bigEndian(UInt32(body.count)))
        let typeAndBody = Data("tEXt".utf8) + body
        chunk.append(typeAndBody)
        chunk.append(bigEndian(crc32(typeAndBody)))

        // Insert right before IEND (the last 12 bytes of a well-formed PNG).
        var out = png
        if let iend = chunkOffsets(png).last(where: { $0.type == "IEND" })?.offset {
            out.insert(contentsOf: chunk, at: iend)
        } else {
            out.append(chunk)
        }
        return out
    }

    // MARK: Reading

    /// The card JSON from a PNG, preferring a chara_card_v2 / v3 chunk. nil when there's none.
    static func readCard(from png: Data) -> [String: Any]? {
        var found: [[String: Any]] = []
        for chunk in chunkOffsets(png) where chunk.type == "tEXt" {
            let body = png.subdata(in: (chunk.offset + 8)..<(chunk.offset + 8 + chunk.length))
            guard let zero = body.firstIndex(of: 0) else { continue }
            let keyword = String(decoding: body[body.startIndex..<zero], as: UTF8.self).lowercased()
            guard keyword == "chara" || keyword == "ccv3" else { continue }
            let value = body[(zero + 1)...]
            guard let decoded = Data(base64Encoded: Data(value), options: .ignoreUnknownCharacters),
                  let json = try? JSONSerialization.jsonObject(with: decoded) as? [String: Any]
            else { continue }
            found.append(json)
        }
        return found.first { ($0["spec"] as? String)?.hasPrefix("chara_card") == true } ?? found.first
    }

    // MARK: PNG plumbing

    private struct Chunk { let offset: Int; let length: Int; let type: String }

    private static func chunkOffsets(_ png: Data) -> [Chunk] {
        let signature: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]
        guard png.count > 8, Array(png.prefix(8)) == signature else { return [] }
        var chunks: [Chunk] = []
        var pos = png.startIndex + 8
        while pos + 12 <= png.endIndex {
            let length = Int(png[pos]) << 24 | Int(png[pos + 1]) << 16 | Int(png[pos + 2]) << 8 | Int(png[pos + 3])
            let type = String(decoding: png[(pos + 4)..<(pos + 8)], as: UTF8.self)
            guard length >= 0, pos + 12 + length <= png.endIndex else { break }
            chunks.append(Chunk(offset: pos - png.startIndex, length: length, type: type))
            pos += 12 + length
            if type == "IEND" { break }
        }
        return chunks
    }

    private static func bigEndian(_ value: UInt32) -> Data {
        withUnsafeBytes(of: value.bigEndian) { Data($0) }
    }

    private static let crcTable: [UInt32] = (0..<256).map { n in
        var c = UInt32(n)
        for _ in 0..<8 { c = (c & 1) != 0 ? 0xEDB88320 ^ (c >> 1) : c >> 1 }
        return c
    }

    static func crc32(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFF_FFFF
        for byte in data { crc = crcTable[Int((crc ^ UInt32(byte)) & 0xFF)] ^ (crc >> 8) }
        return crc ^ 0xFFFF_FFFF
    }
}
