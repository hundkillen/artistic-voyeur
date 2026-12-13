import Foundation

/// A body part with its own colour in Paint Pose. Left and right are the person's own.
enum PaintPart: String, Codable, CaseIterable, Identifiable, Sendable {
    case head, torso, hips, leftArm, rightArm, leftHand, rightHand, leftLeg, rightLeg, leftFoot, rightFoot
    var id: String { rawValue }

    /// "left arm"
    var name: String {
        switch self {
        case .head: "head"
        case .torso: "torso"
        case .hips: "hips"
        case .leftArm: "left arm"
        case .rightArm: "right arm"
        case .leftHand: "left hand"
        case .rightHand: "right hand"
        case .leftLeg: "left leg"
        case .rightLeg: "right leg"
        case .leftFoot: "left foot"
        case .rightFoot: "right foot"
        }
    }

    /// sRGB, 0…1: left is the light shade, right the dark one.
    var rgb: (r: Double, g: Double, b: Double) {
        switch self {
        case .head: (1, 1, 1)
        case .torso: (1, 0.87, 0.1)
        case .hips: (1, 0.53, 0)
        case .leftArm: (0.45, 0.76, 1)
        case .rightArm: (0.03, 0.2, 0.78)
        case .leftHand: (0.86, 0.63, 1)
        case .rightHand: (0.42, 0.05, 0.62)
        case .leftLeg: (1, 0.52, 0.52)
        case .rightLeg: (0.67, 0.02, 0.07)
        case .leftFoot: (0.52, 0.95, 0.5)
        case .rightFoot: (0, 0.42, 0.12)
        }
    }

    /// How the colour is called in the notes.
    var colorName: String {
        switch self {
        case .head: "white"
        case .torso: "yellow"
        case .hips: "orange"
        case .leftArm: "light blue"
        case .rightArm: "dark blue"
        case .leftHand: "light purple"
        case .rightHand: "dark purple"
        case .leftLeg: "light red"
        case .rightLeg: "dark red"
        case .leftFoot: "light green"
        case .rightFoot: "dark green"
        }
    }

    /// The same part on the other side (head, torso and hips are their own).
    var mirrored: PaintPart {
        switch self {
        case .head, .torso, .hips: self
        case .leftArm: .rightArm
        case .rightArm: .leftArm
        case .leftHand: .rightHand
        case .rightHand: .leftHand
        case .leftLeg: .rightLeg
        case .rightLeg: .leftLeg
        case .leftFoot: .rightFoot
        case .rightFoot: .leftFoot
        }
    }

    /// Arms, hands, legs and feet: can be behind something.
    var isLimb: Bool { self != mirrored }

    /// Brush radius that fits the part, as a share of the body's size.
    var brush: Double {
        switch self {
        case .head: 0.2
        case .torso: 0.24
        case .hips: 0.22
        case .leftArm, .rightArm: 0.1
        case .leftHand, .rightHand: 0.09
        case .leftLeg, .rightLeg: 0.15
        case .leftFoot, .rightFoot: 0.1
        }
    }
}

/// One drag with a brush, or an outlined area that is filled. Points are normalized, the radius a share of the width.
struct PaintStroke: Identifiable, Codable, Hashable, Sendable {
    var id = UUID()
    /// nil = the eraser.
    var part: PaintPart?
    var points: [CGPoint]
    var radius: Double
    var isFill = false
}

/// A coarse map of parts (from Fill Body), as runs of cells row by row: cell count, then the part's index or -1.
struct PaintGrid: Codable, Hashable, Sendable {
    var width: Int
    var height: Int
    var runs: [Int]

    init(width: Int, height: Int, cells: [Int8]) {
        self.width = width
        self.height = height
        runs = []
        var i = 0
        while i < cells.count {
            var end = i + 1
            while end < cells.count, cells[end] == cells[i] { end += 1 }
            runs += [end - i, Int(cells[i])]
            i = end
        }
    }

    var cells: [Int8] {
        var out: [Int8] = []
        out.reserveCapacity(width * height)
        for i in stride(from: 0, to: runs.count - 1, by: 2) { out += Array(repeating: Int8(clamping: runs[i + 1]), count: max(runs[i], 0)) }
        return out
    }
}

/// Why a part, or the rest of it, isn't painted.
enum HiddenReason: String, Codable, CaseIterable, Identifiable, Sendable {
    case behindBody = "Behind the Body", covered = "Covered by Something", outOfFrame = "Out of Frame"
    var id: String { rawValue }
}

/// A painted pose: sent instead of the stick figure. Later strokes lie on top, so they are nearer the camera.
struct PosePainting: Codable, Hashable, Sendable {
    /// Off = kept, but the stick figure is sent.
    var isOn = true
    var base: PaintGrid?
    var strokes: [PaintStroke] = []
    /// `PaintPart` raw value → why it isn't seen. Chosen by the user.
    var hidden: [String: HiddenReason] = [:]
    /// The pose in words (Read Pose), corrected by the user.
    var reading: String?
    /// The painting was changed after it was read, so the words aren't sent until read again or kept.
    var isReadingOld = false

    var isEmpty: Bool { base == nil && !strokes.contains { $0.part != nil } }
    var isUsed: Bool { isOn && !isEmpty }

    /// The words to send, when they still fit the painting.
    var currentReading: String? {
        guard !isReadingOld, let text = reading?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
        return text
    }

    /// Changes the picture itself, which makes an earlier reading old.
    mutating func paint(_ change: (inout PosePainting) -> Void) {
        let before = self
        change(&self)
        if reading?.isEmpty == false, before.base != base || before.strokes != strokes || before.hidden != hidden { isReadingOld = true }
    }

    /// Left becomes right and the other way round.
    mutating func swapSides() {
        paint { painting in
            for i in painting.strokes.indices { painting.strokes[i].part = painting.strokes[i].part?.mirrored }
            if var grid = painting.base {
                for i in stride(from: 1, to: grid.runs.count, by: 2) where PaintPart.allCases.indices.contains(grid.runs[i]) {
                    grid.runs[i] = PaintPart.allCases.firstIndex(of: PaintPart.allCases[grid.runs[i]].mirrored) ?? grid.runs[i]
                }
                painting.base = grid
            }
            painting.hidden = Dictionary(uniqueKeysWithValues: painting.hidden.map { (PaintPart(rawValue: $0.key)?.mirrored.rawValue ?? $0.key, $0.value) })
        }
    }

    /// The middle of what's painted, or of one part.
    func center(of part: PaintPart? = nil) -> CGPoint? {
        var x = 0.0, y = 0.0, n = 0.0
        if let base {
            for (i, cell) in base.cells.enumerated() where cell >= 0 && (part == nil || PaintPart.allCases[Int(cell)] == part) {
                x += (Double(i % base.width) + 0.5) / Double(base.width)
                y += (Double(i / base.width) + 0.5) / Double(base.height)
                n += 1
            }
            // The map counts about as much as a few strokes.
            if n > 0 { x *= 40 / n; y *= 40 / n; n = 40 }
        }
        for stroke in strokes where stroke.part != nil && (part == nil || stroke.part == part) {
            for p in stroke.points { x += p.x; y += p.y; n += 1 }
        }
        return n > 0 ? CGPoint(x: x / n, y: y / n) : nil
    }
}
