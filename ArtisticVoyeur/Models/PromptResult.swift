import Foundation

/// An image generated from a card's prompt (file stored next to the History entry).
struct GeneratedImage: Identifiable, Hashable, Codable, Sendable {
    var id: UUID = UUID()
    var date: Date = Date()
    /// nil for a result you added yourself (e.g. made on grok.com).
    var provider: AIProviderKind?
    var model: String
    var prompt: String
    var fileName: String
    var rating: Int?
}

/// One saved state of a card's prompt. Step 3 turns these into the full, persisted timeline.
struct PromptVersion: Identifiable, Hashable, Codable, Sendable {
    var id: UUID = UUID()
    var prompt: String
    var negativePrompt: String?
    var appliedMods: [String]
    var date: Date = Date()
    /// What made this version, e.g. "Analysis", "Mod: Black & White", "Manual edit".
    var cause: String
    var provider: AIProviderKind?
}

/// One generated prompt, tailored to one target, with its version history.
/// Your verdict after using a prompt in a generator.
enum PromptOutcome: String, Codable, CaseIterable, Sendable {
    case works, weak, refused

    var title: String {
        switch self {
        case .works: "Works"
        case .weak: "Weak"
        case .refused: "Refused"
        }
    }

    var symbol: String {
        switch self {
        case .works: "checkmark.seal.fill"
        case .weak: "minus.circle.fill"
        case .refused: "hand.raised.fill"
        }
    }

    var help: String {
        switch self {
        case .works: "Works: the generator made what you wanted"
        case .weak: "Weak: it ran, but the result missed"
        case .refused: "Refused: the generator wouldn't make it"
        }
    }
}

struct PromptResult: Identifiable, Hashable, Codable, Sendable {
    var id: UUID = UUID()
    var targetName: String
    var prompt: String
    var negativePrompt: String?
    /// Names of the mods baked into the current version.
    var appliedMods: [String] = []
    var versions: [PromptVersion] = []
    var versionIndex: Int = 0
    /// Your score, 1–10 (nil = not rated). Used to learn your taste for "Surprise Me".
    var rating: Int?
    /// Result images for this card (generated in the app or added by you), newest last.
    /// Optional so older History entries still load.
    var generations: [GeneratedImage]?
    /// Cached Organize classifications, one per prompt text (recent versions), so undo/redo needs no new call.
    var organizedCache: [OrganizedPrompt]?
    /// Changeable parts of the prompt (optional so older History entries still load).
    var variables: [PromptVariable]?
    /// How the prompt did in the generator you used it in (nil = not marked).
    var outcome: PromptOutcome?
    /// A character's locked "Face: …" sentence. While the current text contains it, later AI changes keep it
    /// word for word (the app puts it back if a change drops or rewords it).
    var faceLock: String?
    /// The character the face belongs to, and its seed, shown on the card.
    var characterName: String?
    var characterSeed: UInt32?

    /// True when this card's current text carries its locked face sentence.
    var hasFaceLock: Bool {
        guard let faceLock, !faceLock.isEmpty else { return false }
        return prompt.contains(faceLock)
    }

    /// The cached classification of the current text, if any.
    var currentOrganization: OrganizedPrompt? {
        organizedCache?.first { $0.prompt == prompt && $0.isValid }
    }

    mutating func cacheOrganization(_ organized: OrganizedPrompt) {
        var cache = (organizedCache ?? []).filter { $0.prompt != organized.prompt }
        cache.insert(organized, at: 0)
        organizedCache = Array(cache.prefix(12))
    }

    init(targetName: String, prompt: String, negativePrompt: String? = nil) {
        self.targetName = targetName
        self.prompt = prompt
        self.negativePrompt = negativePrompt
    }

    var canUndo: Bool { versionIndex > 0 }
    var canRedo: Bool { versionIndex < versions.count - 1 }

    /// True when the text was edited by hand since the last recorded version.
    var hasUncommittedEdit: Bool {
        guard versions.indices.contains(versionIndex) else { return false }
        let current = versions[versionIndex]
        return current.prompt != prompt || (current.negativePrompt ?? "") != (negativePrompt ?? "")
    }

    /// Records the current text as a new version at the end of the timeline.
    /// Nothing is ever dropped: changing a prompt after undoing keeps the undone versions in the timeline.
    mutating func record(cause: String, provider: AIProviderKind? = nil) {
        versions.append(PromptVersion(
            prompt: prompt, negativePrompt: negativePrompt, appliedMods: appliedMods, cause: cause, provider: provider
        ))
        versionIndex = versions.count - 1
    }

    /// Replaces the text (keeping this card's identity) and records it.
    mutating func update(prompt: String, negativePrompt: String?, mods: [String], cause: String, provider: AIProviderKind?) {
        commitManualEdit()
        var prompt = prompt
        // Keep the locked face sentence word for word (translations may translate it).
        if hasFaceLock, let faceLock, !cause.hasPrefix("Translated") {
            prompt = FaceCode.ensure(faceLock, in: prompt)
        }
        self.prompt = prompt
        self.negativePrompt = negativePrompt
        self.appliedMods = mods
        record(cause: cause, provider: provider)
    }

    mutating func commitManualEdit() {
        if hasUncommittedEdit { record(cause: "Manual edit") }
    }

    mutating func undo() {
        commitManualEdit()
        guard canUndo else { return }
        versionIndex -= 1
        restore()
    }

    mutating func redo() {
        guard canRedo else { return }
        versionIndex += 1
        restore()
    }

    private mutating func restore() {
        let version = versions[versionIndex]
        prompt = version.prompt
        negativePrompt = version.negativePrompt
        appliedMods = version.appliedMods
    }

    /// Brings back an earlier version as a new step in the timeline.
    mutating func restore(versionAt index: Int) {
        guard versions.indices.contains(index) else { return }
        commitManualEdit()
        guard index != versionIndex || hasUncommittedEdit else { return }
        let old = versions[index]
        prompt = old.prompt
        negativePrompt = old.negativePrompt
        appliedMods = old.appliedMods
        record(cause: "Revert to v\(index + 1)", provider: old.provider)
    }

    var currentCause: String? {
        versions.indices.contains(versionIndex) ? versions[versionIndex].cause : nil
    }
}
