import Foundation

/// Text-to-image via the OpenAI-style Images API (xAI and OpenAI both offer it).
/// xAI: POST https://api.x.ai/v1/images/generations (model grok-imagine-image-2.0, $0.04/image per xAI docs).
/// OpenAI: POST https://api.openai.com/v1/images/generations (GPT Image models always return base64).
struct ImageGenerator: Sendable {
    let kind: AIProviderKind
    let apiKey: String
    let model: String
    /// "low", "medium" or "high" (lower is cheaper).
    var quality: String = "low"

    static let supported: [AIProviderKind] = [.xAI, .openAI]

    static func defaultModel(_ kind: AIProviderKind) -> String {
        kind == .openAI ? "gpt-image-2" : "grok-imagine-image-2.0"
    }

    private var baseURL: URL {
        URL(string: kind == .openAI ? "https://api.openai.com/v1" : "https://api.x.ai/v1")!
    }

    /// Returns the image bytes (PNG or JPEG).
    func generate(prompt: String, aspect: AspectRatio?) async throws -> Data {
        var body: [String: Any] = ["model": model, "prompt": prompt, "n": 1, "quality": quality]
        switch kind {
        case .openAI:
            // GPT Image sizes: square, portrait, landscape (or auto).
            if let aspect {
                body["size"] = aspect.width == aspect.height ? "1024x1024" : (aspect.width < aspect.height ? "1024x1536" : "1536x1024")
            }
        default:
            body["response_format"] = "b64_json"
            if let aspect { body["aspect_ratio"] = aspect.description }
        }

        var request = URLRequest(url: baseURL.appending(path: "images/generations"))
        request.httpMethod = "POST"
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try HTTP.json(body)

        let json = try HTTP.object(from: try await HTTP.send(request, provider: kind))
        await UsageLog.shared.recordImage(provider: kind, count: 1)
        guard let first = (json["data"] as? [[String: Any]])?.first else { throw ProviderError.emptyResponse(kind) }
        if let b64 = first["b64_json"] as? String, let data = Data(base64Encoded: b64) { return data }
        if let urlString = first["url"] as? String, let url = URL(string: urlString) {
            let (data, _) = try await HTTP.session.data(from: url)
            return data
        }
        throw ProviderError.emptyResponse(kind)
    }
}
