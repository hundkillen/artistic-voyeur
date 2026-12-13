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
    /// What each hand rests on, chosen by the user: "left"/"right" → an item of `handPlaces` or their own words.
    /// Goes before anything the app guesses from the joints.
    var handContacts: [String: String]?

    static let handPlaces = ["Buttock", "Hip", "Lower back", "Thigh", "Knee", "Ground", "Face", "Hair"]

    var isEdited: Bool { original != nil && original != joints }

    /// Moves one joint. The pelvis follows when a hip moves, so the torso the AI reads about stays right.
    mutating func move(_ joint: String, to point: CGPoint) {
        guard let old = joints[joint] else { return }
        let new = Self.inside(point)
        joints[joint] = new
        guard joint == "leftHip" || joint == "rightHip", let root = joints["root"] else { return }
        let share = joints["leftHip"] != nil && joints["rightHip"] != nil ? 0.5 : 1
        joints["root"] = Self.inside(CGPoint(x: root.x + (new.x - old.x) * share, y: root.y + (new.y - old.y) * share))
    }

    /// Moves the whole figure, stopping at the image's edges so it keeps its shape.
    mutating func moveAll(by delta: CGSize) {
        let xs = joints.values.map(\.x), ys = joints.values.map(\.y)
        guard let minX = xs.min(), let maxX = xs.max(), let minY = ys.min(), let maxY = ys.max() else { return }
        let dx = min(max(delta.width, min(0, -minX)), max(0, 1 - maxX))
        let dy = min(max(delta.height, min(0, -minY)), max(0, 1 - maxY))
        joints = joints.mapValues { CGPoint(x: $0.x + dx, y: $0.y + dy) }
    }

    private static func inside(_ p: CGPoint) -> CGPoint { CGPoint(x: min(max(p.x, 0), 1), y: min(max(p.y, 0), 1)) }

    /// "leftElbow" → "Left elbow". Vision's "root" is the middle of the hips.
    static func displayName(_ joint: String) -> String {
        if joint == "root" { return "Pelvis" }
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
    /// One of `parts` → depth. For "shoulders" and "hips", toward = the subject's left side is nearer the camera,
    /// away = the right side.
    var limbDepth: [String: LimbDepth] = [:]

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        cameraAngle = try c.decodeIfPresent(String.self, forKey: .cameraAngle)
        orientation = try c.decodeIfPresent(String.self, forKey: .orientation)
        lean = try c.decodeIfPresent(String.self, forKey: .lean)
        framing = try c.decodeIfPresent(String.self, forKey: .framing)
        limbDepth = try c.decodeIfPresent([String: LimbDepth].self, forKey: .limbDepth) ?? [:]
        // Saved before each part had its own direction: a marked arm or leg was the whole one.
        for (limb, halves) in Self.wholeLimbs {
            guard let depth = limbDepth.removeValue(forKey: limb) else { continue }
            for half in halves where limbDepth[half] == nil { limbDepth[half] = depth }
        }
    }

    static let cameraAngles = ["Eye level", "Low angle", "High angle", "Bird's-eye", "Worm's-eye", "Dutch tilt"]
    static let orientations = ["Facing camera", "3/4 left", "3/4 right", "Profile left", "Profile right", "Back to camera"]
    static let leans = ["Upright", "Leaning toward camera", "Leaning back", "Leaning left", "Leaning right"]
    static let framings = ["Full body", "Three-quarter (knees up)", "Cowboy shot", "Waist up", "Close-up"]
    /// The parts of the figure that can be marked, each with the joints it lies between.
    static let limbParts = ["leftUpperArm", "leftForearm", "leftThigh", "leftShin",
                            "rightUpperArm", "rightForearm", "rightThigh", "rightShin"]
    static let bodyParts = ["torso", "shoulders", "hips"]
    static let parts = bodyParts + limbParts
    static let wholeLimbs = ["leftArm": ["leftUpperArm", "leftForearm"], "rightArm": ["rightUpperArm", "rightForearm"],
                             "leftLeg": ["leftThigh", "leftShin"], "rightLeg": ["rightThigh", "rightShin"]]

    /// "leftUpperArm" → "Left upper arm".
    static func partName(_ part: String) -> String { PoseData.displayName(part) }

    /// What a marking means for this part ("Toward camera", "Left side nearer").
    static func label(_ depth: LimbDepth, for part: String) -> String {
        guard part == "shoulders" || part == "hips", depth != .neutral else { return depth.label }
        return depth == .toward ? "Left side nearer" : "Right side nearer"
    }

    /// Torso, shoulders, hips, then each arm and leg; two halves going the same way are said as one limb.
    private var depthSentences: [String] {
        func depth(_ part: String) -> LimbDepth? { limbDepth[part].flatMap { $0 == .neutral ? nil : $0 } }
        var out: [String] = []
        if let torso = depth("torso") {
            out.append(torso == .toward
                ? "The torso points toward the viewer: the head and shoulders are nearer the camera than the hips."
                : "The torso points away from the viewer: the hips are nearer the camera than the head and shoulders.")
        }
        for (part, one) in [("shoulders", "shoulder"), ("hips", "hip")] {
            guard let side = depth(part) else { continue }
            let (near, far) = side == .toward ? ("left", "right") : ("right", "left")
            out.append("The subject's \(near) \(one) is nearer the camera than the \(far) \(one).")
        }
        func way(_ d: LimbDepth) -> String { d == .toward ? "comes toward the viewer" : "points away from the viewer, into the scene" }
        for side in ["left", "right"] {
            for (whole, upper, lower) in [("arm", "upper arm", "forearm"), ("leg", "thigh", "shin")] {
                let halves = Self.wholeLimbs[side + whole.capitalized] ?? []
                guard halves.count == 2 else { continue }
                switch (depth(halves[0]), depth(halves[1])) {
                case (nil, nil): break
                case let (a?, b?) where a == b:
                    out.append("The subject's \(side) \(whole) \(a == .toward ? "reaches toward the viewer" : way(a)).")
                case let (a?, b?):
                    out.append("The subject's \(side) \(upper) \(way(a)), but the \(side) \(lower) \(way(b)).")
                case let (a?, nil): out.append("The subject's \(side) \(upper) \(way(a)).")
                case let (nil, b?): out.append("The subject's \(side) \(lower) \(way(b)).")
                }
            }
        }
        return out
    }

    var isEmpty: Bool {
        cameraAngle == nil && orientation == nil && lean == nil && framing == nil && limbDepth.values.allSatisfy { $0 == .neutral }
    }

    /// Plain-language sentences appended to the pose description. With the head lower than the hips, "eye level"
    /// is near the ground, and "upright" is left out.
    func sentence(headBelowHips low: Bool = false) -> String {
        [cameraSentence(headBelowHips: low), bodySentence(headBelowHips: low, framed: true)].filter { !$0.isEmpty }.joined(separator: " ")
    }

    /// Where the camera is. Shared by everyone in the picture.
    func cameraSentence(headBelowHips low: Bool = false) -> String {
        var parts: [String] = []
        if let cameraAngle {
            switch cameraAngle {
            case "Eye level" where low:
                parts.append("The camera is low, near the ground, level with the subject's lowered eyes (not at standing eye height).")
            case "Eye level": parts.append("Camera at eye level.")
            case "Low angle": parts.append("Low camera angle, looking up at the subject.")
            case "High angle": parts.append("High camera angle, looking down at the subject.")
            case "Bird's-eye": parts.append("Bird's-eye view from directly above.")
            case "Worm's-eye": parts.append("Worm's-eye view from ground level, looking steeply up.")
            case "Dutch tilt": parts.append("Dutch tilt: the camera is rolled so the horizon is diagonal.")
            default: parts.append("Camera: \(cameraAngle).")
            }
        }
        return parts.joined(separator: " ")
    }

    var framingSentence: String { framing.map { "Framing: \($0.lowercased())." } ?? "" }

    /// How one body is turned, leans and reaches.
    func bodySentence(headBelowHips low: Bool = false, framed: Bool = false) -> String {
        var parts: [String] = []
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
        // A marked torso says it more exactly.
        let torsoMarked = (limbDepth["torso"] ?? .neutral) != .neutral
        if torsoMarked, lean == "Leaning toward camera" || lean == "Leaning back" {}
        else if let lean, lean != "Upright" { parts.append(lean + ".") } else if lean == "Upright", !low { parts.append("Standing or sitting upright.") }
        if framed, !framingSentence.isEmpty { parts.append(framingSentence) }
        parts += depthSentences
        return parts.joined(separator: " ")
    }
}

/// One reference image and what it contributes to the result.
struct ReferenceImage: Identifiable, Codable, Hashable, Sendable {
    var id: UUID = UUID()
    var sourceName: String?
    var pixelWidth: Int
    var pixelHeight: Int
    /// Width divided by height.
    var aspectRatio: Double { Double(pixelWidth) / Double(max(pixelHeight, 1)) }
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
    /// Shaped in the Face tab: sent as words instead of the photo's own expression. nil = the photo decides.
    var expression: FaceExpression?
    /// Everyone in the image when there's more than one person (see FigurePeople.swift); empty = only one.
    var people: [FigurePerson] = []
    /// Painted by hand in Paint Pose; sent instead of the stick figure.
    var painting: PosePainting?
    /// Whose values the fields above are.
    var activePerson: UUID?
    /// Who is nearest the camera, when the user has said so.
    var frontPerson: UUID?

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
        expression = try c.decodeIfPresent(FaceExpression.self, forKey: .expression)
        people = try c.decodeIfPresent([FigurePerson].self, forKey: .people) ?? []
        painting = try c.decodeIfPresent(PosePainting.self, forKey: .painting)
        activePerson = try c.decodeIfPresent(UUID.self, forKey: .activePerson)
        frontPerson = try c.decodeIfPresent(UUID.self, forKey: .frontPerson)
    }
}

/// How each aspect is sent, so only what's needed leaves the Mac.
enum ReferenceAspects {
    static let starter = [
        "Face/Looks", "Pose", "Wardrobe", "Expression", "Hair", "Body type", "Makeup", "Accessories", "Tattoos",
        "Lighting", "Color palette", "Background/Setting", "Style/Medium", "Composition/Camera", "Depth",
    ]

    /// Sent as a stick figure + text, or a painted figure (never the photo).
    static let pose: Set<String> = ["Pose"]
    /// The reference is a depth map: sent as is, read only for pose, orientation and 3D shape.
    static let depth = "Depth"
    /// Sent as a crop around the head.
    static let expression = "Expression"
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
