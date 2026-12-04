import Foundation

/// One generated prompt, tailored to one target.
struct PromptResult: Identifiable, Hashable, Codable, Sendable {
    var id: UUID = UUID()
    var targetName: String
    var prompt: String
    var negativePrompt: String?
}
