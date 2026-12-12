import Foundation
import Observation

/// The user's own saved expressions (expressions.json). The built-in ones are `FaceExpression.starters`.
@MainActor
@Observable
final class ExpressionStore {
    static let shared = ExpressionStore()
    static let fileName = "expressions.json"

    private(set) var saved: [ExpressionPreset] {
        didSet { AppFiles.save(saved, to: Self.fileName) }
    }

    private init() {
        saved = AppFiles.load([ExpressionPreset].self, from: Self.fileName) ?? []
    }

    /// Saves an expression; the same name replaces the old one.
    func save(_ face: FaceExpression, name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        if let i = saved.firstIndex(where: { $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame }) {
            saved[i].face = face
        } else {
            saved.append(ExpressionPreset(name: name, face: face))
        }
    }

    func delete(_ id: ExpressionPreset.ID) { saved.removeAll { $0.id == id } }
}
