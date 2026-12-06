import Foundation

/// How long the model may think before answering, per provider. Less thinking answers much faster.
/// Sent as `reasoning.effort` (OpenAI, xAI) or `output_config.effort` (Claude), only to models that accept it.
enum ResponseSpeed: String, CaseIterable, Identifiable, Codable, Sendable {
    case fastest, fast, balanced, thorough

    var id: String { rawValue }

    /// Slowest first wins when several mods each set one (Thorough > Balanced > Fast > Fastest).
    var rank: Int { Self.allCases.firstIndex(of: self) ?? 0 }

    var symbol: String {
        switch self {
        case .fastest: "hare.fill"
        case .fast: "gauge.with.dots.needle.67percent"
        case .balanced: "gauge.with.dots.needle.50percent"
        case .thorough: "tortoise.fill"
        }
    }

    var title: String {
        switch self {
        case .fastest: "Fastest"
        case .fast: "Fast"
        case .balanced: "Balanced"
        case .thorough: "Thorough"
        }
    }

    func hint(for kind: AIProviderKind) -> String {
        switch self {
        case .fastest:
            kind == .xAI
                ? "Uses grok-4.3 with no thinking. About 5–7 s on Grok; pose direction can miss."
                : "Thinks as little as the model allows. Quickest; pose direction can miss."
        case .fast: "Thinks briefly. About 5–7 s on Grok; pose direction can miss."
        case .balanced: "Thinks a bit more. About 5 s on Grok, and gets the pose right. Recommended."
        case .thorough: "Thinks the most. About 30 s on Grok; the most accurate pose and details."
        }
    }

    /// The model and effort value to send. `effort` is nil when the model doesn't take one.
    func resolve(kind: AIProviderKind, model: String) -> (model: String, effort: String?) {
        let id = model.lowercased()
        switch kind {
        case .xAI:
            if self == .fastest { return ("grok-4.3", "none") }
            // Reasoning effort exists from grok-4.3 on; older models reject it.
            let takesEffort = ["grok-4.3", "grok-4.5", "grok-4.6", "grok-4.7", "grok-4.8", "grok-4.9", "grok-5"].contains { id.hasPrefix($0) }
            return (model, takesEffort ? level : nil)
        case .openAI:
            // Reasoning models (gpt-5 and later, o-series). gpt-6.2 rejects "none", so the floor is "low".
            let takesEffort = ["gpt-5", "gpt-6", "gpt-7", "o3", "o4"].contains { id.hasPrefix($0) }
            return (model, takesEffort ? level : nil)
        case .claude:
            // output_config.effort: Opus 4.5+, Sonnet 4.6+, Haiku 5.5+, Fable and Mythos. Errors on older ones.
            let older = ["claude-3", "claude-sonnet-4-5", "claude-sonnet-4-2", "claude-opus-4-1", "claude-opus-4-2", "claude-haiku-4"]
            let takesEffort = id.hasPrefix("claude-") && !older.contains { id.hasPrefix($0) } && id != "claude-sonnet-4" && id != "claude-opus-4"
            return (model, takesEffort ? level : nil)
        }
    }

    /// low / medium / high (Fastest falls back to low where "none" isn't accepted).
    private var level: String {
        switch self {
        case .fastest, .fast: "low"
        case .balanced: "medium"
        case .thorough: "high"
        }
    }
}
