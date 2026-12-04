import Foundation

/// Claude via the Anthropic Messages API.
struct AnthropicProvider: VisionProvider {
    let kind = AIProviderKind.claude
    let apiKey: String
    let model: String

    private let baseURL = URL(string: "https://api.anthropic.com/v1")!
    private let apiVersion = "2026-10-21"

    private func request(path: String, method: String) -> URLRequest {
        var request = URLRequest(url: baseURL.appending(path: path))
        request.httpMethod = method
        request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
        request.setValue(apiVersion, forHTTPHeaderField: "anthropic-version")
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        return request
    }

    func send(instructions: String, image: EncodedImage?) async throws -> String {
        var content: [[String: Any]] = []
        if let image {
            content.append([
                "type": "image",
                "source": ["type": "base64", "media_type": image.mediaType, "data": image.base64],
            ])
        }
        content.append(["type": "text", "text": instructions])

        // No temperature/top_p/top_k, thinking budget or assistant prefill: not accepted on this API version.
        let body: [String: Any] = [
            "model": model,
            "max_tokens": 16000,
            "messages": [["role": "user", "content": content]],
        ]

        var request = request(path: "messages", method: "POST")
        request.httpBody = try HTTP.json(body)
        let json = try HTTP.object(from: try await HTTP.send(request, provider: kind))

        let stopReason = json["stop_reason"] as? String
        if stopReason == "refusal" { throw ProviderError.refusal(kind) }

        let blocks = json["content"] as? [[String: Any]] ?? []
        let text = blocks
            .filter { $0["type"] as? String == "text" }
            .compactMap { $0["text"] as? String }
            .joined()
            .trimmingCharacters(in: .whitespacesAndNewlines)

        if stopReason == "max_tokens" { throw ProviderError.truncated(kind) }
        guard !text.isEmpty else { throw ProviderError.emptyResponse(kind) }
        return text
    }

    func validateKey() async throws {
        _ = try await HTTP.send(request(path: "models", method: "GET"), provider: kind)
    }
}
