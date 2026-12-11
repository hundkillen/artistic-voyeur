import Foundation

/// A reusable (adult, fictional or consenting) character you can drop into any prompt.
struct SavedCharacter: Identifiable, Hashable, Codable, Sendable {
    var id: UUID = UUID()
    var name: String
    /// Look that must stay the same: build, face, hair, skin, distinctive marks. No clothing.
    var appearance: String
    /// Optional signature outfit; only used when `keepOutfit` is on.
    var outfit: String = ""
    var keepOutfit: Bool = false
    /// Small picture shown in lists (file in Characters/), if made from an image.
    var thumbFile: String?
    var created: Date = Date()
    /// Fixed face values, written into prompts as one locked "Face: …" sentence (optional so older files load).
    var face: FaceCode?
    /// A seed to reuse in generators that take one (shown and copied; never sent to the AI).
    var seed: UInt32?

    /// The locked sentence, if the face has any values.
    var faceSentence: String? { face?.sentence }
}

/// Why a character couldn't be saved from an image.
enum CharacterError: LocalizedError {
    case notAdult
    case noPerson

    var errorDescription: String? {
        switch self {
        case .notAdult: "Characters must be clearly adults"
        case .noPerson: "No clear person to describe"
        }
    }

    var recoverySuggestion: String? {
        switch self {
        case .notAdult: "The person in this image may be under 18, so it can't be saved as a character."
        case .noPerson: "Try an image with one clearly visible person, or write the description yourself."
        }
    }
}
