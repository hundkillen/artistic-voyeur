import CoreGraphics
import Foundation
import Vision

/// A starting point for the Face tab, read from a photo on this Mac (Apple Vision landmarks, no network). Only what
/// landmarks show fairly well is read: how open the eyes and mouth are, the corners of the mouth, and how the head
/// is tilted and turned. Brows, gaze, nod and mood are left for the user.
enum ExpressionReader {
    static func read(_ image: CGImage) async throws -> FaceExpression {
        let faces = try await DetectFaceLandmarksRequest().perform(on: image)
        guard let face = faces.max(by: { $0.boundingBox.width * $0.boundingBox.height < $1.boundingBox.width * $1.boundingBox.height }),
              let marks = face.landmarks
        else { throw FaceMeasure.Problem.noFace }
        let size = CGSize(width: image.width, height: image.height)
        func points(_ region: FaceObservation.Landmarks2D.Region) -> [CGPoint] {
            region.pointsInImageCoordinates(size, origin: .upperLeft)
        }
        // By side in the picture, so it doesn't matter whose left the landmarks mean.
        let eyes = [points(marks.leftEye), points(marks.rightEye)]
        let nose = points(marks.nose), outer = points(marks.outerLips), inner = points(marks.innerLips)
        guard eyes.allSatisfy({ $0.count >= 4 }), nose.count >= 3, outer.count >= 6 else { throw FaceMeasure.Problem.noFace }
        return try expression(eyes: eyes, nose: nose, outerLips: outer, innerLips: inner)
    }

    /// The arithmetic on its own (image coordinates, y down).
    static func expression(eyes: [[CGPoint]], nose: [CGPoint], outerLips: [CGPoint], innerLips: [CGPoint]) throws -> FaceExpression {
        func middle(_ list: [CGPoint]) -> CGPoint {
            let n = Double(max(list.count, 1))
            return CGPoint(x: list.map(\.x).reduce(0, +) / n, y: list.map(\.y).reduce(0, +) / n)
        }
        let sorted = eyes.sorted { middle($0).x < middle($1).x }
        guard sorted.count == 2 else { throw FaceMeasure.Problem.noFace }
        let a = middle(sorted[0]), b = middle(sorted[1])
        let pivot = CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
        let between = hypot(b.x - a.x, b.y - a.y)
        guard between > 8 else { throw FaceMeasure.Problem.noFace }
        let roll = atan2(b.y - a.y, b.x - a.x)
        func level(_ list: [CGPoint]) -> [CGPoint] {
            list.map { p in
                let dx = p.x - pivot.x, dy = p.y - pivot.y
                return CGPoint(x: dx * cos(-roll) - dy * sin(-roll), y: dx * sin(-roll) + dy * cos(-roll))
            }
        }
        func width(_ l: [CGPoint]) -> Double { (l.map(\.x).max() ?? 0) - (l.map(\.x).min() ?? 0) }
        func height(_ l: [CGPoint]) -> Double { (l.map(\.y).max() ?? 0) - (l.map(\.y).min() ?? 0) }
        func clamp(_ v: Double, _ low: Double = -1) -> Double { min(max(v, low), 1) }
        /// Small readings are noise: leave them at rest.
        func calm(_ v: Double, _ edge: Double) -> Double { abs(v) < edge ? 0 : (v * 20).rounded() / 20 }

        func open(_ eye: [CGPoint]) -> Double {
            let eye = level(eye)
            let r = height(eye) / max(width(eye), 1)
            if r < 0.13 { return -1 }
            if r < 0.24 { return -0.75 * (0.24 - r) / 0.11 }
            return r > 0.42 ? clamp((r - 0.42) / 0.15) : 0
        }
        var face = FaceExpression()
        // The eye on the picture's right is the subject's left.
        face.eyeLeft = calm(open(sorted[1]), 0.15)
        face.eyeRight = calm(open(sorted[0]), 0.15)
        // Landmarks seldom tell the two eyes apart well: only a clear wink counts.
        if abs(face.eyeLeft - face.eyeRight) < 0.6 {
            let both = calm((face.eyeLeft + face.eyeRight) / 2, 0.15)
            face.eyeLeft = both
            face.eyeRight = both
        }

        let lips = level(outerLips)
        let mouthWidth = max(width(lips), 1)
        if let left = lips.min(by: { $0.x < $1.x }), let right = lips.max(by: { $0.x < $1.x }) {
            let centre = (left.x + right.x) / 2
            let top = lips.filter { abs($0.x - centre) < mouthWidth * 0.2 }.map(\.y).min() ?? lips.map(\.y).min() ?? 0
            // On a resting mouth the corners sit about 0.13 mouth widths below the top of the upper lip.
            let rest = top + mouthWidth * 0.13
            face.mouthLeft = calm(clamp((rest - right.y) / (mouthWidth * 0.15)), 0.15)
            face.mouthRight = calm(clamp((rest - left.y) / (mouthWidth * 0.15)), 0.15)
            if abs(face.mouthLeft - face.mouthRight) < 0.35 {
                let both = calm((face.mouthLeft + face.mouthRight) / 2, 0.1)
                face.mouthLeft = both
                face.mouthRight = both
            }
        }
        if innerLips.count >= 3 {
            let gap = height(level(innerLips)) / mouthWidth
            face.mouthOpen = gap < 0.06 ? 0 : calm(clamp(gap / 0.6, 0), 0.05)
        }

        face.headTilt = calm(clamp(roll / FaceLayout.maxTilt), 0.15)
        // The nose moves away from the middle of the eyes when the head turns.
        let tip = level(nose).max { $0.y < $1.y } ?? .zero
        let offset = (middle(level(nose)).x * 0.5 + tip.x * 0.5) / between
        face.headTurn = calm(clamp(offset / 0.55), 0.12)
        return face
    }
}
