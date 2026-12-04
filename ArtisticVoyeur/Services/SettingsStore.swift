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

    /// When a provider declines an image, automatically try the others in `fallbackOrder`.
    var autoFallback: Bool {
        didSet { defaults.set(autoFallback, forKey: "autoFallback") }
    }

    /// The order providers are tried in when falling back. Always contains every provider.
    var fallbackOrder: [AIProviderKind] {
        didSet { defaults.set(fallbackOrder.map(\.rawValue), forKey: "fallbackOrder") }
    }

    /// Ask for full detail, but with any nudity worded as implied or covered.
    var tasteful: Bool {
        didSet { defaults.set(tasteful, forKey: "tasteful") }
    }

    /// The editable part of the analysis prompt. Stored only when it differs from the default.
    var analysisGuidance: String {
        didSet {
            if analysisGuidance == PromptBuilder.defaultGuidance {
                defaults.removeObject(forKey: "analysisGuidance")
            } else {
                defaults.set(analysisGuidance, forKey: "analysisGuidance")
            }
        }
    }

    var isGuidanceCustomized: Bool { analysisGuidance != PromptBuilder.defaultGuidance }

    func restoreDefaultGuidance() { analysisGuidance = PromptBuilder.defaultGuidance }

    /// The assistant's name in the chat panel.
    var assistantName: String {
        didSet { defaults.set(assistantName, forKey: "assistantName") }
    }

    /// Provider for the chat; nil means "same as analysis".
    var chatProvider: AIProviderKind? {
        didSet { defaults.set(chatProvider?.rawValue, forKey: "chatProvider") }
    }

    /// Send the image along with chat requests so the assistant can look at it.
    var chatSeesImage: Bool {
        didSet { defaults.set(chatSeesImage, forKey: "chatSeesImage") }
    }

    /// Edited character card instructions, by `PromptBuilder.CardPromptKind` raw value. Missing = default.
    private var cardPrompts: [String: String] {
        didSet { defaults.set(cardPrompts, forKey: "cardPrompts") }
    }

    func cardPrompt(_ kind: PromptBuilder.CardPromptKind) -> String {
        cardPrompts[kind.rawValue] ?? kind.defaultText
    }

    func setCardPrompt(_ text: String, for kind: PromptBuilder.CardPromptKind) {
        if text == kind.defaultText { cardPrompts[kind.rawValue] = nil } else { cardPrompts[kind.rawValue] = text }
    }

    func isCardPromptCustomized(_ kind: PromptBuilder.CardPromptKind) -> Bool {
        cardPrompts[kind.rawValue] != nil
    }

    func restoreCardPrompt(_ kind: PromptBuilder.CardPromptKind) {
        cardPrompts[kind.rawValue] = nil
    }

    /// Language character cards are written in (one call, no separate translation).
    var cardLanguage: String {
        didSet { defaults.set(cardLanguage, forKey: "cardLanguage") }
    }

    /// Translate card tags too (off: tags stay English, which helps search on Chub / SillyTavern).
    var translateTags: Bool {
        didSet { defaults.set(translateTags, forKey: "translateTags") }
    }

    /// Language the image analysis writes prompts in. English by default.
    var analysisLanguage: String {
        didSet { defaults.set(analysisLanguage, forKey: "analysisLanguage") }
    }

    /// Creator name written into exported character cards.
    var cardCreator: String {
        didSet { defaults.set(cardCreator, forKey: "cardCreator") }
    }

    var displayAssistantName: String {
        let name = assistantName.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? "Tom" : name
    }

    /// Whether the History sidebar is visible. Hidden by default; remembered.
    var showHistory: Bool {
        didSet { defaults.set(showHistory, forKey: "showHistory") }
    }

    /// Blur History thumbnails and titles until hovered. On by default.
    var privateHistory: Bool {
        didSet { defaults.set(privateHistory, forKey: "privateHistory") }
    }

    /// Require Touch ID (or the Mac password) to show History. On by default.
    var lockHistory: Bool {
        didSet { defaults.set(lockHistory, forKey: "lockHistory") }
    }

    /// Show the short animated intro when the app opens.
    var playIntro: Bool {
        didSet { defaults.set(playIntro, forKey: "playIntro") }
    }

    init() {
        cardPrompts = defaults.dictionary(forKey: "cardPrompts") as? [String: String] ?? [:]
        cardLanguage = defaults.string(forKey: "cardLanguage") ?? "Svenska"
        translateTags = defaults.bool(forKey: "translateTags")
        analysisLanguage = defaults.string(forKey: "analysisLanguage") ?? "English"
        cardCreator = defaults.string(forKey: "cardCreator") ?? ""
        assistantName = defaults.string(forKey: "assistantName") ?? "Tom"
        chatProvider = defaults.string(forKey: "chatProvider").flatMap(AIProviderKind.init(rawValue:))
        chatSeesImage = defaults.object(forKey: "chatSeesImage") as? Bool ?? true
        playIntro = defaults.object(forKey: "playIntro") as? Bool ?? true
        showHistory = defaults.bool(forKey: "showHistory")
        privateHistory = defaults.object(forKey: "privateHistory") as? Bool ?? true
        lockHistory = defaults.object(forKey: "lockHistory") as? Bool ?? true
        analysisGuidance = defaults.string(forKey: "analysisGuidance") ?? PromptBuilder.defaultGuidance
        activeProvider = AIProviderKind(rawValue: defaults.string(forKey: "activeProvider") ?? "") ?? .claude
        modelOverrides = defaults.dictionary(forKey: "modelOverrides") as? [String: String] ?? [:]
        autoFallback = defaults.bool(forKey: "autoFallback")
        tasteful = defaults.bool(forKey: "tasteful")
        let saved = (defaults.stringArray(forKey: "fallbackOrder") ?? []).compactMap(AIProviderKind.init(rawValue:))
        fallbackOrder = saved + AIProviderKind.allCases.filter { !saved.contains($0) }
    }

    /// Bumped whenever an API key is saved, so views that show "has a key" refresh.
    private(set) var keyRevision = 0
    func keysChanged() { keyRevision += 1 }

    func moveFallback(_ kind: AIProviderKind, by offset: Int) {
        guard let index = fallbackOrder.firstIndex(of: kind) else { return }
        let target = index + offset
        guard fallbackOrder.indices.contains(target) else { return }
        fallbackOrder.swapAt(index, target)
    }

    /// Providers to try, in order: the chosen one first, then (if enabled) the fallbacks that have keys.
    func providerChain(startingWith primary: AIProviderKind) -> [AIProviderKind] {
        guard autoFallback else { return [primary] }
        return [primary] + fallbackOrder.filter { $0 != primary && KeychainService.hasKey(for: $0) }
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
