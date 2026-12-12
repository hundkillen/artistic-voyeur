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

    /// Who writes mods (from an idea, from a prompt, Ask AI); nil = the same as `activeProvider`.
    var modProvider: AIProviderKind? {
        didSet { defaults.set(modProvider?.rawValue, forKey: "modProvider") }
    }

    /// The provider mod drafts start with.
    var modDrafter: AIProviderKind { modProvider ?? activeProvider }

    /// Its name for the mod windows; `fast` = "Fast drafts" is on.
    func modDrafterName(fast: Bool) -> String {
        modDrafter == .xAI && fast ? "Grok (grok-4.3, fast)" : modDrafter.displayName
    }

    private var modelOverrides: [String: String] {
        didSet { defaults.set(modelOverrides, forKey: "modelOverrides") }
    }

    private var speeds: [String: String] {
        didSet { defaults.set(speeds, forKey: "responseSpeeds") }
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

    /// Adult content (18+): factual nudity and sex between consenting adults (21+), within fixed limits. Off by default.
    var adultContent: Bool {
        didSet {
            defaults.set(adultContent, forKey: "adultContent")
            PromptBuilder.adultContent = adultContent
        }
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

    /// Which service generates images, and its model IDs.
    var imageProvider: AIProviderKind {
        didSet { defaults.set(imageProvider.rawValue, forKey: "imageProvider") }
    }

    private var imageModels: [String: String] {
        didSet { defaults.set(imageModels, forKey: "imageModels") }
    }

    func imageModel(for kind: AIProviderKind) -> String {
        let custom = imageModels[kind.rawValue]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return custom.isEmpty ? ImageGenerator.defaultModel(kind) : custom
    }

    func imageModelOverride(for kind: AIProviderKind) -> String { imageModels[kind.rawValue] ?? "" }
    func setImageModelOverride(_ value: String, for kind: AIProviderKind) { imageModels[kind.rawValue] = value }

    /// Image generators to try, in order: the chosen one, then the other if it has a key.
    func imageGenerators() throws -> [ImageGenerator] {
        let order = [imageProvider] + ImageGenerator.supported.filter { $0 != imageProvider }
        let keyed = order.filter { ImageGenerator.supported.contains($0) && KeychainService.hasKey(for: $0) }
        guard !keyed.isEmpty else {
            throw ProviderError.missingKey(ImageGenerator.supported.contains(imageProvider) ? imageProvider : .xAI)
        }
        return keyed.compactMap { kind in
            KeychainService.apiKey(for: kind).map { ImageGenerator(kind: kind, apiKey: $0, model: imageModel(for: kind), quality: imageQuality) }
        }
    }

    /// Image quality for in-app generation; "low" is the cheapest.
    var imageQuality: String {
        didSet { defaults.set(imageQuality, forKey: "imageQuality") }
    }

    /// Estimated price of one in-app image with the chosen provider, if known.
    var imagePriceEstimate: Double? { price("\(imageProvider.rawValue).image") }

    /// Prices for the cost estimate (USD). nil = unknown.
    var prices: [String: Double] {
        didSet { defaults.set(prices, forKey: "prices") }
    }

    func price(_ key: String) -> Double? { prices[key] }

    /// Estimated USD for a usage total (nil parts are skipped when a price is unknown).
    func cost(of day: UsageLog.Day, provider: AIProviderKind) -> Double {
        let p = provider.rawValue
        let input = Double(day.inputTokens) / 1_000_000 * (price("\(p).input") ?? 0)
        let output = Double(day.outputTokens) / 1_000_000 * (price("\(p).output") ?? 0)
        let images = Double(day.images) * (price("\(p).image") ?? 0)
        return input + output + images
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

    /// The global shortcut analyzes the image on the clipboard.
    var globalShortcut: Bool {
        didSet { defaults.set(globalShortcut, forKey: "globalShortcut") }
    }

    var hotKey: HotKey {
        didSet { if let data = try? JSONEncoder().encode(hotKey) { defaults.set(data, forKey: "hotKey") } }
    }

    /// Menu bar icon with "Analyze Copied Image".
    var showMenuBarIcon: Bool {
        didSet { defaults.set(showMenuBarIcon, forKey: "showMenuBarIcon") }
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
        showHistory = defaults.bool(forKey: "showHistory")
        modProvider = AIProviderKind(rawValue: defaults.string(forKey: "modProvider") ?? "")
        imageProvider = AIProviderKind(rawValue: defaults.string(forKey: "imageProvider") ?? "") ?? .xAI
        imageModels = defaults.dictionary(forKey: "imageModels") as? [String: String] ?? [:]
        // xAI lists $0.04 per generated image (docs.x.ai, image generation). Other prices: set them yourself.
        // Starting prices (USD; per image, or per 1M tokens) from public listings in Dec 2026. Editable in Settings → Usage.
        let starting: [String: Double] = [
            "xAI.image": 0.04, "openAI.image": 0.006,
            "claude.input": 4, "claude.output": 20,
            "openAI.input": 8, "openAI.output": 40,
            "xAI.input": 2, "xAI.output": 6,
        ]
        prices = starting.merging(defaults.dictionary(forKey: "prices") as? [String: Double] ?? [:]) { _, saved in saved }
        imageQuality = defaults.string(forKey: "imageQuality") ?? "low"
        privateHistory = defaults.object(forKey: "privateHistory") as? Bool ?? true
        lockHistory = defaults.object(forKey: "lockHistory") as? Bool ?? true
        globalShortcut = defaults.object(forKey: "globalShortcut") as? Bool ?? true
        hotKey = (defaults.data(forKey: "hotKey")).flatMap { try? JSONDecoder().decode(HotKey.self, from: $0) } ?? .default
        showMenuBarIcon = defaults.object(forKey: "showMenuBarIcon") as? Bool ?? true
        analysisGuidance = defaults.string(forKey: "analysisGuidance") ?? PromptBuilder.defaultGuidance
        activeProvider = AIProviderKind(rawValue: defaults.string(forKey: "activeProvider") ?? "") ?? .claude
        modelOverrides = defaults.dictionary(forKey: "modelOverrides") as? [String: String] ?? [:]
        speeds = defaults.dictionary(forKey: "responseSpeeds") as? [String: String] ?? [:]
        // Once: Balanced became the default after real timings (Dec 2026); reset the test choices to it.
        if !defaults.bool(forKey: "speedDefaultBalanced") {
            speeds = [:]
            defaults.set(true, forKey: "speedDefaultBalanced")
        }
        autoFallback = defaults.bool(forKey: "autoFallback")
        tasteful = defaults.bool(forKey: "tasteful")
        adultContent = defaults.bool(forKey: "adultContent")
        PromptBuilder.adultContent = defaults.bool(forKey: "adultContent")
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

    /// Speed per provider; Balanced by default.
    func speed(for kind: AIProviderKind) -> ResponseSpeed {
        speeds[kind.rawValue].flatMap(ResponseSpeed.init(rawValue:)) ?? .balanced
    }

    func setSpeed(_ speed: ResponseSpeed, for kind: AIProviderKind) {
        speeds[kind.rawValue] = speed.rawValue
    }

    /// The model actually used, after the speed setting (Grok Fastest switches to grok-4.3).
    func effectiveModel(for kind: AIProviderKind) -> String {
        speed(for: kind).resolve(kind: kind, model: model(for: kind)).model
    }

    /// `speed` overrides the provider's speed for this call (a mod with its own speed).
    func provider(for kind: AIProviderKind, speed override: ResponseSpeed? = nil) throws -> VisionProvider {
        guard let key = KeychainService.apiKey(for: kind), !key.isEmpty else {
            throw ProviderError.missingKey(kind)
        }
        let resolved = (override ?? speed(for: kind)).resolve(kind: kind, model: model(for: kind))
        return ProviderFactory.make(kind, apiKey: key, model: resolved.model, effort: resolved.effort)
    }
}
