import Foundation

/// Errors from talking to an AI provider, written so they can be shown to people as-is.
enum ProviderError: LocalizedError, Equatable {
    case missingKey(AIProviderKind)
    case invalidKey(AIProviderKind, String?)
    case rateLimited(AIProviderKind, String?)
    case overloaded(AIProviderKind)
    case badRequest(AIProviderKind, String?)
    case server(AIProviderKind, Int, String?)
    case network(String)
    case refusal(AIProviderKind)
    case truncated(AIProviderKind)
    case emptyResponse(AIProviderKind)
    case unreadableResponse
    /// The model answered in prose instead of the asked-for JSON, e.g. a policy refusal. Carries its short reason.
    case declinedWithReason(String)

    var errorDescription: String? {
        switch self {
        case .missingKey(let p): "No \(p.displayName) API key"
        case .invalidKey(let p, _): "\(p.displayName) didn't accept the API key"
        case .rateLimited(let p, _): "\(p.displayName) rate limit reached"
        case .overloaded(let p): "\(p.displayName) is busy right now"
        case .badRequest(let p, _): "\(p.displayName) couldn't handle the request"
        case .server(let p, let code, _): "\(p.displayName) had a problem (error \(code))"
        case .network: "Couldn't reach the server"
        case .refusal(let p): "\(p.displayName) declined this image"
        case .truncated(let p): "\(p.displayName)'s answer was cut off"
        case .emptyResponse(let p): "\(p.displayName) returned an empty answer"
        case .unreadableResponse: "Couldn't read the prompts from the answer"
        case .declinedWithReason: "The provider declined this request"
        }
    }

    /// Details from the provider, when there are any.
    var detail: String? {
        switch self {
        case .invalidKey(_, let m), .rateLimited(_, let m), .badRequest(_, let m), .server(_, _, let m): m
        case .network(let m): m
        case .declinedWithReason(let reason): "“\(reason)”"
        default: nil
        }
    }

    var recoverySuggestion: String? {
        switch self {
        case .missingKey(let p): "Add your \(p.companyName) API key in Settings (⌘,)."
        case .invalidKey(let p, _): "Check the \(p.companyName) key in Settings, or create a new one."
        case .rateLimited: "Wait a moment and try again, or check your plan's limits."
        case .overloaded: "Try again in a few seconds."
        case .badRequest: "Check that the model ID in Settings is correct."
        case .server: "Try again in a moment."
        case .network: "Check your internet connection and try again."
        case .refusal: "Try a different image or another provider."
        case .truncated: "Try again with fewer targets selected."
        case .emptyResponse, .unreadableResponse: "Try again. If it keeps happening, try another provider or model."
        case .declinedWithReason: "Rephrase it, or try another provider."
        }
    }

    /// True when the fix is in Settings (key or model).
    var pointsToSettings: Bool {
        switch self {
        case .missingKey, .invalidKey, .badRequest: true
        default: false
        }
    }

    /// Maps an HTTP error response to a friendly error.
    static func from(status: Int, body: Data, provider: AIProviderKind) -> ProviderError {
        let message = extractMessage(from: body)
        if isContentPolicy(body: body, message: message) { return .refusal(provider) }
        switch status {
        case 401, 403: return .invalidKey(provider, message)
        case 429: return .rateLimited(provider, message)
        case 503, 529: return .overloaded(provider)
        case 400, 404, 413, 422: return .badRequest(provider, message)
        default: return .server(provider, status, message)
        }
    }

    /// OpenAI/xAI report blocked content as an error rather than a refusal.
    static func isContentPolicy(body: Data, message: String?) -> Bool {
        var haystack = (message ?? "").lowercased()
        if let json = try? JSONSerialization.jsonObject(with: body) as? [String: Any] {
            let error = json["error"] as? [String: Any]
            for value in [error?["code"], error?["type"], json["code"]] {
                if let text = value as? String { haystack += " " + text.lowercased() }
            }
        }
        return ["content_policy", "content policy", "content_filter", "safety system", "moderation", "usage policies"]
            .contains { haystack.contains($0) }
    }

    /// Pulls a human-readable message out of the usual error shapes:
    /// `{"error": {"message": "…"}}`, `{"error": "…"}` or `{"message": "…"}`.
    static func extractMessage(from body: Data) -> String? {
        guard let json = try? JSONSerialization.jsonObject(with: body) as? [String: Any] else {
            let text = String(data: body, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
            return (text?.isEmpty ?? true) ? nil : String(text!.prefix(300))
        }
        if let error = json["error"] as? [String: Any], let message = error["message"] as? String { return message }
        if let error = json["error"] as? String { return error }
        if let message = json["message"] as? String { return message }
        return nil
    }
}

/// Shared HTTP plumbing for all providers.
enum HTTP {
    static let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 300
        config.timeoutIntervalForResource = 600
        return URLSession(configuration: config)
    }()

    static func json(_ object: Any) throws -> Data {
        try JSONSerialization.data(withJSONObject: object)
    }

    /// Performs the request and returns the body, throwing `ProviderError` on failure.
    static func send(_ request: URLRequest, provider: AIProviderKind) async throws -> Data {
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        } catch let error as URLError {
            throw ProviderError.network(error.localizedDescription)
        }
        guard let http = response as? HTTPURLResponse else { throw ProviderError.unreadableResponse }
        guard (200..<300).contains(http.statusCode) else {
            throw ProviderError.from(status: http.statusCode, body: data, provider: provider)
        }
        return data
    }

    static func object(from data: Data) throws -> [String: Any] {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw ProviderError.unreadableResponse
        }
        return json
    }
}
