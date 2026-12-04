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
    }
}

/// How each aspect is sent, so only what's needed leaves the Mac.
enum ReferenceAspects {
    static let starter = [
        "Face/Looks", "Pose", "Wardrobe", "Expression", "Hair", "Body type", "Makeup", "Accessories", "Tattoos",
        "Lighting", "Color palette", "Background/Setting", "Style/Medium", "Composition/Camera",
    ]

    /// Sent as a stick figure + text only (never the photo).
    static let pose: Set<String> = ["Pose"]
    /// Sent as a crop around the head.
    static let head: Set<String> = ["Face/Looks", "Hair", "Expression", "Makeup"]
    /// Sent as close-ups of the drawn boxes when there are any.
    static let detail: Set<String> = ["Tattoos", "Accessories"]

    enum Kind { case pose, head, detail, whole }

    static func kind(of aspect: String) -> Kind {
        if pose.contains(aspect) { return .pose }
        if head.contains(aspect) { return .head }
        if detail.contains(aspect) { return .detail }
        // Custom tags are details (boxes) when boxes exist, else the whole (covered) image.
        return starter.contains(aspect) ? .whole : .detail
    }
}
