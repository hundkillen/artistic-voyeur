import Foundation

/// A model service that takes instructions (and optionally an image) and returns text.
///
/// Step 1 uses `analyze(image:instructions:)`. Later steps (quick modifiers, AI-assisted
/// mod creation) can reuse the same providers for text-only calls via `complete(instructions:)`.
protocol VisionProvider: Sendable {
    var kind: AIProviderKind { get }
    var model: String { get }
    /// Thinking effort sent with each request (nil = model default).
    var effort: String? { get }

    /// Sends one user turn: labelled images (in order), then the instructions. Returns the model's text.
    func send(instructions: String, images: [ImagePart]) async throws -> String

    /// Like `send(instructions:images:)`, but the model may call `tools` first. Each call goes to `handler`, its
    /// answer is sent back, and this repeats (at most `ToolSpec.maxRounds` requests) until the model answers.
    func send(instructions: String, images: [ImagePart], tools: [ToolSpec], handler: ToolHandler?) async throws -> String

    /// A text-only call where the model may search the web (the provider's own web search tool, at most
    /// `maxSearches` searches). Returns the answer and the pages it used.
    func research(instructions: String, maxSearches: Int) async throws -> WebResearch

    /// Makes a cheap authenticated request to check that the API key works.
    func validateKey() async throws
}

/// A function the model may call (provider tool calling). `parameters` is a JSON Schema object.
struct ToolSpec: @unchecked Sendable {
    let name: String
    let description: String
    let parameters: [String: Any]

    /// Requests per message, tool rounds included.
    static let maxRounds = 8
}

/// One tool call from the model; `arguments` is the decoded JSON input.
struct ToolCall: @unchecked Sendable {
    let id: String
    let name: String
    let arguments: [String: Any]
}

/// Runs a tool call and returns what to tell the model.
typealias ToolHandler = @Sendable (ToolCall) async -> String

/// An image in a request, with an optional caption sent just before it ("Image 2: reference A, head crop").
struct ImagePart: Sendable {
    var caption: String?
    var image: EncodedImage
}

extension VisionProvider {
    func send(instructions: String, image: EncodedImage?) async throws -> String {
        try await send(instructions: instructions, images: image.map { [ImagePart(caption: nil, image: $0)] } ?? [])
    }

    func analyze(images: [ImagePart], instructions: String) async throws -> String {
        try await send(instructions: instructions, images: images)
    }

    func analyze(image: EncodedImage, instructions: String) async throws -> String {
        try await send(instructions: instructions, image: image)
    }

    func complete(instructions: String) async throws -> String {
        try await send(instructions: instructions, image: nil)
    }
}

enum ProviderFactory {
    static func make(_ kind: AIProviderKind, apiKey: String, model: String, effort: String? = nil) -> VisionProvider {
        switch kind {
        case .claude:
            AnthropicProvider(apiKey: apiKey, model: model, effort: effort)
        case .openAI:
            ResponsesAPIProvider(
                kind: .openAI, apiKey: apiKey, model: model, effort: effort,
                baseURL: URL(string: "https://api.openai.com/v1")!
            )
        case .xAI:
            ResponsesAPIProvider(
                kind: .xAI, apiKey: apiKey, model: model, effort: effort,
                baseURL: URL(string: "https://api.x.ai/v1")!
            )
        }
    }
}

extension VisionProvider {
    /// Times one request in Settings → Usage → Speed (and the "timing" log).
    func logCall(waited: Duration, body: Data?, instructions: String, usage: [String: Any]?) async {
        let seconds = Double(waited.components.seconds) + Double(waited.components.attoseconds) / 1e18
        // Read model and effort back from the request that was actually sent.
        let sent = body.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
        let sentModel = sent["model"] as? String ?? model
        let sentEffort = ((sent["reasoning"] ?? sent["output_config"]) as? [String: Any])?["effort"] as? String
        let uploadBytes = body?.count ?? 0
        let details = usage?["output_tokens_details"] as? [String: Any]
        let call = UsageLog.Call(
            label: CallContext.label, provider: kind.rawValue, model: sentModel, effort: sentEffort, seconds: seconds,
            uploadBytes: uploadBytes, instructionChars: instructions.count,
            inputTokens: usage?["input_tokens"] as? Int ?? 0, outputTokens: usage?["output_tokens"] as? Int ?? 0,
            reasoningTokens: details?["reasoning_tokens"] as? Int, runID: CallContext.runID
        )
        await UsageLog.shared.recordCall(call)
    }
}
