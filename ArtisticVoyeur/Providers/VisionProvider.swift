import Foundation

/// A model service that takes instructions (and optionally an image) and returns text.
///
/// Step 1 uses `analyze(image:instructions:)`. Later steps (quick modifiers, AI-assisted
/// mod creation) can reuse the same providers for text-only calls via `complete(instructions:)`.
protocol VisionProvider: Sendable {
    var kind: AIProviderKind { get }
    var model: String { get }

    /// Sends one user turn and returns the model's text output.
    func send(instructions: String, image: EncodedImage?) async throws -> String

    /// Makes a cheap authenticated request to check that the API key works.
    func validateKey() async throws
}

extension VisionProvider {
    func analyze(image: EncodedImage, instructions: String) async throws -> String {
        try await send(instructions: instructions, image: image)
    }

    func complete(instructions: String) async throws -> String {
        try await send(instructions: instructions, image: nil)
    }
}

enum ProviderFactory {
    static func make(_ kind: AIProviderKind, apiKey: String, model: String) -> VisionProvider {
        switch kind {
        case .claude:
            AnthropicProvider(apiKey: apiKey, model: model)
        case .openAI:
            ResponsesAPIProvider(
                kind: .openAI, apiKey: apiKey, model: model,
                baseURL: URL(string: "https://api.openai.com/v1")!
            )
        case .xAI:
            ResponsesAPIProvider(
                kind: .xAI, apiKey: apiKey, model: model,
                baseURL: URL(string: "https://api.x.ai/v1")!
            )
        }
    }
}
