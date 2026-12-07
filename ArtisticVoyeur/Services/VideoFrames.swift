import AppKit
import AVFoundation

/// Still frames from a video file, made on device with AVFoundation (nothing is uploaded or downloaded).
enum VideoFrames {
    struct Frame: Sendable {
        var jpeg: Data
        /// Where in the clip, in seconds.
        var time: Double
    }

    static let frameCountKey = "videoFrameCount"
    static let frameCountChoices = [4, 6, 8, 10, 12, 16, 20]

    /// `count` frames spread evenly over the clip (skipping the very first and last moments, which are often
    /// black or a fade). Frames are at most 2048px on the long side.
    static func extract(from url: URL, count: Int) async throws -> [Frame] {
        let asset = AVURLAsset(url: url)
        let duration = try await asset.load(.duration).seconds
        guard duration.isFinite, duration > 0 else { throw ImageLoadError.unreadable }
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 2048, height: 2048)
        let tolerance = CMTime(seconds: min(0.25, duration / Double(max(count, 1)) / 4), preferredTimescale: 600)
        generator.requestedTimeToleranceBefore = tolerance
        generator.requestedTimeToleranceAfter = tolerance

        let start = duration * 0.03, end = duration * 0.97
        let times: [Double] = count <= 1
            ? [duration / 2]
            : (0..<count).map { start + (end - start) * Double($0) / Double(count - 1) }
        var frames: [Frame] = []
        for time in times {
            try Task.checkCancellation()
            guard let (image, actual) = try? await generator.image(at: CMTime(seconds: time, preferredTimescale: 600)),
                  let jpeg = NSBitmapImageRep(cgImage: image).representation(using: .jpeg, properties: [.compressionFactor: 0.9])
            else { continue }
            frames.append(Frame(jpeg: jpeg, time: actual.seconds))
        }
        guard !frames.isEmpty else { throw ImageLoadError.unreadable }
        return frames
    }

    /// "0:04" or "1:02:03".
    static func timestamp(_ seconds: Double) -> String {
        let s = Int(seconds.rounded(.down))
        return s >= 3600
            ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60)
            : String(format: "%d:%02d", s / 60, s % 60)
    }
}
