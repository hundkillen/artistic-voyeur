import Foundation

/// OpenAI and xAI (Grok) both speak the Responses API, so they share this implementation.
struct ResponsesAPIProvider: VisionProvider {
    let kind: AIProviderKind
    let apiKey: String
    let model: String
    /// reasoning.effort ("none"/"low"/"medium"/"high"), nil to use the model's default.
    var effort: String?
    let baseURL: URL

    private func request(path: String, method: String) -> URLRequest {
        var request = URLRequest(url: baseURL.appending(path: path))
        request.httpMethod = method
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        return request
    }

    func send(instructions: String, images: [ImagePart]) async throws -> String {
        var content: [[String: Any]] = []
        for part in images {
            if let caption = part.caption { content.append(["type": "input_text", "text": caption]) }
            content.append(["type": "input_image", "image_url": part.image.dataURL, "detail": "high"])
        }
        content.append(["type": "input_text", "text": instructions])

        var body: [String: Any] = [
            "model": model,
            "input": [["role": "user", "content": content]],
        ]
        if let effort { body["reasoning"] = ["effort": effort] }

        var request = request(path: "responses", method: "POST")
        request.httpBody = try HTTP.json(body)
        let started = ContinuousClock.now
        let json = try HTTP.object(from: try await HTTP.send(request, provider: kind))
        let waited = started.duration(to: .now)

        if let error = json["error"] as? [String: Any], let message = error["message"] as? String {
            if ProviderError.isContentPolicy(body: (try? HTTP.json(json)) ?? Data(), message: message) {
                throw ProviderError.refusal(kind)
            }
            throw ProviderError.server(kind, 200, message)
        }

        if let usage = json["usage"] as? [String: Any] {
            let input = usage["input_tokens"] as? Int ?? 0, output = usage["output_tokens"] as? Int ?? 0
            await UsageLog.shared.recordText(provider: kind, input: input, output: output)
        }
        await logCall(waited: waited, uploadBytes: request.httpBody?.count ?? 0, instructions: instructions, usage: json["usage"] as? [String: Any])
        var texts: [String] = []
        var refused = false
        for item in json["output"] as? [[String: Any]] ?? [] where item["type"] as? String == "message" {
            for part in item["content"] as? [[String: Any]] ?? [] {
                switch part["type"] as? String {
                case "output_text": if let text = part["text"] as? String { texts.append(text) }
                case "refusal": refused = true
                default: break
                }
            }
        }
        let text = texts.joined().trimmingCharacters(in: .whitespacesAndNewlines)

        if text.isEmpty && refused { throw ProviderError.refusal(kind) }
        if json["status"] as? String == "incomplete" {
            let reason = (json["incomplete_details"] as? [String: Any])?["reason"] as? String
            if reason == "content_filter" { throw ProviderError.refusal(kind) }
            throw ProviderError.truncated(kind)
        }
        guard !text.isEmpty else { throw ProviderError.emptyResponse(kind) }
        return text
    }

    func validateKey() async throws {
        _ = try await HTTP.send(request(path: "models", method: "GET"), provider: kind)
    }
}
