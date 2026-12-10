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
        try await send(instructions: instructions, images: images, tools: [], handler: nil)
    }

    func send(instructions: String, images: [ImagePart], tools: [ToolSpec], handler: ToolHandler?) async throws -> String {
        var content: [[String: Any]] = []
        for part in images {
            if let caption = part.caption { content.append(["type": "text", "text": caption]) }
            content.append([
                "type": "image",
                "source": ["type": "base64", "media_type": part.image.mediaType, "data": part.image.base64],
            ])
        }
        content.append(["type": "text", "text": instructions])
        var messages: [[String: Any]] = [["role": "user", "content": content]]
        let toolList: [[String: Any]] = tools.map { ["name": $0.name, "description": $0.description, "input_schema": $0.parameters] }

        for round in 0..<ToolSpec.maxRounds {
            // No temperature/top_p/top_k, thinking budget or assistant prefill: not accepted on this API version.
            // Thinking depth is set with output_config.effort (Settings → Providers → Speed).
            var body: [String: Any] = [
                "model": model,
                "max_tokens": 16000,
                "messages": messages,
            ]
            if !toolList.isEmpty { body["tools"] = toolList }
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
            await logCall(waited: waited, body: request.httpBody, instructions: instructions, usage: json["usage"] as? [String: Any])
            let stopReason = json["stop_reason"] as? String
            if stopReason == "refusal" { throw ProviderError.refusal(kind) }

            let blocks = json["content"] as? [[String: Any]] ?? []
            let calls = blocks.filter { $0["type"] as? String == "tool_use" }
            if stopReason == "tool_use", !calls.isEmpty, let handler, round < ToolSpec.maxRounds - 1 {
                try Task.checkCancellation()
                // The whole reply goes back unchanged (thinking and tool_use blocks included), then the results.
                messages.append(["role": "assistant", "content": blocks])
                var results: [[String: Any]] = []
                for call in calls {
                    let id = call["id"] as? String ?? ""
                    let output = await handler(ToolCall(
                        id: id, name: call["name"] as? String ?? "", arguments: call["input"] as? [String: Any] ?? [:]
                    ))
                    results.append(["type": "tool_result", "tool_use_id": id, "content": output])
                }
                messages.append(["role": "user", "content": results])
                continue
            }

            let text = blocks
                .filter { $0["type"] as? String == "text" }
                .compactMap { $0["text"] as? String }
                .joined()
                .trimmingCharacters(in: .whitespacesAndNewlines)

            if stopReason == "max_tokens" { throw ProviderError.truncated(kind) }
            guard !text.isEmpty else { throw ProviderError.emptyResponse(kind) }
            return text
        }
        throw ProviderError.emptyResponse(kind)
    }

    /// Web search: the `web_search_20260209` server tool (Claude searches and reads, then answers).
    /// A long search turn can stop with `pause_turn`; the paused reply is sent back unchanged to resume.
    func research(instructions: String, maxSearches: Int) async throws -> WebResearch {
        var messages: [[String: Any]] = [["role": "user", "content": [["type": "text", "text": instructions]]]]
        var texts: [String] = []
        var sources: [String] = []
        var searches = 0
        for _ in 0..<5 {
            var body: [String: Any] = [
                "model": model,
                "max_tokens": 16000,
                "messages": messages,
                "tools": [["type": "web_search_20260209", "name": "web_search", "max_uses": maxSearches]],
            ]
            if let effort { body["output_config"] = ["effort": effort] }
            var request = request(path: "messages", method: "POST")
            request.httpBody = try HTTP.json(body)
            let started = ContinuousClock.now
            let json = try HTTP.object(from: try await HTTP.send(request, provider: kind))
            let usage = json["usage"] as? [String: Any]
            if let usage {
                await UsageLog.shared.recordText(provider: kind, input: usage["input_tokens"] as? Int ?? 0, output: usage["output_tokens"] as? Int ?? 0)
                searches += (usage["server_tool_use"] as? [String: Any])?["web_search_requests"] as? Int ?? 0
            }
            await logCall(waited: started.duration(to: .now), body: request.httpBody, instructions: instructions, usage: usage)
            let stopReason = json["stop_reason"] as? String
            if stopReason == "refusal" { throw ProviderError.refusal(kind) }

            let blocks = json["content"] as? [[String: Any]] ?? []
            for block in blocks {
                switch block["type"] as? String {
                case "text":
                    if let text = block["text"] as? String { texts.append(text) }
                    for citation in block["citations"] as? [[String: Any]] ?? [] {
                        if let url = citation["url"] as? String { sources.append(url) }
                    }
                case "web_search_tool_result":
                    for item in block["content"] as? [[String: Any]] ?? [] {
                        if let url = item["url"] as? String { sources.append(url) }
                    }
                default: break
                }
            }
            if stopReason == "pause_turn" {
                try Task.checkCancellation()
                messages.append(["role": "assistant", "content": blocks])
                continue
            }
            if stopReason == "max_tokens" { throw ProviderError.truncated(kind) }
            break
        }
        let text = texts.joined().trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw ProviderError.emptyResponse(kind) }
        var seen = Set<String>()
        return WebResearch(text: text, sources: sources.filter { seen.insert($0).inserted }, searches: searches)
    }

    func validateKey() async throws {
        _ = try await HTTP.send(request(path: "models", method: "GET"), provider: kind)
    }
}
