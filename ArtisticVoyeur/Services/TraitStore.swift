import Foundation
import Observation

/// The user's library of character traits (chips under "Include Traits"), saved to traits.json.
@MainActor
@Observable
final class TraitStore {
    private static let fileName = "traits.json"

    static let starterTraits = [
        "Skinny", "Curvy", "Petite", "Athletic", "Muscular", "Tall", "Short", "Long Legs",
        "Freckles", "Tattoos", "Piercings", "Glasses", "Barefoot", "Long Hair", "Short Hair", "Beard",
    ]

    var traits: [String] {
        didSet { AppFiles.save(traits, to: Self.fileName) }
    }

    init() {
        traits = AppFiles.load([String].self, from: Self.fileName) ?? Self.starterTraits
    }

    /// Adds a trait if it's new (case-insensitive). Returns the stored name.
    @discardableResult
    func add(_ name: String) -> String? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if let existing = traits.first(where: { $0.caseInsensitiveCompare(trimmed) == .orderedSame }) { return existing }
        traits.append(trimmed)
        return trimmed
    }

    func rename(_ old: String, to new: String) {
        let trimmed = new.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let i = traits.firstIndex(of: old) else { return }
        traits[i] = trimmed
    }

    func remove(_ name: String) {
        traits.removeAll { $0 == name }
    }

    func move(from source: IndexSet, to destination: Int) {
        traits.move(fromOffsets: source, toOffset: destination)
    }

    func restoreStarters() {
        for trait in Self.starterTraits where !traits.contains(trait) { traits.append(trait) }
    }
}
