import Foundation
import Observation

/// The list of generator targets, saved to targets.json whenever it changes.
@MainActor
@Observable
final class TargetStore {
    private static let fileName = "targets.json"

    /// Stored in any order; shown and analyzed alphabetically via `sortedTargets`.
    var targets: [GeneratorTarget] {
        didSet { AppFiles.save(targets, to: Self.fileName) }
    }

    /// Indices of `targets` in alphabetical order, for bindings in lists.
    var sortedIndices: [Int] {
        targets.indices.sorted {
            targets[$0].name.localizedCaseInsensitiveCompare(targets[$1].name) == .orderedAscending
        }
    }

    var sortedTargets: [GeneratorTarget] { sortedIndices.map { targets[$0] } }

    init() {
        targets = AppFiles.load([GeneratorTarget].self, from: Self.fileName) ?? GeneratorTarget.defaults
        // Once: give existing setups the new (switched-off) video targets.
        let key = "addedVideoTargets"
        if !UserDefaults.standard.bool(forKey: key) {
            for video in GeneratorTarget.videoDefaults where !targets.contains(where: { $0.name == video.name }) {
                targets.append(video)
            }
            UserDefaults.standard.set(true, forKey: key)
        }
        // Once: newer image targets (switched off).
        let imageKey = "addedZImageTurbo"
        if !UserDefaults.standard.bool(forKey: imageKey) {
            for target in GeneratorTarget.newImageDefaults where !targets.contains(where: { $0.name == target.name }) {
                targets.append(target)
            }
            UserDefaults.standard.set(true, forKey: imageKey)
            // didSet doesn't run in init: save so the addition survives the next launch.
            AppFiles.save(targets, to: Self.fileName)
        }
    }

    var videoTargets: [GeneratorTarget] { sortedTargets.filter(\.isVideo) }

    var enabledTargets: [GeneratorTarget] { sortedTargets.filter(\.isEnabled) }

    func index(of id: GeneratorTarget.ID?) -> Int? {
        guard let id else { return nil }
        return targets.firstIndex { $0.id == id }
    }

    @discardableResult
    func addTarget() -> GeneratorTarget {
        var name = "New Target"
        var n = 2
        while targets.contains(where: { $0.name == name }) { name = "New Target \(n)"; n += 1 }
        let target = GeneratorTarget(
            name: name,
            styleRules: "Write a detailed natural-language paragraph describing the image."
        )
        targets.append(target)
        return target
    }

    func remove(id: GeneratorTarget.ID) {
        targets.removeAll { $0.id == id }
    }

    func move(from source: IndexSet, to destination: Int) {
        targets.move(fromOffsets: source, toOffset: destination)
    }

    func setAll(enabled: Bool, video: Bool? = nil) {
        for i in targets.indices where video == nil || targets[i].isVideo == video { targets[i].isEnabled = enabled }
    }

    /// Image generators (Analysis tab) or video generators (Video tab).
    func targets(video: Bool) -> [GeneratorTarget] { sortedTargets.filter { $0.isVideo == video } }

    /// The built-in targets and rules; what was learned about them stays.
    func restoreDefaults() {
        let learned = Dictionary(targets.map { ($0.name, $0.lessons) }, uniquingKeysWith: { a, _ in a })
        targets = GeneratorTarget.defaults.map { target in
            var target = target
            target.lessons = learned[target.name] ?? []
            return target
        }
    }

    func addLesson(_ text: String, to id: GeneratorTarget.ID) {
        guard let i = index(of: id), !targets[i].lessons.contains(where: { $0.text == text }) else { return }
        targets[i].lessons.append(TargetLesson(text: text))
    }
}
