import AppKit
import SwiftUI

/// One dominant colour of an image.
struct PaletteColor: Identifiable, Hashable, Sendable {
    var id: String { hex }
    let red: Double, green: Double, blue: Double
    /// Share of the image, 0–1.
    let share: Double

    var hex: String {
        String(format: "#%02X%02X%02X", Int(red * 255), Int(green * 255), Int(blue * 255))
    }

    var color: Color { Color(red: red, green: green, blue: blue) }

    /// A plain colour name, e.g. "deep teal", "warm beige".
    var name: String { ColorPalette.name(red: red, green: green, blue: blue) }
}

/// Finds an image's dominant colours on device (k-means on a small copy). Nothing is uploaded.
enum ColorPalette {
    static func extract(from image: NSImage, count: Int = 6) -> [PaletteColor] {
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return [] }
        let side = 72
        guard let ctx = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return [] }
        ctx.interpolationQuality = .medium
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: side, height: side))
        guard let data = ctx.data else { return [] }
        let bytes = data.bindMemory(to: UInt8.self, capacity: side * side * 4)
        var pixels: [SIMD3<Double>] = []
        pixels.reserveCapacity(side * side)
        for i in 0..<(side * side) {
            let a = Double(bytes[i * 4 + 3]) / 255
            guard a > 0.5 else { continue }
            pixels.append(SIMD3(Double(bytes[i * 4]), Double(bytes[i * 4 + 1]), Double(bytes[i * 4 + 2])) / (255 * a))
        }
        return kMeans(pixels, k: count)
    }

    static func kMeans(_ pixels: [SIMD3<Double>], k: Int) -> [PaletteColor] {
        guard !pixels.isEmpty else { return [] }
        // Deterministic start: spread seeds across the brightness-sorted pixels.
        let sorted = pixels.sorted { ($0.x + $0.y + $0.z) < ($1.x + $1.y + $1.z) }
        var centers = (0..<k).map { sorted[min(sorted.count - 1, ($0 * 2 + 1) * sorted.count / (2 * k))] }
        var assignment = [Int](repeating: 0, count: pixels.count)
        for _ in 0..<12 {
            for (i, p) in pixels.enumerated() {
                var best = 0, bestDistance = Double.infinity
                for (c, center) in centers.enumerated() {
                    let d = p - center
                    let distance = (d * d).sum()
                    if distance < bestDistance { bestDistance = distance; best = c }
                }
                assignment[i] = best
            }
            var sums = [SIMD3<Double>](repeating: .zero, count: k), counts = [Int](repeating: 0, count: k)
            for (i, p) in pixels.enumerated() { sums[assignment[i]] += p; counts[assignment[i]] += 1 }
            for c in 0..<k where counts[c] > 0 { centers[c] = sums[c] / Double(counts[c]) }
        }
        var counts = [Int](repeating: 0, count: k)
        for a in assignment { counts[a] += 1 }
        var colors = (0..<k).filter { counts[$0] > 0 }.map {
            PaletteColor(red: centers[$0].x, green: centers[$0].y, blue: centers[$0].z, share: Double(counts[$0]) / Double(pixels.count))
        }
        // Merge near-duplicates (keeps the palette readable).
        var merged: [PaletteColor] = []
        for color in colors.sorted(by: { $0.share > $1.share }) {
            if let i = merged.firstIndex(where: { abs($0.red - color.red) + abs($0.green - color.green) + abs($0.blue - color.blue) < 0.12 }) {
                let m = merged[i]
                merged[i] = PaletteColor(red: m.red, green: m.green, blue: m.blue, share: m.share + color.share)
            } else {
                merged.append(color)
            }
        }
        colors = merged.filter { $0.share >= 0.02 }
        return colors
    }

    static func name(red: Double, green: Double, blue: Double) -> String {
        let ns = NSColor(srgbRed: red, green: green, blue: blue, alpha: 1)
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        ns.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        if b < 0.12 { return "near black" }
        if s < 0.12 {
            switch b {
            case ..<0.3: return "charcoal"
            case ..<0.55: return "gray"
            case ..<0.85: return "light gray"
            default: return "off-white"
            }
        }
        let hue = h * 360
        let base: String
        switch hue {
        case ..<15, 345...: base = "red"
        case ..<40: base = (s < 0.5 && b > 0.6) ? "beige" : (b < 0.55 ? "brown" : "orange")
        case ..<65: base = b < 0.5 ? "olive" : "yellow"
        case ..<160: base = "green"
        case ..<195: base = "teal"
        case ..<250: base = "blue"
        case ..<290: base = "purple"
        default: base = "pink"
        }
        let tone: String
        if b < 0.35 { tone = "deep " }
        else if s < 0.35 { tone = b > 0.75 ? "pale " : "muted " }
        else if b > 0.85 && s > 0.7 { tone = "vivid " }
        else { tone = "" }
        let warmth = (base == "beige" || base == "brown") && hue < 30 ? "warm " : ""
        return tone + warmth + base
    }

    /// "deep teal (#1F4E5A, 34%), warm beige (#D8C3A5, 22%), …"
    static func describe(_ colors: [PaletteColor]) -> String {
        colors.map { "\($0.name) (\($0.hex), \(Int(($0.share * 100).rounded()))%)" }.joined(separator: ", ")
    }
}
