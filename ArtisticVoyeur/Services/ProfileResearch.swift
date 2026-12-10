import Foundation
import Observation

/// Researching photographers and styles: the price shown before the call, what's running, and the ask.
/// A profile is researched once (one web-search call), saved on its mod and reused without going online.
@MainActor
@Observable
final class ProfileResearch {
    static let shared = ProfileResearch()

    /// Most web searches in one research call.
    static let maxSearches = 5
    /// Per web search, USD: Claude and OpenAI $10 per 1,000, xAI $5 per 1,000 (their docs, Dec 2026).
    static let searchPrice: [AIProviderKind: Double] = [.claude: 0.01, .openAI: 0.01, .xAI: 0.005]
    /// Rough size of a research call: search results read as input, plus the answer.
    static let typicalInput = 30_000.0, typicalOutput = 2_000.0

    /// The mod waiting for the user to OK the research, and what to do with it afterwards.
    var pending: QuickMod?
    @ObservationIgnored var afterResearch: ((QuickMod) -> Void)?
    private(set) var working: Set<QuickMod.ID> = []
    /// Research that failed this launch (shown on the chip; clicking tries again).
    private(set) var failed: Set<QuickMod.ID> = []

    func isWorking(_ id: QuickMod.ID) -> Bool { working.contains(id) }
    func hasFailed(_ id: QuickMod.ID) -> Bool { failed.contains(id) }

    /// "up to about $0.18 with Claude (at most 5 web searches)".
    func estimate(settings: SettingsStore) -> String {
        let kind = settings.activeProvider
        let tokens = Self.typicalInput / 1_000_000 * (settings.price("\(kind.rawValue).input") ?? 0)
            + Self.typicalOutput / 1_000_000 * (settings.price("\(kind.rawValue).output") ?? 0)
        let total = Double(Self.maxSearches) * (Self.searchPrice[kind] ?? 0.01) + tokens
        return "up to about \(total.formatted(.currency(code: "USD").precision(.fractionLength(2)))) with \(kind.displayName) (at most \(Self.maxSearches) web searches)"
    }

    /// Asks first; `then` runs with the researched mod.
    func ask(_ mod: QuickMod, then: ((QuickMod) -> Void)? = nil) {
        pending = mod
        afterResearch = then
    }

    /// Runs the research, saves the profile on the mod and calls `afterResearch`.
    func run(_ mod: QuickMod, store: ModStore, controller: AnalysisController, settings: SettingsStore) {
        let then = afterResearch
        pending = nil
        afterResearch = nil
        working.insert(mod.id)
        failed.remove(mod.id)
        Task {
            defer { working.remove(mod.id) }
            do {
                let researched = try await controller.researchProfile(mod, settings: settings)
                guard let index = store.index(of: mod.id) else { return }
                var saved = store.mods[index]
                saved.rules = researched.rules
                saved.summary = researched.summary
                saved.profile = researched.profile
                for aspect in StyleProfile.lockedAspects where !saved.aspects.contains(aspect) { saved.aspects.append(aspect) }
                store.mods[index] = saved
                let note = saved.profile?.note.map { " \($0)" } ?? ""
                controller.showToast(.init(message: "\(saved.name) researched and saved.\(note)", entryID: nil))
                then?(saved)
            } catch {
                failed.insert(mod.id)
                let presented = PresentedError(error)
                controller.showToast(.init(message: "Couldn't research \(mod.name): \(presented.title)", entryID: nil))
            }
        }
    }
}
