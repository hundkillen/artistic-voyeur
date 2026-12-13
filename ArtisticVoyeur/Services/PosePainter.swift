import AppKit
import Vision

/// Paint Pose on this Mac: draws a painting, finds the part under a brush, makes a first painting from the figure or
/// the person's outline, and words the colour key that goes with it.
enum PosePainter {
    // MARK: Parts from the figure

    /// A line of the figure with the part it belongs to. Points have the same scale both ways (height = 1).
    struct Bone {
        var part: PaintPart
        var a: CGPoint
        var b: CGPoint
        var radius: Double
        /// Points away from the camera, so it lies behind the body.
        var isBack = false
    }

    /// How big the body is, from its longest parts (one of them may point at the camera). Image height = 1.
    static func bodySize(_ pose: PoseData?, aspect: Double) -> Double {
        guard let pose else { return 0.3 }
        func length(_ a: String, _ b: String) -> Double {
            guard let p = pose.joints[a], let q = pose.joints[b] else { return 0 }
            return hypot((p.x - q.x) * aspect, p.y - q.y)
        }
        let size = [length("neck", "root"), length("leftShoulder", "rightShoulder") * 1.3,
                    length("leftShoulder", "leftElbow") * 1.5, length("rightShoulder", "rightElbow") * 1.5,
                    length("leftHip", "leftKnee") * 1.1, length("rightHip", "rightKnee") * 1.1].max() ?? 0
        return size > 0.02 ? size : 0.3
    }

    /// The brush radius that fits a part, as a share of the image width.
    static func brushRadius(_ part: PaintPart, pose: PoseData?, aspect: Double) -> Double {
        part.brush * bodySize(pose, aspect: aspect) / max(aspect, 0.01)
    }

    static func bones(_ pose: PoseData, perspective: PosePerspective = PosePerspective(), aspect: Double) -> [Bone] {
        func p(_ name: String) -> CGPoint? { pose.joints[name].map { CGPoint(x: $0.x * aspect, y: $0.y) } }
        func mix(_ a: CGPoint, _ b: CGPoint, _ t: Double) -> CGPoint { CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t) }
        func middle(_ a: CGPoint?, _ b: CGPoint?) -> CGPoint? { if let a, let b { mix(a, b, 0.5) } else { a ?? b } }
        func back(_ part: String) -> Bool { perspective.limbDepth[part] == .away }
        let size = bodySize(pose, aspect: aspect)
        var out: [Bone] = []
        func add(_ part: PaintPart, _ a: CGPoint?, _ b: CGPoint?, _ radius: Double, back: Bool = false) {
            if let a, let b { out.append(Bone(part: part, a: a, b: b, radius: radius * size, isBack: back)) }
        }
        let neck = p("neck") ?? middle(p("leftShoulder"), p("rightShoulder"))
        let root = p("root") ?? middle(p("leftHip"), p("rightHip"))
        if let neck, let root {
            let waist = mix(neck, root, 0.68)
            add(.torso, neck, waist, 0.24)
            add(.torso, p("leftShoulder").map { mix($0, neck, 0.2) }, waist, 0.14)
            add(.torso, p("rightShoulder").map { mix($0, neck, 0.2) }, waist, 0.14)
            add(.hips, mix(neck, root, 0.88), root, 0.22)
        } else if let neck {
            // Cropped above the hips: the torso goes on from the neck, away from the head.
            let face = p("nose") ?? middle(p("leftEar"), p("rightEar"))
            let away = face.map { CGPoint(x: neck.x - $0.x, y: neck.y - $0.y) } ?? CGPoint(x: 0, y: 1)
            let length = max(hypot(away.x, away.y), 0.0001)
            func down(_ t: Double) -> CGPoint { CGPoint(x: neck.x + away.x / length * size * t, y: neck.y + away.y / length * size * t) }
            add(.torso, neck, down(0.9), 0.26)
            add(.torso, p("leftShoulder").map { mix($0, neck, 0.2) }, down(0.7), 0.14)
            add(.torso, p("rightShoulder").map { mix($0, neck, 0.2) }, down(0.7), 0.14)
        }
        add(.torso, p("leftShoulder"), p("rightShoulder"), 0.12)
        add(.hips, p("leftHip"), p("rightHip"), 0.2)
        let face = ["nose", "leftEye", "rightEye", "leftEar", "rightEar"].compactMap(p)
        if !face.isEmpty {
            let middle = CGPoint(x: face.map(\.x).reduce(0, +) / Double(face.count), y: face.map(\.y).reduce(0, +) / Double(face.count))
            // The head reaches past the face, away from the neck.
            let top = neck.map { mix($0, middle, 1.25) } ?? middle
            add(.head, middle, top, 0.2)
        }
        for side in ["left", "right"] {
            let isLeft = side == "left"
            let shoulder = p(side + "Shoulder"), elbow = p(side + "Elbow"), wrist = p(side + "Wrist")
            let arm: PaintPart = isLeft ? .leftArm : .rightArm
            add(arm, shoulder, elbow, 0.1, back: back(side + "UpperArm"))
            add(arm, elbow, wrist, 0.085, back: back(side + "Forearm"))
            if let wrist {
                let tip = elbow.map { mix($0, wrist, 1.35) } ?? wrist
                add(isLeft ? .leftHand : .rightHand, mix(wrist, tip, 0.25), tip, 0.085, back: back(side + "Forearm"))
            }
            let hip = p(side + "Hip"), knee = p(side + "Knee"), ankle = p(side + "Ankle")
            let leg: PaintPart = isLeft ? .leftLeg : .rightLeg
            add(leg, hip.flatMap { h in knee.map { mix(h, $0, 0.2) } }, knee, 0.16, back: back(side + "Thigh"))
            add(leg, knee, ankle, 0.12, back: back(side + "Shin"))
            if let ankle {
                let toe = knee.map { mix($0, ankle, 1.18) } ?? ankle
                add(isLeft ? .leftFoot : .rightFoot, mix(ankle, toe, 0.3), toe, 0.1, back: back(side + "Shin"))
            }
        }
        return out
    }

    /// How far a point is from a bone, in bone widths. Parts behind the body give way to what's in front.
    private static func reach(_ point: CGPoint, _ bone: Bone) -> Double {
        let dx = bone.b.x - bone.a.x, dy = bone.b.y - bone.a.y
        let length = dx * dx + dy * dy
        let t = length > 0 ? min(max(((point.x - bone.a.x) * dx + (point.y - bone.a.y) * dy) / length, 0), 1) : 0
        let distance = hypot(point.x - bone.a.x - dx * t, point.y - bone.a.y - dy * t)
        return distance / max(bone.radius, 0.0001) + (bone.isBack ? 0.8 : 0)
    }

    /// The part a stroke runs along: the one most of its points are nearest to. Points are normalized.
    static func part(along points: [CGPoint], pose: PoseData, perspective: PosePerspective = PosePerspective(), aspect: Double) -> PaintPart? {
        let bones = bones(pose, perspective: perspective, aspect: aspect)
        guard !bones.isEmpty else { return nil }
        var votes: [PaintPart: Int] = [:]
        for point in points {
            let spot = CGPoint(x: point.x * aspect, y: point.y)
            if let best = bones.min(by: { reach(spot, $0) < reach(spot, $1) }) { votes[best.part, default: 0] += 1 }
        }
        return PaintPart.allCases.max { votes[$0, default: 0] < votes[$1, default: 0] }
    }

    // MARK: First paintings

    /// The figure as rough strokes: what points away first, then body, legs, head and arms on top.
    static func strokes(from pose: PoseData, perspective: PosePerspective, aspect: Double) -> [PaintStroke] {
        let order: [PaintPart] = [.hips, .torso, .leftLeg, .rightLeg, .leftFoot, .rightFoot, .head, .leftArm, .rightArm, .leftHand, .rightHand]
        let bones = bones(pose, perspective: perspective, aspect: aspect)
        func stroke(_ bone: Bone) -> PaintStroke {
            PaintStroke(part: bone.part, points: [bone.a, bone.b].map { CGPoint(x: $0.x / aspect, y: $0.y) }, radius: bone.radius / aspect)
        }
        var out = bones.filter(\.isBack).map(stroke)
        for part in order { out += bones.filter { !$0.isBack && $0.part == part }.map(stroke) }
        return out
    }

    /// Everyone's outline in the image, as a grey picture (white = person). On this Mac.
    static func personMask(_ image: CGImage) -> CGImage? {
        let request = VNGeneratePersonSegmentationRequest()
        request.qualityLevel = .accurate
        request.outputPixelFormat = kCVPixelFormatType_OneComponent8
        try? VNImageRequestHandler(cgImage: image).perform([request])
        guard let buffer = request.results?.first?.pixelBuffer else { return nil }
        return CIContext().createCGImage(CIImage(cvPixelBuffer: buffer), from: CGRect(x: 0, y: 0, width: CVPixelBufferGetWidth(buffer), height: CVPixelBufferGetHeight(buffer)))
    }

    /// The outline split into parts by the nearest line of the figure. Cells nearer someone else's figure are left out.
    static func grid(mask: CGImage, pose: PoseData, perspective: PosePerspective, others: [PoseData], aspect: Double) -> PaintGrid? {
        let long = 320.0
        let w = max(Int(aspect >= 1 ? long : long * aspect), 8), h = max(Int(aspect >= 1 ? long / aspect : long), 8)
        var grey = [UInt8](repeating: 0, count: w * h)
        let drawn = grey.withUnsafeMutableBytes { bytes -> Bool in
            guard let ctx = CGContext(data: bytes.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
                                      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            ctx.interpolationQuality = .high
            ctx.draw(mask, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        let own = bones(pose, perspective: perspective, aspect: aspect)
        let rest = others.flatMap { bones($0, aspect: aspect) }
        guard drawn, !own.isEmpty else { return nil }
        var cells = [Int8](repeating: -1, count: w * h)
        var count = 0
        for i in cells.indices where grey[i] > 127 {
            let spot = CGPoint(x: (Double(i % w) + 0.5) / Double(w) * aspect, y: (Double(i / w) + 0.5) / Double(h))
            guard let best = own.map({ ($0, reach(spot, $0)) }).min(by: { $0.1 < $1.1 }), best.1 < 5,
                  !rest.contains(where: { reach(spot, $0) < best.1 }) else { continue }
            cells[i] = Int8(PaintPart.allCases.firstIndex(of: best.0.part) ?? 0)
            count += 1
        }
        return count > 30 ? PaintGrid(width: w, height: h, cells: cells) : nil
    }

    // MARK: Drawing

    private static func context(_ w: Int, _ h: Int) -> CGContext? {
        CGColorSpace(name: CGColorSpace.sRGB).flatMap {
            CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: $0, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        }
    }

    static func color(_ part: PaintPart) -> CGColor { CGColor(srgbRed: part.rgb.r, green: part.rgb.g, blue: part.rgb.b, alpha: 1) }

    static func size(_ width: Int, _ height: Int, maxSide: Double) -> (w: Int, h: Int) {
        let scale = min(1, maxSide / Double(max(width, height, 1)))
        return (max(Int(Double(width) * scale), 16), max(Int(Double(height) * scale), 16))
    }

    /// The painting on a clear background, so the eraser can take paint away.
    static func image(_ painting: PosePainting, width: Int, height: Int, maxSide: Double = 1000, smooth: Bool = true) -> CGImage? {
        let (w, h) = size(width, height, maxSide: maxSide)
        guard let ctx = context(w, h) else { return nil }
        ctx.setShouldAntialias(smooth)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        if let base = painting.base, let picture = image(of: base) {
            ctx.interpolationQuality = .none
            ctx.draw(picture, in: CGRect(x: 0, y: 0, width: w, height: h))
        }
        for stroke in painting.strokes {
            let points = stroke.points.map { CGPoint(x: $0.x * Double(w), y: (1 - $0.y) * Double(h)) }
            guard let first = points.first else { continue }
            ctx.setBlendMode(stroke.part == nil ? .clear : .normal)
            let color = stroke.part.map(color) ?? CGColor(gray: 0, alpha: 1)
            ctx.setFillColor(color)
            ctx.setStrokeColor(color)
            if stroke.isFill {
                ctx.addLines(between: points)
                ctx.closePath()
                ctx.fillPath()
                continue
            }
            let radius = max(stroke.radius * Double(w), 1)
            ctx.fillEllipse(in: CGRect(x: first.x - radius, y: first.y - radius, width: radius * 2, height: radius * 2))
            guard points.count > 1 else { continue }
            ctx.setLineWidth(radius * 2)
            ctx.addLines(between: points)
            ctx.strokePath()
        }
        return ctx.makeImage()
    }

    private static func image(of grid: PaintGrid) -> CGImage? {
        let cells = grid.cells
        guard cells.count == grid.width * grid.height, let ctx = context(grid.width, grid.height), let data = ctx.data else { return nil }
        let bytes = data.bindMemory(to: UInt8.self, capacity: cells.count * 4)
        let colors = PaintPart.allCases.map { part in [part.rgb.r, part.rgb.g, part.rgb.b].map { UInt8(($0 * 255).rounded()) } }
        for (i, cell) in cells.enumerated() where colors.indices.contains(Int(cell)) {
            for c in 0..<3 { bytes[i * 4 + c] = colors[Int(cell)][c] }
            bytes[i * 4 + 3] = 255
        }
        return ctx.makeImage()
    }

    /// The parts that can really be seen in the painting (not erased or painted over).
    static func visibleParts(_ painting: PosePainting, width: Int, height: Int) -> Set<PaintPart> {
        guard let image = image(painting, width: width, height: height, maxSide: 240, smooth: false),
              let ctx = context(image.width, image.height), let data = ctx.data else { return [] }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        let bytes = data.bindMemory(to: UInt8.self, capacity: image.width * image.height * 4)
        let colors = PaintPart.allCases.map { (part: $0, rgb: [$0.rgb.r, $0.rgb.g, $0.rgb.b].map { Int(($0 * 255).rounded()) }) }
        var counts: [PaintPart: Int] = [:]
        for i in 0..<(image.width * image.height) where bytes[i * 4 + 3] > 200 {
            let hit = colors.first { color in (0..<3).allSatisfy { abs(Int(bytes[i * 4 + $0]) - color.rgb[$0]) <= 3 } }
            if let hit { counts[hit.part, default: 0] += 1 }
        }
        return Set(counts.filter { $0.value >= 4 }.keys)
    }

    /// What is sent: the paintings on grey, the last one in front, with a letter over each when there are several.
    static func picture(_ people: [(painting: PosePainting, letter: String?)], width: Int, height: Int) -> CGImage? {
        let (w, h) = size(width, height, maxSide: 1024)
        guard let ctx = context(w, h) else { return nil }
        let all = CGRect(x: 0, y: 0, width: w, height: h)
        ctx.setFillColor(CGColor(gray: 0.5, alpha: 1))
        ctx.fill(all)
        for person in people {
            if let image = image(person.painting, width: width, height: height, maxSide: 1024) { ctx.draw(image, in: all) }
        }
        for person in people {
            guard let letter = person.letter, let at = person.painting.center(of: .head) ?? person.painting.center() else { continue }
            let size = max(Double(min(w, h)) / 18, 18)
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: letter, attributes: [
                .font: NSFont.boldSystemFont(ofSize: size), .foregroundColor: NSColor.black,
            ]))
            let wide = CTLineGetTypographicBounds(line, nil, nil, nil)
            ctx.textPosition = CGPoint(x: min(max(at.x * Double(w) - wide / 2, 2), Double(w) - wide - 2),
                                       y: min(max((1 - at.y) * Double(h) - size * 0.35, 2), Double(h) - size))
            CTLineDraw(line, ctx)
        }
        return ctx.makeImage()
    }

    // MARK: Words

    /// The colour key and how to read a painting, once for everyone in the picture.
    static func key(for parts: Set<PaintPart>) -> String {
        let colors = PaintPart.allCases.filter(parts.contains).map { "\($0.colorName) = \($0.name)" }.joined(separator: ", ")
        return """
        A pose painted by hand in flat colors on grey, one color per body part: \(colors). Left and right are the \
        person's OWN, not the viewer's; the light shade is the left side, the dark shade the right. Read the pose from it: \
        where each part lies in the frame, its direction and bends, how the torso and hips turn and curve, what crosses \
        what. Where two parts meet, the color on top is nearer the camera. Where a limb's color stops or is interrupted, the \
        limb goes on behind what is there: work out how it runs from the pieces that show. Strokes are rough: \
        take lines and bends from them, never a body's thickness or outline, and never mention the painting, its colors or \
        its background in a prompt.
        """
    }

    /// What isn't painted on one person, in words.
    static func hiddenNote(_ painting: PosePainting, visible: Set<PaintPart>) -> String {
        var lines: [String] = []
        for part in PaintPart.allCases {
            guard let reason = painting.hidden[part.rawValue] else { continue }
            let what = visible.contains(part) ? "The rest of the subject's \(part.name)" : "The subject's \(part.name)"
            switch reason {
            case .behindBody: lines.append("\(what) is behind the body, out of sight.")
            case .covered: lines.append("\(what) is covered by something in front of it.")
            case .outOfFrame: lines.append("\(what) is outside the frame.")
            }
        }
        let unsaid = PaintPart.allCases.filter { !visible.contains($0) && painting.hidden[$0.rawValue] == nil }
        if !unsaid.isEmpty {
            lines.append("Not painted, so not clearly visible: \(unsaid.map(\.name).joined(separator: ", ")). Say nothing uncertain about these.")
        }
        return lines.joined(separator: " ")
    }
}
