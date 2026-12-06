import Foundation

/// Claude via the Anthropic Messages API.
struct AnthropicProvider: VisionProvider {
    let kind = AIProviderKind.claude
    let apiKey: String
    let model: String
    /// output_config.effort ("low"/"medium"/"high"), nil to use the model's default.
    var effort: String?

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

    func send(instructions: String, images: [ImagePart]) async throws -> String {
        var content: [[String: Any]] = []
        for part in images {
            if let caption = part.caption { content.append(["type": "text", "text": caption]) }
            content.append([
                "type": "image",
                "source": ["type": "base64", "media_type": part.image.mediaType, "data": part.image.base64],
            ])
        }
        content.append(["type": "text", "text": instructions])

        // No temperature/top_p/top_k, thinking budget or assistant prefill: not accepted on this API version.
        // Thinking depth is set with output_config.effort (Settings → Providers → Speed).
        var body: [String: Any] = [
            "model": model,
            "max_tokens": 16000,
            "messages": [["role": "user", "content": content]],
        ]
        if let effort { body["output_config"] = ["effort": effort] }

        var request = request(path: "messages", method: "POST")
        request.httpBody = try HTTP.json(body)
        let started = ContinuousClock.now
        let json = try HTTP.object(from: try await HTTP.send(request, provider: kind))
        let waited = started.duration(to: .now)

        if let usage = json["usage"] as? [String: Any] {
            let input = usage["input_tokens"] as? Int ?? 0, output = usage["output_tokens"] as? Int ?? 0
            await UsageLog.shared.recordText(provider: kind, input: input, output: output)
        }
        await logCall(waited: waited, uploadBytes: request.httpBody?.count ?? 0, instructions: instructions, usage: json["usage"] as? [String: Any])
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
