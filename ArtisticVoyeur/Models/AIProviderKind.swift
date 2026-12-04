import Foundation

/// The AI services that can analyze images. Each one has its own API key and model ID.
enum AIProviderKind: String, CaseIterable, Identifiable, Codable, Sendable {
    case claude
    case openAI
    case xAI

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .claude: "Claude"
        case .openAI: "ChatGPT"
        case .xAI: "Grok"
        }
    }

    var companyName: String {
        switch self {
        case .claude: "Anthropic"
        case .openAI: "OpenAI"
        case .xAI: "xAI"
        }
    }

    var defaultModel: String {
        switch self {
        case .claude: "claude-opus-5-5"
        case .openAI: "gpt-6.2-astra"
        case .xAI: "grok-4.7"
        }
    }

    var keyPlaceholder: String {
        switch self {
        case .claude: "sk-ant-…"
        case .openAI: "sk-…"
        case .xAI: "xai-…"
        }
    }

    var symbol: String {
        switch self {
        case .claude: "sparkle"
        case .openAI: "circle.hexagongrid"
        case .xAI: "bolt"
        }
    }

    /// Where to create an API key.
    var consoleURL: URL {
        switch self {
        case .claude: URL(string: "https://console.anthropic.com/settings/keys")!
        case .openAI: URL(string: "https://platform.openai.com/api-keys")!
        case .xAI: URL(string: "https://console.x.ai")!
        }
    }
}
