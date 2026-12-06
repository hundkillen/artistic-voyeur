import CoreGraphics
import Foundation

/// On-device checks for depth-map references: does an image look like one, which way round is it,
/// and which limbs reach toward or away from the camera.
enum DepthMap {
    struct Reading: Sendable {
        /// Grey, smooth and without texture: very likely a depth map.
        var looksLikeDepthMap: Bool
        /// true when brighter means closer (the usual convention).
        var nearIsBright: Bool
        /// Luminance 0…1 on a small grid, row 0 at the top.
        var grid: [[Double]]
    }

    static let gridSize = 96

    static func read(_ image: CGImage) -> Reading? {
        let n = gridSize
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(data: nil, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4,
                                  space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else { return nil }
        ctx.interpolationQuality = .medium
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: n, height: n))
        guard let data = ctx.data else { return nil }
        let px = data.bindMemory(to: UInt8.self, capacity: n * n * 4)

        var grid = Array(repeating: Array(repeating: 0.0, count: n), count: n)
        var saturation = 0.0
        for y in 0..<n {
            for x in 0..<n {
                let o = (y * n + x) * 4
                let r = Double(px[o]) / 255, g = Double(px[o + 1]) / 255, b = Double(px[o + 2]) / 255
                saturation += max(r, g, b) - min(r, g, b)
                // CGContext memory is top row first.
                grid[y][x] = 0.299 * r + 0.587 * g + 0.114 * b
            }
        }
        saturation /= Double(n * n)

        // Texture: how much each pixel differs from its neighbours' average (photos are busy, depth maps smooth).
        var texture = 0.0
        for y in 1..<(n - 1) {
            for x in 1..<(n - 1) {
                let avg = (grid[y - 1][x] + grid[y + 1][x] + grid[y][x - 1] + grid[y][x + 1]) / 4
                texture += abs(grid[y][x] - avg)
            }
        }
        texture /= Double((n - 2) * (n - 2))

        // Polarity: the frame's edges are usually background, i.e. far away. If the edges sit nearer the dark
        // end of the range, brighter means closer (the usual convention); if they're near the bright end, it's inverted.
        let edge = n / 12
        var border: [Double] = []
        for y in 0..<n {
            for x in 0..<n where x < edge || y < edge || x >= n - edge || y >= n - edge { border.append(grid[y][x]) }
        }
        let sorted = grid.flatMap { $0 }.sorted()
        let low = sorted[sorted.count / 20], high = sorted[sorted.count * 19 / 20]
        let borderMean = border.reduce(0, +) / Double(max(border.count, 1))
        let nearIsBright = (borderMean - low) <= (high - borderMean)

        return Reading(looksLikeDepthMap: saturation < 0.035 && texture < 0.012,
                       nearIsBright: nearIsBright, grid: grid)
    }

    /// Nearness 0…1 (1 = closest) at a normalized point (top-left origin), averaged over a small patch.
    static func nearness(_ reading: Reading, at point: CGPoint) -> Double {
        let n = gridSize
        let cx = min(max(Int(point.x * Double(n)), 0), n - 1), cy = min(max(Int(point.y * Double(n)), 0), n - 1)
        var sum = 0.0, count = 0.0
        for y in max(cy - 1, 0)...min(cy + 1, n - 1) {
            for x in max(cx - 1, 0)...min(cx + 1, n - 1) { sum += reading.grid[y][x]; count += 1 }
        }
        let value = sum / count
        return reading.nearIsBright ? value : 1 - value
    }

    /// Which limbs reach toward or away from the camera, compared with the torso.
    static func limbDepth(_ reading: Reading, pose: PoseData) -> [String: LimbDepth] {
        let torsoJoints = ["leftShoulder", "rightShoulder", "leftHip", "rightHip"].compactMap { pose.joints[$0] }
        guard torsoJoints.count >= 2 else { return [:] }
        let torso = torsoJoints.map { nearness(reading, at: $0) }.reduce(0, +) / Double(torsoJoints.count)
        let ends = ["leftArm": "leftWrist", "rightArm": "rightWrist", "leftLeg": "leftAnkle", "rightLeg": "rightAnkle"]
        var result: [String: LimbDepth] = [:]
        for (limb, joint) in ends {
            guard let point = pose.joints[joint] else { continue }
            let diff = nearness(reading, at: point) - torso
            // Legs stand on the floor, which often gets lighter toward the camera; ask for a bigger gap.
            let threshold = limb.hasSuffix("Leg") ? 0.1 : 0.06
            if diff > threshold { result[limb] = .toward } else if diff < -threshold { result[limb] = .away }
        }
        return result
    }
}
