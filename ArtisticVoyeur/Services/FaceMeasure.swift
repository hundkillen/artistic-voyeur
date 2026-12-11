import CoreGraphics
import Foundation
import ImageIO
import Vision

/// Measures a face on this Mac (Apple Vision face landmarks, no network) and turns the proportions into
/// Face Code values. Only proportions that landmarks show reliably are set; the rest stay as they are.
enum FaceMeasure {
    enum Problem: LocalizedError {
        case noFace, turned, unreadable

        var errorDescription: String? {
            switch self {
            case .noFace: "No clear face found"
            case .turned: "The face is turned too far"
            case .unreadable: "Couldn't read the image"
            }
        }

        var recoverySuggestion: String? {
            switch self {
            case .noFace: "Use an image where one face is clearly visible."
            case .turned: "Measuring needs a face looking roughly at the camera (turned less than about 25°)."
            case .unreadable: "Try another image file."
            }
        }
    }

    struct Result: Sendable {
        var face: FaceCode
        /// Which traits were set by the measurement.
        var measured: Set<FaceTrait>
        /// Raw ratios, for the "how was this measured" note.
        var ratios: [String: Double]
    }

    static func cgImage(from data: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                        kCGImageSourceCreateThumbnailWithTransform: true,
                                        kCGImageSourceThumbnailMaxPixelSize: 2048]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    /// Measures the largest face and returns `base` with the measured traits replaced.
    static func measure(_ image: CGImage, base: FaceCode) async throws -> Result {
        let faces = try await DetectFaceLandmarksRequest().perform(on: image)
        guard let face = faces.max(by: { $0.boundingBox.width * $0.boundingBox.height < $1.boundingBox.width * $1.boundingBox.height }),
              let marks = face.landmarks
        else { throw Problem.noFace }
        if abs(face.yaw.converted(to: .degrees).value) > 25 { throw Problem.turned }

        let size = CGSize(width: image.width, height: image.height)
        func points(_ region: FaceObservation.Landmarks2D.Region) -> [CGPoint] {
            region.pointsInImageCoordinates(size, origin: .upperLeft)
        }
        let contour = points(marks.faceContour)
        let leftEye = points(marks.leftEye), rightEye = points(marks.rightEye)
        let leftBrow = points(marks.leftEyebrow), rightBrow = points(marks.rightEyebrow)
        let nose = points(marks.nose), lips = points(marks.outerLips), inner = points(marks.innerLips)
        guard contour.count >= 5, leftEye.count >= 4, rightEye.count >= 4, nose.count >= 3, lips.count >= 4 else {
            throw Problem.noFace
        }

        // Undo head roll so "up" is the face's up: rotate everything around the face centre.
        let lc = centroid(leftEye), rc = centroid(rightEye)
        let angle = atan2(rc.y - lc.y, rc.x - lc.x)
        let pivot = CGPoint(x: (lc.x + rc.x) / 2, y: (lc.y + rc.y) / 2)
        func level(_ list: [CGPoint]) -> [CGPoint] {
            list.map { p in
                let dx = p.x - pivot.x, dy = p.y - pivot.y
                return CGPoint(x: dx * cos(-angle) - dy * sin(-angle) + pivot.x, y: dx * sin(-angle) + dy * cos(-angle) + pivot.y)
            }
        }
        let jaw = level(contour), le = level(leftEye), re = level(rightEye)
        let lb = level(leftBrow), rb = level(rightBrow), no = level(nose), li = level(lips), il = level(inner)

        // Left/right here are image sides after levelling (doesn't matter for proportions).
        let eyes = [le, re].sorted { centroid($0).x < centroid($1).x }
        let (imageLeftEye, imageRightEye) = (eyes[0], eyes[1])
        let pupilDistance = distance(centroid(imageLeftEye), centroid(imageRightEye))
        guard pupilDistance > 8 else { throw Problem.noFace }
        let eyeWidth = (width(imageLeftEye) + width(imageRightEye)) / 2
        let eyeHeight = (height(imageLeftEye) + height(imageRightEye)) / 2
        let innerGap = (imageRightEye.map(\.x).min() ?? 0) - (imageLeftEye.map(\.x).max() ?? 0)
        let faceWidth = width(jaw)
        let browY = ((lb + rb).map(\.y).reduce(0, +)) / Double(max((lb + rb).count, 1))
        let chinY = jaw.map(\.y).max() ?? 0
        let lowerFace = chinY - browY
        let noseBottom = no.map(\.y).max() ?? 0
        let noseLength = noseBottom - browY
        let mouthWidth = width(li)
        let lipHeight = max(height(li) - (il.count >= 3 ? height(il) : 0), 1)
        // Jaw taper: contour width three quarters of the way down vs. its top width.
        let jawTop = jaw.map(\.y).min() ?? 0
        let lowBand = jaw.filter { $0.y > jawTop + (chinY - jawTop) * 0.7 }
        let taper = lowBand.count >= 2 ? width(lowBand) / max(faceWidth, 1) : 0.7
        // Brow arch: highest point above the line through the brow's ends, relative to its length.
        let arch = ([lb, rb].map(archHeight).reduce(0, +)) / 2
        // Eye tilt: outer vs. inner corner height, in degrees (positive = outer corner higher).
        let tilt = (cornerTilt(imageLeftEye, outerIsLeft: true) + cornerTilt(imageRightEye, outerIsLeft: false)) / 2

        let ratios: [String: Double] = [
            "faceLength": lowerFace * 1.5 / max(faceWidth, 1),
            "taper": taper,
            "eyeOpen": eyeHeight / max(eyeWidth, 1),
            "eyeSize": eyeWidth / max(faceWidth, 1),
            "spacing": innerGap / max(eyeWidth, 1),
            "tilt": tilt,
            "arch": arch,
            "noseWidth": width(no) / max(innerGap, 1),
            "noseLength": noseLength / max(lowerFace, 1),
            "lips": lipHeight / max(mouthWidth, 1),
            "mouth": mouthWidth / pupilDistance,
        ]

        var code = base
        var measured: Set<FaceTrait> = []
        func set(_ trait: FaceTrait, _ value: Int) { code[trait] = value; measured.insert(trait) }

        let length = ratios["faceLength"]!
        if length > 1.55 { set(.faceShape, 5) }
        else if taper < 0.62 { set(.faceShape, 3) }
        else if length < 1.25, taper > 0.8 { set(.faceShape, 4) }
        else if length < 1.25 { set(.faceShape, 2) }
        else { set(.faceShape, 1) }

        let open = ratios["eyeOpen"]!
        if open > 0.42 { set(.eyeShape, 2) } else if open < 0.24 { set(.eyeShape, 6) } else { set(.eyeShape, 1) }
        set(.eyeSize, scale(ratios["eyeSize"]!, low: 0.19, high: 0.235))
        set(.eyeSpacing, scale(ratios["spacing"]!, low: 0.88, high: 1.15))
        set(.eyeTilt, scale(tilt, low: -2.5, high: 4))
        set(.browShape, arch < 0.07 ? 1 : (arch < 0.14 ? 2 : 3))
        set(.noseWidth, scale(ratios["noseWidth"]!, low: 0.9, high: 1.18))
        set(.noseLength, scale(ratios["noseLength"]!, low: 0.44, high: 0.54))
        let lipsRatio = ratios["lips"]!
        set(.lipFullness, lipsRatio < 0.24 ? 1 : (lipsRatio < 0.32 ? 2 : (lipsRatio < 0.42 ? 3 : 4)))
        set(.mouthWidth, scale(ratios["mouth"]!, low: 0.82, high: 1.02))
        return Result(face: code, measured: measured, ratios: ratios)
    }

    /// 1 below `low`, 3 above `high`, else 2.
    private static func scale(_ value: Double, low: Double, high: Double) -> Int {
        value < low ? 1 : (value > high ? 3 : 2)
    }

    private static func centroid(_ points: [CGPoint]) -> CGPoint {
        let n = Double(max(points.count, 1))
        return CGPoint(x: points.map(\.x).reduce(0, +) / n, y: points.map(\.y).reduce(0, +) / n)
    }

    private static func distance(_ a: CGPoint, _ b: CGPoint) -> Double { hypot(a.x - b.x, a.y - b.y) }
    private static func width(_ points: [CGPoint]) -> Double { (points.map(\.x).max() ?? 0) - (points.map(\.x).min() ?? 0) }
    private static func height(_ points: [CGPoint]) -> Double { (points.map(\.y).max() ?? 0) - (points.map(\.y).min() ?? 0) }

    private static func archHeight(_ brow: [CGPoint]) -> Double {
        guard brow.count >= 3,
              let left = brow.min(by: { $0.x < $1.x }), let right = brow.max(by: { $0.x < $1.x })
        else { return 0.1 }
        let length = max(distance(left, right), 1)
        let rise = brow.map { p -> Double in
            let t = (p.x - left.x) / max(right.x - left.x, 1)
            let lineY = left.y + (right.y - left.y) * t
            return lineY - p.y   // above the line = positive (y grows downward)
        }.max() ?? 0
        return max(rise, 0) / length
    }

    private static func cornerTilt(_ eye: [CGPoint], outerIsLeft: Bool) -> Double {
        guard let left = eye.min(by: { $0.x < $1.x }), let right = eye.max(by: { $0.x < $1.x }) else { return 0 }
        let (outer, inner) = outerIsLeft ? (left, right) : (right, left)
        let rise = inner.y - outer.y   // outer higher (smaller y) = positive
        return atan2(rise, abs(outer.x - inner.x)) * 180 / .pi
    }
}
