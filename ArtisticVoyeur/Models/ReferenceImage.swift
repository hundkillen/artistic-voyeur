import Foundation

/// A box on a reference image (normalized 0…1, top-left origin), e.g. around a tattoo.
struct DetailBox: Identifiable, Codable, Hashable, Sendable {
    var id: UUID = UUID()
    var rect: CGRect
    var label: String = ""
}

/// A cover-brush stroke (normalized points, radius as a fraction of the image width).
struct CoverStroke: Identifiable, Codable, Hashable, Sendable {
    var id: UUID = UUID()
    var points: [CGPoint]
    var radius: Double
}

/// Body pose found on-device with Apple Vision (normalized, top-left origin).
struct PoseData: Codable, Hashable, Sendable {
    var joints: [String: CGPoint]
    var description: String
    /// The pose as first detected (or added), kept once you start editing so you can go back.
    var original: [String: CGPoint]?

    var isEdited: Bool { original != nil && original != joints }

    /// "leftElbow" → "Left elbow".
    static func displayName(_ joint: String) -> String {
        var words: [String] = []
        var current = ""
        for ch in joint {
            if ch.isUppercase, !current.isEmpty { words.append(current); current = "" }
            current.append(ch)
        }
        if !current.isEmpty { words.append(current) }
        let text = words.joined(separator: " ").lowercased()
        return text.prefix(1).uppercased() + text.dropFirst()
    }
}

/// Whether a limb points toward or away from the camera (depth that a 2D pose can't see).
enum LimbDepth: String, Codable, CaseIterable, Sendable {
    case neutral, toward, away

    var next: LimbDepth {
        switch self {
        case .neutral: .toward
        case .toward: .away
        case .away: .neutral
        }
    }

    var label: String {
        switch self {
        case .neutral: "Neutral"
        case .toward: "Toward camera"
        case .away: "Away from camera"
        }
    }
}

/// Camera and body perspective for a pose. nil fields mean "Auto" (not stated).
struct PosePerspective: Codable, Hashable, Sendable {
    var cameraAngle: String?
    var orientation: String?
    var lean: String?
    var framing: String?
    /// "leftArm", "rightArm", "leftLeg", "rightLeg" → depth.
    var limbDepth: [String: LimbDepth] = [:]

    static let cameraAngles = ["Eye level", "Low angle", "High angle", "Bird's-eye", "Worm's-eye", "Dutch tilt"]
    static let orientations = ["Facing camera", "3/4 left", "3/4 right", "Profile left", "Profile right", "Back to camera"]
    static let leans = ["Upright", "Leaning toward camera", "Leaning back", "Leaning left", "Leaning right"]
    static let framings = ["Full body", "Three-quarter (knees up)", "Cowboy shot", "Waist up", "Close-up"]
    static let limbs = ["leftArm", "rightArm", "leftLeg", "rightLeg"]

    static func limbName(_ limb: String) -> String {
        switch limb {
        case "leftArm": "Left arm"
        case "rightArm": "Right arm"
        case "leftLeg": "Left leg"
        default: "Right leg"
        }
    }

    var isEmpty: Bool {
        cameraAngle == nil && orientation == nil && lean == nil && framing == nil && limbDepth.values.allSatisfy { $0 == .neutral }
    }

    /// Plain-language sentences appended to the pose description.
    var sentence: String {
        var parts: [String] = []
        if let cameraAngle {
            switch cameraAngle {
            case "Eye level": parts.append("Camera at eye level.")
            case "Low angle": parts.append("Low camera angle, looking up at the subject.")
            case "High angle": parts.append("High camera angle, looking down at the subject.")
            case "Bird's-eye": parts.append("Bird's-eye view from directly above.")
            case "Worm's-eye": parts.append("Worm's-eye view from ground level, looking steeply up.")
            case "Dutch tilt": parts.append("Dutch tilt: the camera is rolled so the horizon is diagonal.")
            default: parts.append("Camera: \(cameraAngle).")
            }
        }
        if let orientation {
            switch orientation {
            case "Facing camera": parts.append("Body facing the camera.")
            case "3/4 left": parts.append("Body turned three-quarters toward the viewer's left.")
            case "3/4 right": parts.append("Body turned three-quarters toward the viewer's right.")
            case "Profile left": parts.append("Body in profile, facing the viewer's left.")
            case "Profile right": parts.append("Body in profile, facing the viewer's right.")
            case "Back to camera": parts.append("Back turned to the camera.")
            default: parts.append("Body orientation: \(orientation).")
            }
        }
        if let lean, lean != "Upright" { parts.append(lean + ".") } else if lean == "Upright" { parts.append("Standing or sitting upright.") }
        if let framing { parts.append("Framing: \(framing.lowercased()).") }
        for limb in Self.limbs {
            guard let depth = limbDepth[limb], depth != .neutral else { continue }
            let name = Self.limbName(limb).lowercased().replacingOccurrences(of: "left", with: "subject's left").replacingOccurrences(of: "right", with: "subject's right")
            parts.append(depth == .toward ? "The \(name) reaches toward the viewer." : "The \(name) points away from the viewer, into the scene.")
        }
        return parts.joined(separator: " ")
    }
}

/// One reference image and what it contributes to the result.
struct ReferenceImage: Identifiable, Codable, Hashable, Sendable {
    var id: UUID = UUID()
    var sourceName: String?
    var pixelWidth: Int
    var pixelHeight: Int
    /// What this reference contributes: "Pose", "Hair", "Wardrobe", custom tags…
    var aspects: [String] = []
    /// Crop used for face, hair, expression and makeup (normalized). nil = not found / whole image.
    var headCrop: CGRect?
    var detailBoxes: [DetailBox] = []
    var coverStrokes: [CoverStroke] = []
    var pose: PoseData?
    /// Set on-device for depth maps: true when brighter means closer.
    var depthNearIsBright: Bool?
    /// Camera angle, body orientation, lean, framing and limb depth for the pose.
    var perspective = PosePerspective()

    init(id: UUID = UUID(), sourceName: String?, pixelWidth: Int, pixelHeight: Int) {
        self.id = id
        self.sourceName = sourceName
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        sourceName = try c.decodeIfPresent(String.self, forKey: .sourceName)
        pixelWidth = try c.decodeIfPresent(Int.self, forKey: .pixelWidth) ?? 0
        pixelHeight = try c.decodeIfPresent(Int.self, forKey: .pixelHeight) ?? 0
        aspects = try c.decodeIfPresent([String].self, forKey: .aspects) ?? []
        headCrop = try c.decodeIfPresent(CGRect.self, forKey: .headCrop)
        detailBoxes = try c.decodeIfPresent([DetailBox].self, forKey: .detailBoxes) ?? []
        coverStrokes = try c.decodeIfPresent([CoverStroke].self, forKey: .coverStrokes) ?? []
        pose = try c.decodeIfPresent(PoseData.self, forKey: .pose)
        depthNearIsBright = try c.decodeIfPresent(Bool.self, forKey: .depthNearIsBright)
        perspective = try c.decodeIfPresent(PosePerspective.self, forKey: .perspective) ?? PosePerspective()
    }
}

/// How each aspect is sent, so only what's needed leaves the Mac.
enum ReferenceAspects {
    static let starter = [
        "Face/Looks", "Pose", "Wardrobe", "Expression", "Hair", "Body type", "Makeup", "Accessories", "Tattoos",
        "Lighting", "Color palette", "Background/Setting", "Style/Medium", "Composition/Camera", "Depth",
    ]

    /// Sent as a stick figure + text only (never the photo).
    static let pose: Set<String> = ["Pose"]
    /// The reference is a depth map: sent as is, read only for pose, orientation and 3D shape.
    static let depth = "Depth"
    /// Sent as a crop around the head.
    static let head: Set<String> = ["Face/Looks", "Hair", "Expression", "Makeup"]
    /// Sent as close-ups of the drawn boxes when there are any.
    static let detail: Set<String> = ["Tattoos", "Accessories"]

    enum Kind { case pose, depth, head, detail, whole }

    static func kind(of aspect: String) -> Kind {
        if pose.contains(aspect) { return .pose }
        if aspect == depth { return .depth }
        if head.contains(aspect) { return .head }
        if detail.contains(aspect) { return .detail }
        // Custom tags are details (boxes) when boxes exist, else the whole (covered) image.
        return starter.contains(aspect) ? .whole : .detail
    }
}
