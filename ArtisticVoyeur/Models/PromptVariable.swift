import Foundation

/// A changeable part of a prompt ("hair color": dark brown | copper red | platinum blonde).
/// The prompt always holds the current value as plain text, so copying never needs brackets removed.
struct PromptVariable: Identifiable, Hashable, Codable, Sendable {
    var id = UUID()
    var name: String
    var options: [String]
    /// The text currently in the prompt.
    var current: String

    /// The value actually in the prompt: the current one, or another option (after undo). nil if none is there.
    func present(in prompt: String) -> String? {
        if prompt.contains(current) { return current }
        return options.sorted { $0.count > $1.count }.first { prompt.contains($0) }
    }

    /// The prompt contains none of the options any more (edited by hand or rewritten by a mod).
    func isMissing(in prompt: String) -> Bool { present(in: prompt) == nil }

    /// The prompt with every variable shown as [name] (for templates).
    static func template(_ prompt: String, variables: [PromptVariable]) -> String {
        variables.reduce(prompt) { text, variable in
            guard let value = variable.present(in: text), let range = text.range(of: value) else { return text }
            return text.replacingCharacters(in: range, with: "[\(variable.name)]")
        }
    }
}
