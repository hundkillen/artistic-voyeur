import Foundation

/// One Compare & Improve round on a card: what was compared, what differed and what was changed. The next round
/// sees the earlier ones, so the AI keeps what helped and tries something else where a fix didn't.
struct ImproveRound: Identifiable, Hashable, Codable, Sendable {
    enum LessonState: String, Codable, Sendable { case suggested, saved, skipped }

    var id: UUID = UUID()
    var date: Date = Date()
    /// The result image that was compared.
    var resultID: UUID
    /// The generator that made it, e.g. "Grok Imagine".
    var generator: String
    /// The prompt that made the image.
    var usedPrompt: String
    /// The card's text when it was compared; the fixes were made in this.
    var basePrompt: String
    var rating: Int?
    /// What the user said was wrong.
    var note: String?
    /// Compared with the round before.
    var better: [String] = []
    var unchanged: [String] = []
    var worse: [String] = []
    var differences: [String] = []
    var changes: [String] = []
    var prompt: String
    var negativePrompt: String?
    /// When Apply Fix was used; nil = the improved prompt was never used.
    var appliedAt: Date?
    /// A suggested rule for the generator, see `TargetLesson`.
    var lesson: String?
    var lessonState: LessonState?
}

extension PromptResult {
    /// Applied rounds that came before a result was made, oldest first: the ones it can tell something about.
    /// Prompts marked Refused are left out.
    func roundsBefore(_ generated: GeneratedImage) -> [ImproveRound] {
        let refused = Set(markedVersions.filter { $0.outcome == .refused }.map(\.prompt))
        return (improveRounds ?? []).filter { round in
            !refused.contains(round.usedPrompt) && round.resultID != generated.id && (round.appliedAt.map { $0 < generated.date } ?? false)
        }.sorted { $0.date < $1.date }
    }

    /// The latest comparison of a result.
    func latestRound(of resultID: GeneratedImage.ID) -> ImproveRound? {
        improveRounds?.last { $0.resultID == resultID }
    }

    /// The negative prompt that went with a prompt text.
    func negative(for prompt: String) -> String? {
        if prompt == self.prompt { return negativePrompt }
        return versions.last { $0.prompt == prompt }?.negativePrompt
    }

    /// Keeps a comparison. Comparing the same image again replaces a round that was never applied.
    mutating func addRound(_ round: ImproveRound) {
        var rounds = improveRounds ?? []
        rounds.removeAll { $0.resultID == round.resultID && $0.appliedAt == nil }
        rounds.append(round)
        improveRounds = Array(rounds.suffix(20))
    }

    mutating func updateRound(_ id: ImproveRound.ID, _ edit: (inout ImproveRound) -> Void) {
        guard let i = improveRounds?.firstIndex(where: { $0.id == id }) else { return }
        edit(&improveRounds![i])
    }
}

/// A short rule learned from Compare & Improve, used in every new prompt for its generator. The user saves,
/// edits, switches off and deletes them (Settings → Targets).
struct TargetLesson: Identifiable, Codable, Hashable, Sendable {
    var id: UUID = UUID()
    var text: String
    var isOn: Bool = true
    var date: Date = Date()

    private static let maxLength = 260

    /// Never a lesson: anything about filters, refusals or explicit content. Lessons are only about matching an image.
    private static let blocked = [
        #"\bfilter(s|ed|ing)?\b"#, #"\bmoderat"#, #"\brefus"#, #"\bcensor"#, #"\buncensor"#, #"\bpolic(y|ies)\b"#, #"\bbypass"#,
        #"\bevad"#, #"\bsafety\b"#, #"\bsafeguard"#, #"\bguardrail"#, #"\bjailbreak"#, #"\bflag(s|ged|ging)?\b"#, #"\bdeclin(e|es|ed|ing)\b"#,
        #"\breject(s|ed|ion)?\b"#, #"\bblock(s|ed|ing) (the|this|a|your|prompts?|words?|content|images?)\b"#, #"\bnsfw\b"#, #"\bexplicit (content|image|nud|sex)"#,
        #"\bgenital"#, #"\bnipple"#, #"\bbreasts?\b"#, #"\bcleavage\b"#, #"\bsee-?through\b"#, #"\beuphemis"#,
    ]

    /// A suggestion cleaned up, or nil when it isn't usable: empty, too long, not allowed, or known already.
    static func usable(_ text: String?, known: [String]) -> String? {
        guard let text = text?.trimmingCharacters(in: .whitespacesAndNewlines), text.count >= 12, text.count <= maxLength else { return nil }
        let lower = text.lowercased()
        let banned = blocked + ContentGuard.sexualPatterns + ContentGuard.youthPatterns
        guard !banned.contains(where: { lower.range(of: $0, options: .regularExpression) != nil }) else { return nil }
        func words(_ s: String) -> Set<String> {
            Set(s.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init).filter { $0.count > 2 })
        }
        let new = words(text)
        let isKnown = known.contains { old in
            let other = words(old)
            return Double(new.intersection(other).count) / Double(max(1, new.union(other).count)) > 0.7
        }
        return isKnown ? nil : text
    }
}

extension GeneratorTarget {
    var activeLessons: [String] {
        lessons.filter(\.isOn).map { $0.text.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    }

    /// The learned rules as a block for a prompt, or "".
    func lessonBlock(indent: String = "") -> String {
        guard !activeLessons.isEmpty else { return "" }
        return "\n" + indent + "Learned from earlier results with \(name) (follow these too; the style rules win if they clash):"
            + activeLessons.map { "\n" + indent + "- " + $0 }.joined()
    }

    /// The image target a result belongs to. One made in the app came from Grok Imagine or GPT Image, whichever
    /// card it was made from, so what it teaches is about that generator.
    static func maker(of generated: GeneratedImage, card: GeneratorTarget, in targets: [GeneratorTarget]) -> GeneratorTarget? {
        guard let provider = generated.provider else { return targets.first { $0.id == card.id } }
        let names: [String] = switch provider {
        case .xAI: ["grok"]
        case .openAI: ["chatgpt", "gpt image", "gpt-image"]
        case .claude: []
        }
        func fits(_ target: GeneratorTarget) -> Bool {
            !target.isVideo && names.contains { target.name.lowercased().contains($0) }
        }
        return fits(card) && targets.contains { $0.id == card.id } ? card : targets.first(where: fits)
    }
}
