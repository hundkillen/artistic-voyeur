import Foundation

/// One saved analysis: the image (stored next to this record), the settings used, and every
/// prompt card with its full version timeline.
struct HistoryEntry: Identifiable, Codable, Hashable, Sendable {
    var id: UUID = UUID()
    var createdAt: Date = Date()
    var updatedAt: Date = Date()
    var sourceName: String?
    /// Set when the entry started from a typed prompt instead of an image.
    var sourceText: String?
    var pixelWidth: Int
    var pixelHeight: Int
    var provider: AIProviderKind?
    var declined: [AIProviderKind] = []
    var targetNames: [String] = []
    var tasteful: Bool = false
    var results: [PromptResult] = []
    /// Chat with the assistant for this entry (optional so older entries still load).
    var chat: [ChatMessage]?
    /// Character card built from this entry, if any.
    var card: CharacterCard?
    /// Reference images (their files are ref-<id>.jpg next to entry.json).
    var references: [ReferenceImage]?
    /// Your tags / collections ("Portraits", "To try").
    var tags: [String]?

    /// Highest prompt rating in the entry (1–10), if any.
    var bestRating: Int? { results.flatMap(\.ratedVersions).map(\.rating).max() }
    func has(_ outcome: PromptOutcome) -> Bool { results.contains { $0.markedVersions.contains { $0.outcome == outcome } } }

    /// Every mod applied to any card, current or past.
    var usedMods: Set<String> {
        var names = Set<String>()
        for result in results {
            names.formUnion(result.appliedMods)
            for version in result.versions { names.formUnion(version.appliedMods) }
        }
        return names
    }

    var hasResultImages: Bool { results.contains { !($0.generations ?? []).isEmpty } }

    /// File name, or the first words of the first prompt for pasted images.
    var title: String {
        if let sourceName, !sourceName.isEmpty { return sourceName }
        if let sourceText {
            let words = sourceText.split(whereSeparator: \.isWhitespace).prefix(6).joined(separator: " ")
            if !words.isEmpty { return words + "…" }
        }
        let words = results.first?.prompt.split(whereSeparator: \.isWhitespace).prefix(6).joined(separator: " ")
        if let words, !words.isEmpty { return words + "…" }
        return "Pasted image"
    }

    /// Everything the sidebar search looks through: title and all prompt text, current and past.
    func matches(_ query: String) -> Bool {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return true }
        if title.lowercased().contains(q) { return true }
        if tags?.contains(where: { $0.lowercased().contains(q) }) == true { return true }
        if sourceText?.lowercased().contains(q) == true { return true }
        return results.contains { result in
            result.targetName.lowercased().contains(q)
                || result.prompt.lowercased().contains(q)
                || result.versions.contains { $0.prompt.lowercased().contains(q) }
        }
    }

    var isTextEntry: Bool { sourceText != nil }

    var allPromptsText: String {
        results.map { result in
            var block = "## \(result.targetName)\n\(result.prompt)"
            if let negative = result.negativePrompt { block += "\n\nNegative prompt: \(negative)" }
            return block
        }.joined(separator: "\n\n")
    }
}
