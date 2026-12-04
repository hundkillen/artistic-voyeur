import Foundation
import Observation

/// Non-secret preferences: which provider to use and model IDs. API keys live in the Keychain.
@MainActor
@Observable
final class SettingsStore {
    private let defaults = UserDefaults.standard

    var activeProvider: AIProviderKind {
        didSet { defaults.set(activeProvider.rawValue, forKey: "activeProvider") }
    }

    private var modelOverrides: [String: String] {
        didSet { defaults.set(modelOverrides, forKey: "modelOverrides") }
    }

    init() {
        activeProvider = AIProviderKind(rawValue: defaults.string(forKey: "activeProvider") ?? "") ?? .claude
        modelOverrides = defaults.dictionary(forKey: "modelOverrides") as? [String: String] ?? [:]
    }

    /// The model ID to use, falling back to the provider's default.
    func model(for provider: AIProviderKind) -> String {
        let custom = modelOverrides[provider.rawValue]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return custom.isEmpty ? provider.defaultModel : custom
    }

    /// The raw text in the model field (empty means "use the default").
    func modelOverride(for provider: AIProviderKind) -> String {
        modelOverrides[provider.rawValue] ?? ""
    }

    func setModelOverride(_ value: String, for provider: AIProviderKind) {
        modelOverrides[provider.rawValue] = value
    }

    func provider(for kind: AIProviderKind) throws -> VisionProvider {
        guard let key = KeychainService.apiKey(for: kind), !key.isEmpty else {
            throw ProviderError.missingKey(kind)
        }
        return ProviderFactory.make(kind, apiKey: key, model: model(for: kind))
    }
}
