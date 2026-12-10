import Foundation

/// A photographer's or a visual style's look, kept on a mod (Photographers and Styles tabs). The mod's rules
/// are the profile text: researched online once (then reused offline) or written by the user, and editable.
/// The name is only a label here; it's never sent to an image generator.
struct StyleProfile: Codable, Hashable, Sendable {
    enum Kind: String, Codable, CaseIterable, Identifiable, Sendable {
        case photographer, style
        var id: String { rawValue }
        var title: String { self == .photographer ? "Photographer" : "Style" }
        var tabName: String { self == .photographer ? "Photographers" : "Styles" }
        var symbol: String { self == .photographer ? "camera" : "paintpalette" }
    }

    var kind: Kind
    /// The name that was (or will be) researched.
    var subject: String
    /// Pages the research used.
    var sources: [String] = []
    var researchedAt: Date?
    /// What the research said about itself (e.g. little was found).
    var note: String?

    /// What a profile mod changes; everything else in a prompt is locked (never the pose).
    static let lockedAspects = ["Style/Medium", "Lighting", "Color grade", "Camera & lens", "Mood", "Surroundings wear"]

    /// Removes sentences about young people. Profiles describe technique and aesthetics only, and the people
    /// in a prompt are always adults, so this can't be edited away.
    static func technicalOnly(_ text: String) -> String {
        let words = ["child", "children", "childhood", "kid", "kids", "teen", "teens", "teenage", "teenager", "teenagers",
                     "adolescent", "adolescents", "adolescence", "minor", "minors", "underage", "preteen", "youth", "youths",
                     "juvenile", "boy", "boys", "girl", "girls", "schoolgirl", "schoolboy", "puberty", "pubescent",
                     "young people", "youngsters", "infant", "baby", "babies", "toddler", "daughter", "daughters", "son", "sons"]
        var sentences: [String] = []
        text.enumerateSubstrings(in: text.startIndex..., options: .bySentences) { sentence, _, _, _ in
            guard let sentence else { return }
            let lower = sentence.lowercased()
            let young = words.contains { lower.range(of: "\\b\($0)\\b", options: .regularExpression) != nil }
            if !young { sentences.append(sentence) }
        }
        return sentences.joined().trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// What a web-search call gave.
struct WebResearch: Sendable {
    var text: String
    var sources: [String]
    var searches: Int
}
