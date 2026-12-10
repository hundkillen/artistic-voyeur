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
        try await send(instructions: instructions, images: images, tools: [], handler: nil)
    }

    func send(instructions: String, images: [ImagePart], tools: [ToolSpec], handler: ToolHandler?) async throws -> String {
        var content: [[String: Any]] = []
        for part in images {
            if let caption = part.caption { content.append(["type": "input_text", "text": caption]) }
            content.append(["type": "input_image", "image_url": part.image.dataURL, "detail": "high"])
        }
        content.append(["type": "input_text", "text": instructions])
        let toolList: [[String: Any]] = tools.map { tool in
            var item: [String: Any] = ["type": "function", "name": tool.name, "description": tool.description, "parameters": tool.parameters]
            // OpenAI's Responses API validates schemas strictly unless told not to; optional fields need this.
            if kind == .openAI { item["strict"] = false }
            return item
        }
        var input: [[String: Any]] = [["role": "user", "content": content]]
        // After tool calls, the next request continues the stored response and only sends the results.
        var previousID: String?

        for round in 0..<ToolSpec.maxRounds {
            var body: [String: Any] = [
                "model": model,
                "input": input,
            ]
            if let previousID { body["previous_response_id"] = previousID }
            if !toolList.isEmpty { body["tools"] = toolList }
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
            await logCall(waited: waited, body: request.httpBody, instructions: instructions, usage: json["usage"] as? [String: Any])

            let output = json["output"] as? [[String: Any]] ?? []
            let calls = output.filter { $0["type"] as? String == "function_call" }
            if !calls.isEmpty, let handler, let responseID = json["id"] as? String, round < ToolSpec.maxRounds - 1 {
                try Task.checkCancellation()
                var results: [[String: Any]] = []
                for call in calls {
                    let callID = call["call_id"] as? String ?? ""
                    let arguments = (call["arguments"] as? String).flatMap { $0.data(using: .utf8) }
                        .flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
                    let answer = await handler(ToolCall(id: callID, name: call["name"] as? String ?? "", arguments: arguments))
                    results.append(["type": "function_call_output", "call_id": callID, "output": answer])
                }
                previousID = responseID
                input = results
                continue
            }

            var texts: [String] = []
            var refused = false
            for item in output where item["type"] as? String == "message" {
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
        throw ProviderError.emptyResponse(kind)
    }

    /// Web search: the Responses API's built-in `web_search` tool (OpenAI and xAI). OpenAI can list the pages
    /// it consulted (`web_search_call.action.sources`); xAI lists them in `citations`.
    func research(instructions: String, maxSearches: Int) async throws -> WebResearch {
        var body: [String: Any] = [
            "model": model,
            "input": [["role": "user", "content": [["type": "input_text", "text": instructions]]]],
            "tools": [["type": "web_search"]],
        ]
        // OpenAI documents max_tool_calls; xAI doesn't, so it isn't sent there.
        if kind == .openAI { body["max_tool_calls"] = maxSearches }
        body["include"] = kind == .openAI ? ["web_search_call.action.sources"] : ["no_inline_citations"]
        if let effort { body["reasoning"] = ["effort": effort] }

        var request = request(path: "responses", method: "POST")
        request.httpBody = try HTTP.json(body)
        let started = ContinuousClock.now
        let json = try HTTP.object(from: try await HTTP.send(request, provider: kind))
        if let error = json["error"] as? [String: Any], let message = error["message"] as? String {
            if ProviderError.isContentPolicy(body: (try? HTTP.json(json)) ?? Data(), message: message) { throw ProviderError.refusal(kind) }
            throw ProviderError.server(kind, 200, message)
        }
        let usage = json["usage"] as? [String: Any]
        if let usage {
            await UsageLog.shared.recordText(provider: kind, input: usage["input_tokens"] as? Int ?? 0, output: usage["output_tokens"] as? Int ?? 0)
        }
        await logCall(waited: started.duration(to: .now), body: request.httpBody, instructions: instructions, usage: usage)

        var texts: [String] = []
        var sources: [String] = (json["citations"] as? [String]) ?? []
        var searches = 0
        var refused = false
        for item in json["output"] as? [[String: Any]] ?? [] {
            switch item["type"] as? String {
            case "web_search_call":
                searches += 1
                let action = item["action"] as? [String: Any]
                for source in action?["sources"] as? [[String: Any]] ?? [] {
                    if let url = source["url"] as? String { sources.append(url) }
                }
            case "message":
                for part in item["content"] as? [[String: Any]] ?? [] {
                    switch part["type"] as? String {
                    case "output_text":
                        if let text = part["text"] as? String { texts.append(text) }
                        for note in part["annotations"] as? [[String: Any]] ?? [] {
                            if let url = note["url"] as? String { sources.append(url) }
                        }
                    case "refusal": refused = true
                    default: break
                    }
                }
            default: break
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
        var seen = Set<String>()
        return WebResearch(text: text, sources: sources.filter { seen.insert($0).inserted }, searches: max(searches, 1))
    }

    func validateKey() async throws {
        _ = try await HTTP.send(request(path: "models", method: "GET"), provider: kind)
    }
}
