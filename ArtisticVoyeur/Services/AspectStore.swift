import Foundation
import Observation

/// The editable list of reference tags ("Pose", "Hair", custom "+" tags), saved to aspects.json.
@MainActor
@Observable
final class AspectStore {
    private static let fileName = "aspects.json"

    var aspects: [String] {
        didSet { AppFiles.save(aspects, to: Self.fileName) }
    }

    init() {
        aspects = AppFiles.load([String].self, from: Self.fileName) ?? ReferenceAspects.starter
        // One-time: add the Depth tag for people whose tag list was saved before it existed.
        if !UserDefaults.standard.bool(forKey: "aspectDepthAdded") {
            UserDefaults.standard.set(true, forKey: "aspectDepthAdded")
            if !aspects.contains(ReferenceAspects.depth) { aspects.append(ReferenceAspects.depth) }
        }
    }

    @discardableResult
    func add(_ name: String) -> String? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if let existing = aspects.first(where: { $0.caseInsensitiveCompare(trimmed) == .orderedSame }) { return existing }
        aspects.append(trimmed)
        return trimmed
    }

    func rename(_ old: String, to new: String) {
        let trimmed = new.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let i = aspects.firstIndex(of: old) else { return }
        aspects[i] = trimmed
    }

    func remove(_ name: String) { aspects.removeAll { $0 == name } }

    func move(from source: IndexSet, to destination: Int) { aspects.move(fromOffsets: source, toOffset: destination) }

    func restoreStarters() {
        for aspect in ReferenceAspects.starter where !aspects.contains(aspect) { aspects.append(aspect) }
    }
}
