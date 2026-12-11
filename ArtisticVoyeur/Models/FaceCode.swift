import Foundation

/// One fixed facial feature of a Face Code. Every option has exactly one phrase, so the same code always
/// writes the same words into a prompt.
enum FaceTrait: String, CaseIterable, Codable, Sendable, Identifiable {
    case faceShape, jaw, cheekbones, chin
    case eyeShape, eyeSize, eyeSpacing, eyeTilt, eyelids, eyeColor
    case browShape, browThickness
    case noseBridge, noseTip, noseWidth, noseLength
    case lipFullness, lipShape, mouthWidth
    case skinTone, undertone, skinTexture
    case hairColor, hairTexture
    case mark1, mark2

    var id: String { rawValue }

    var title: String {
        switch self {
        case .faceShape: "Face shape"
        case .jaw: "Jaw"
        case .cheekbones: "Cheekbones"
        case .chin: "Chin"
        case .eyeShape: "Eye shape"
        case .eyeSize: "Eye size"
        case .eyeSpacing: "Eye spacing"
        case .eyeTilt: "Eye tilt"
        case .eyelids: "Eyelids"
        case .eyeColor: "Eye color"
        case .browShape: "Brow shape"
        case .browThickness: "Brow thickness"
        case .noseBridge: "Nose bridge"
        case .noseTip: "Nose tip"
        case .noseWidth: "Nose width"
        case .noseLength: "Nose length"
        case .lipFullness: "Lip fullness"
        case .lipShape: "Lip shape"
        case .mouthWidth: "Mouth width"
        case .skinTone: "Skin tone"
        case .undertone: "Undertone"
        case .skinTexture: "Skin texture"
        case .hairColor: "Hair color"
        case .hairTexture: "Hair texture"
        case .mark1: "Mark"
        case .mark2: "Second mark"
        }
    }

    var group: String {
        switch self {
        case .faceShape, .jaw, .cheekbones, .chin: "Face"
        case .eyeShape, .eyeSize, .eyeSpacing, .eyeTilt, .eyelids, .eyeColor, .browShape, .browThickness: "Eyes and brows"
        case .noseBridge, .noseTip, .noseWidth, .noseLength: "Nose"
        case .lipFullness, .lipShape, .mouthWidth: "Mouth"
        case .skinTone, .undertone, .skinTexture, .hairColor, .hairTexture, .mark1, .mark2: "Skin, hair and marks"
        }
    }

    /// Ordered from less to more, shown as a slider; the others are a menu.
    var isScale: Bool {
        switch self {
        case .eyeSize, .eyeSpacing, .eyeTilt, .browThickness, .noseWidth, .noseLength, .lipFullness, .mouthWidth, .skinTone, .undertone:
            true
        default:
            false
        }
    }

    /// Measured on this Mac by "Measure Face" (Apple Vision landmarks).
    var isMeasurable: Bool {
        switch self {
        case .faceShape, .eyeShape, .eyeSize, .eyeSpacing, .eyeTilt, .browShape, .noseWidth, .noseLength, .lipFullness, .mouthWidth:
            true
        default:
            false
        }
    }

    /// The fixed phrases. Value 0 means "not set" and writes nothing; value n uses options[n - 1].
    var options: [String] {
        switch self {
        case .faceShape: ["oval face", "round face", "heart-shaped face", "square face", "long, narrow face", "diamond-shaped face"]
        case .jaw: ["softly rounded jawline", "defined, angular jawline", "strong, wide jawline", "narrow, tapered jawline"]
        case .cheekbones: ["high, prominent cheekbones", "soft, full cheeks", "flat, low cheekbones", "sculpted cheekbones with slightly hollow cheeks"]
        case .chin: ["small, rounded chin", "pointed chin", "square chin", "cleft chin", "prominent chin", "slightly receding chin"]
        case .eyeShape: ["almond-shaped eyes", "round eyes", "hooded eyes", "monolid eyes", "deep-set eyes", "narrow eyes"]
        case .eyeSize: ["small eyes", "medium-sized eyes", "large eyes"]
        case .eyeSpacing: ["close-set eyes", "evenly spaced eyes", "wide-set eyes"]
        case .eyeTilt: ["outer eye corners tilting down", "level eye corners", "outer eye corners tilting up"]
        case .eyelids: ["defined eyelid creases", "heavy upper eyelids", "smooth eyelids with no visible crease"]
        case .eyeColor: ["dark brown eyes", "light brown eyes", "hazel eyes", "amber eyes", "green eyes", "grey-green eyes", "grey eyes", "grey-blue eyes", "light blue eyes", "deep blue eyes"]
        case .browShape: ["straight brows", "softly arched brows", "high-arched brows", "angled brows"]
        case .browThickness: ["thin brows", "medium brows", "thick, full brows"]
        case .noseBridge: ["straight nose bridge", "slightly curved, aquiline nose bridge", "low, flat nose bridge", "small bump on the nose bridge", "slightly scooped nose bridge"]
        case .noseTip: ["rounded nose tip", "narrow, pointed nose tip", "slightly upturned nose tip", "slightly downturned nose tip", "broad, bulbous nose tip"]
        case .noseWidth: ["narrow nose", "medium-width nose", "wide nose"]
        case .noseLength: ["short nose", "medium-length nose", "long nose"]
        case .lipFullness: ["thin lips", "medium lips", "full lips", "very full lips"]
        case .lipShape: ["defined cupid's bow", "soft, rounded cupid's bow", "fuller lower lip", "fuller upper lip", "lip corners turned slightly down", "lip corners turned slightly up"]
        case .mouthWidth: ["small mouth", "medium-width mouth", "wide mouth"]
        case .skinTone: ["very fair skin", "fair skin", "light skin", "light olive skin", "olive skin", "tan skin", "light brown skin", "medium brown skin", "dark brown skin", "deep brown skin"]
        case .undertone: ["cool undertones", "neutral undertones", "warm undertones"]
        case .skinTexture: ["smooth skin", "natural skin texture with visible pores", "slightly weathered skin", "skin with a soft natural sheen"]
        case .hairColor: ["black hair", "dark brown hair", "medium brown hair", "light brown hair", "dark blonde hair", "golden blonde hair", "platinum blonde hair", "strawberry blonde hair", "auburn hair", "copper red hair", "grey hair", "silver hair"]
        case .hairTexture: ["straight hair texture", "wavy hair texture", "curly hair texture", "tightly coiled hair texture"]
        case .mark1, .mark2: ["light freckles across the nose and cheeks", "dense freckles", "small beauty mark above the upper lip", "small beauty mark on one cheek", "faint scar through one eyebrow", "dimples in both cheeks", "small gap between the front teeth", "faint smile lines"]
        }
    }
}

/// A character's face as fixed values. It never goes into a prompt as a code: the app writes it out as the
/// same "Face: …" sentence every time, and keeps that sentence word for word through later changes.
struct FaceCode: Codable, Hashable, Sendable {
    /// Trait → option number (1-based; missing or 0 = not set).
    var values: [String: Int] = [:]

    static let prefix = "FC1-"
    /// Every locked sentence starts with this, so the app can find it again.
    static let lockLead = "Face: "

    subscript(trait: FaceTrait) -> Int {
        get { min(max(values[trait.rawValue] ?? 0, 0), trait.options.count) }
        set { values[trait.rawValue] = newValue <= 0 ? nil : min(newValue, trait.options.count) }
    }

    var isEmpty: Bool { FaceTrait.allCases.allSatisfy { self[$0] == 0 } }

    func phrase(_ trait: FaceTrait) -> String? {
        let value = self[trait]
        return value > 0 ? trait.options[value - 1] : nil
    }

    /// The exact sentence that goes into prompts, e.g. "Face: oval face, high, prominent cheekbones, …".
    var sentence: String? {
        var parts = FaceTrait.allCases.compactMap { phrase($0) }
        if self[.mark1] > 0, self[.mark1] == self[.mark2], let last = parts.indices.last { parts.remove(at: last) }
        guard !parts.isEmpty else { return nil }
        return Self.lockLead + parts.joined(separator: "; ") + "."
    }

    /// Short text to copy and paste, e.g. "FC1-3201A…": one base-36 digit per trait, in a fixed order.
    var code: String {
        Self.prefix + FaceTrait.allCases.map { String(self[$0], radix: 36).uppercased() }.joined()
    }

    init() {}

    /// Reads a pasted code; nil when it isn't one.
    init?(code text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard trimmed.hasPrefix(Self.prefix) else { return nil }
        let digits = Array(trimmed.dropFirst(Self.prefix.count))
        guard !digits.isEmpty, digits.count <= FaceTrait.allCases.count else { return nil }
        var face = FaceCode()
        for (trait, digit) in zip(FaceTrait.allCases, digits) {
            guard let value = Int(String(digit), radix: 36) else { return nil }
            face[trait] = value
        }
        self = face
    }

    // MARK: Keeping the sentence in a prompt

    /// Puts the locked sentence back when a change dropped or reworded it: removes any other "Face: …"
    /// sentence, then places it right after the first sentence (the age line).
    static func ensure(_ sentence: String, in prompt: String) -> String {
        guard !prompt.contains(sentence) else { return prompt }
        var text = prompt
        while let range = text.range(of: lockLead), let end = text[range.upperBound...].firstIndex(of: ".") {
            var upper = text.index(after: end)
            while upper < text.endIndex, text[upper] == " " { upper = text.index(after: upper) }
            text.removeSubrange(range.lowerBound..<upper)
        }
        if let firstEnd = text.range(of: ". ") {
            text.insert(contentsOf: " " + sentence, at: text.index(after: firstEnd.lowerBound))
            return text
        }
        return sentence + " " + text
    }
}
