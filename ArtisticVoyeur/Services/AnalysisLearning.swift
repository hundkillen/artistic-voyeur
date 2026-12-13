import Foundation
import Observation

/// What one comparison says the prompt missed in the original, plus the user's own words about the result.
struct AnalysisMiss: Codable, Hashable, Sendable {
    /// The History entry, so the same miss has to show up on different images to count.
    var imageID: UUID
    var resultID: UUID
    var date: Date = Date()
    var missed: [String]
    var note: String?
}

/// Learns what the analysis tends to miss, across all images: collects misses from Compare & Improve and, now and
/// then, asks for one general rule. Saved rules are added to the instructions of every analysis. Saved to
/// analysis-learning.json; texts only, never images.
@MainActor
@Observable
final class AnalysisLearning {
    static let shared = AnalysisLearning()
    private static let fileName = "analysis-learning.json"
    /// New images with misses needed before it looks for a pattern again.
    static let imagesPerCheck = 3
    private static let keep = 120

    struct Suggestion: Codable, Hashable, Sendable {
        var text: String
        /// How many different images it was seen on.
        var images: Int
    }

    private struct Stored: Codable {
        var isOn: Bool?
        var rules: [TargetLesson] = []
        var misses: [AnalysisMiss] = []
        var skipped: [String] = []
        var suggestion: Suggestion?
        var checked: [UUID] = []
    }

    private var stored: Stored {
        didSet { AppFiles.save(stored, to: Self.fileName) }
    }
    @ObservationIgnored private var isChecking = false

    init() { stored = AppFiles.load(Stored.self, from: Self.fileName) ?? Stored() }

    /// Looking for general rules (a small text call now and then). Saved rules are used either way.
    var isOn: Bool {
        get { stored.isOn ?? true }
        set { stored.isOn = newValue }
    }
    var rules: [TargetLesson] {
        get { stored.rules }
        set { stored.rules = newValue }
    }
    var suggestion: Suggestion? { stored.suggestion }
    var misses: [AnalysisMiss] { stored.misses }
    var imageCount: Int { Set(stored.misses.map(\.imageID)).count }

    /// The analysis guidance with the saved rules after it.
    func guidance(adding to: String) -> String {
        let active = rules.filter(\.isOn).map { $0.text.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        guard !active.isEmpty else { return to }
        let base = to.trimmingCharacters(in: .whitespacesAndNewlines)
        return (base.isEmpty ? PromptBuilder.defaultGuidance : base)
            + "\n\nLearned from earlier results, easily missed; check these in every image:" + active.map { "\n- " + $0 }.joined()
    }

    /// Keeps what a comparison showed; comparing the same result again replaces it.
    func record(_ miss: AnalysisMiss) {
        guard isOn, !miss.missed.isEmpty || miss.note?.isEmpty == false else { return }
        var list = stored.misses.filter { $0.resultID != miss.resultID }
        list.append(miss)
        stored.misses = Array(list.suffix(Self.keep))
    }

    /// Time to look for a pattern: enough images that weren't part of the last look.
    var isDue: Bool {
        isOn && !isChecking && suggestion == nil
            && Set(stored.misses.map(\.imageID)).subtracting(stored.checked).count >= Self.imagesPerCheck
    }

    /// The latest images with everything noted about them.
    private var recentImages: [[AnalysisMiss]] {
        var order: [UUID] = []
        for miss in stored.misses.reversed() where !order.contains(miss.imageID) { order.append(miss.imageID) }
        return order.prefix(15).map { id in stored.misses.filter { $0.imageID == id } }
    }

    /// Asks for a rule when it's due. A failed call changes nothing, so it's tried again after the next comparison.
    func checkIfDue(_ ask: (String) async throws -> String) async {
        guard isDue else { return }
        isChecking = true
        defer { isChecking = false }
        let images = recentImages
        let checked = Set(stored.misses.map(\.imageID))
        let instructions = PromptBuilder.analysisRuleInstructions(images: images, known: rules.map(\.text), skipped: stored.skipped)
        guard let reply = try? await ask(instructions), let object = PromptResponseParser.jsonObject(in: reply) else { return }
        stored.checked = Array(checked)
        let seen = Set((object["images"] as? [Any] ?? []).compactMap { ($0 as? NSNumber)?.intValue }).filter { (1...images.count).contains($0) }
        guard seen.count >= 2, let rule = TargetLesson.usable(object["rule"] as? String, known: rules.map(\.text) + stored.skipped) else { return }
        stored.suggestion = Suggestion(text: rule, images: seen.count)
    }

    func answer(save: Bool) {
        guard let suggestion else { return }
        if save { stored.rules.append(TargetLesson(text: suggestion.text)) } else { stored.skipped = Array((stored.skipped + [suggestion.text]).suffix(40)) }
        stored.suggestion = nil
    }

    /// Forgets the collected misses; saved rules stay.
    func forgetMisses() {
        stored.misses = []
        stored.checked = []
        stored.suggestion = nil
    }
}

extension SettingsStore {
    /// The analysis guidance as it's sent: the user's text plus the learned rules.
    var guidanceWithRules: String { AnalysisLearning.shared.guidance(adding: analysisGuidance) }
}
