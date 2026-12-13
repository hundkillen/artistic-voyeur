import AppKit
import Observation

/// An error ready to show in the UI.
struct PresentedError: Identifiable, Equatable {
    let id = UUID()
    var title: String
    var message: String?
    var suggestion: String?
    var pointsToSettings = false
    /// Other providers (with saved keys) the user can retry with in one click.
    var retryOptions: [AIProviderKind] = []

    init(title: String, message: String? = nil, suggestion: String? = nil, pointsToSettings: Bool = false) {
        self.title = title
        self.message = message
        self.suggestion = suggestion
        self.pointsToSettings = pointsToSettings
    }

    /// Every provider tried declined the image.
    static func declined(by providers: [AIProviderKind], retryOptions: [AIProviderKind]) -> PresentedError {
        let names = ListFormatter.localizedString(byJoining: providers.map(\.displayName))
        var error = PresentedError(
            title: "\(names) declined this image",
            suggestion: retryOptions.isEmpty
                ? "Add a key for another provider in Settings, or try a different image."
                : "You can try another provider:",
            pointsToSettings: retryOptions.isEmpty
        )
        error.retryOptions = retryOptions
        return error
    }

    init(_ error: Error) {
        if let error = error as? ProviderError {
            self.init(
                title: error.errorDescription ?? "Something went wrong",
                message: error.detail,
                suggestion: error.recoverySuggestion,
                pointsToSettings: error.pointsToSettings
            )
        } else if let error = error as? LocalizedError {
            self.init(title: error.errorDescription ?? "Something went wrong", suggestion: error.recoverySuggestion)
        } else {
            self.init(title: "Something went wrong", message: error.localizedDescription)
        }
    }
}

/// State for the main window: the current image, the work in flight, and the prompt cards.
@MainActor
@Observable
final class AnalysisController {
    /// What the app is busy with.
    enum Job: Equatable {
        case analysis
        case mod(name: String, cardIDs: Set<PromptResult.ID>)
        case chat
        /// Character card work, with a short label ("Scanning traits…").
        case card(String)
        /// "Surprise Me" is inventing new prompts.
        case surprise(Int)
        /// Generating an image, or another long job with its own label.
        case working(String)

        /// Name used in Settings → Usage → Speed.
        var timingLabel: String {
            switch self {
            case .analysis: "Analysis"
            case .mod(let name, _): "Mod: \(name)"
            case .chat: "Chat"
            case .card(let label): "Card: \(label)"
            case .surprise: "Surprise Me"
            case .working(let label): label
            }
        }
    }

    /// Which part of the workspace an error belongs to.
    enum ErrorSource { case main, chat, card }

    /// The workspace tab for image sessions.
    /// The main window's tabs (toolbar, ⌘1–⌘4). The same session shows in all of them.
    enum WorkspaceTab: String, CaseIterable, Identifiable {
        case analysis, mods, video, card
        var id: String { rawValue }
        var title: String {
            switch self {
            case .analysis: "Analysis"
            case .mods: "Mods"
            case .video: "Video"
            case .card: "Character Card"
            }
        }
        var symbol: String {
            switch self {
            case .analysis: "text.viewfinder"
            case .mods: "wand.and.stars"
            case .video: "film"
            case .card: "person.crop.rectangle"
            }
        }
    }

    /// How a new session starts on the empty screen.
    enum StartMode: String { case image, text, references }

    /// What the right-hand inspector shows.
    enum InspectorMode: String { case chat, timeline }

    private(set) var image: LoadedImage? {
        didSet {
            if oldValue?.id != image?.id {
                focusRegion = nil; focusOnly = false; isDrawingFocus = false
                mainDepthMap = nil
                cancelDepthMap()
                if mainDepthMode != .off { makeMainDepthMap() }
            }
        }
    }

    // MARK: Depth map of the main image

    enum MainDepthMode: String, CaseIterable {
        case off, withPhoto, onlyMap

        var title: String {
            switch self {
            case .off: "Off"
            case .withPhoto: "With Photo"
            case .onlyMap: "Only Map"
            }
        }

        var help: String {
            switch self {
            case .off: "Send the photo as usual"
            case .withPhoto: "Send a depth map made on this Mac along with the photo, for a more exact pose"
            case .onlyMap: "Send only the depth map: the photo never leaves this Mac (pose and composition only)"
            }
        }
    }

    /// Whether Analyze also sends an on-device depth map of the main image (remembered between launches).
    var mainDepthMode: MainDepthMode = MainDepthMode(rawValue: UserDefaults.standard.string(forKey: "mainDepthMode") ?? "") ?? .off {
        didSet {
            UserDefaults.standard.set(mainDepthMode.rawValue, forKey: "mainDepthMode")
            if mainDepthMode != .off, mainDepthMap == nil { makeMainDepthMap() }
        }
    }
    /// A Depth reference sets the pose, so the main image's own depth map is then not made or sent
    /// (your Off / With Photo / Only Map choice is kept and comes back when that reference is removed).
    var hasDepthReference: Bool { references.contains { $0.aspects.contains(ReferenceAspects.depth) } }
    var effectiveMainDepthMode: MainDepthMode { hasDepthReference ? .off : mainDepthMode }

    /// The depth map of the current main image, made on-device.
    private(set) var mainDepthMap: CGImage?
    var isMakingDepthMap: Bool { depthTask != nil }
    /// True while Analyze waits for the depth map before sending.
    private(set) var isWaitingForDepth = false
    private var depthTask: Task<CGImage?, Never>?
    private var depthToken: UUID?

    func makeMainDepthMap() {
        _ = startMainDepthMap()
    }

    /// Starts (or joins) making the main image's depth map.
    private func startMainDepthMap() -> Task<CGImage?, Never>? {
        if let depthTask { return depthTask }
        guard DepthModelStore.shared.isReady, !hasDepthReference, let image,
              let cg = image.preview.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let id = image.id
        let token = UUID()
        depthToken = token
        let task = Task<CGImage?, Never> { [weak self] in
            let map: CGImage?
            do {
                map = try await DepthEstimator.depthMap(for: cg)
            } catch {
                map = nil
                if !Task.isCancelled { self?.error = PresentedError(error) }
            }
            guard let self else { return map }
            if self.depthToken == token { self.depthTask = nil; self.depthToken = nil }
            if self.image?.id == id, let map { self.mainDepthMap = map }
            return self.image?.id == id ? map : nil
        }
        depthTask = task
        return task
    }

    func cancelDepthMap() {
        depthTask?.cancel()
        depthTask = nil
        depthToken = nil
    }

    /// Clears a "do this first" error once you've done it, so its banner doesn't linger.
    func clearResolvedError(enabledTargets: Int) {
        guard let error else { return }
        let resolved: Bool
        switch error.title {
        case "Choose at least one target": resolved = enabledTargets > 0
        case "Pick what each reference contributes": resolved = references.contains { !$0.aspects.isEmpty }
        case DepthEstimatorError.modelMissing.errorDescription: resolved = DepthModelStore.shared.isReady
        case "Add an xAI or OpenAI key to generate images":
            resolved = KeychainService.hasKey(for: .xAI) || KeychainService.hasKey(for: .openAI)
        default: resolved = false
        }
        if resolved { self.error = nil }
    }

    // MARK: Focus area

    /// A part of the main image to emphasize (normalized, top-left origin). nil = the whole image.
    var focusRegion: CGRect?
    /// Send only the focus area instead of the whole image with the area as a close-up.
    var focusOnly = false
    /// The image is in "draw a box" mode.
    var isDrawingFocus = false
    /// The typed prompt a text session started from (nil for image sessions).
    private(set) var sourceText: String?
    var startMode: StartMode = .image
    /// True when there's an image, a text session or references to work on.
    var hasWork: Bool { image != nil || sourceText != nil || !references.isEmpty }
    /// Writing a new text prompt: the start page stays open while references are added to it.
    var isComposingText: Bool {
        startMode == .text && image == nil && sourceText == nil && results.isEmpty && card.isEmpty
    }

    // MARK: References

    /// Reference images and what each contributes. Their pixels live in `referenceImages`.
    var references: [ReferenceImage] = [] {
        didSet { scheduleSave() }
    }
    private(set) var referenceImages: [UUID: LoadedImage] = [:]
    var isReferenceImporterPresented = false
    private(set) var isAddingReferences = false
    var results: [PromptResult] = [] {
        didSet { scheduleSave() }
    }
    /// Chat with the assistant for the current entry.
    private(set) var chat: [ChatMessage] = [] {
        didSet { scheduleSave() }
    }
    /// Where the current error should be shown.
    private(set) var errorSource: ErrorSource = .main
    var errorIsFromChat: Bool { errorSource == .chat }
    var workspaceTab: WorkspaceTab = .analysis
    /// The character card for the current session.
    var card = CharacterCard() {
        didSet {
            // A card alone is worth saving: start a History entry for it.
            if currentEntryID == nil, !isRestoring, image != nil, !card.isEmpty {
                currentEntryID = UUID()
                entryCreatedAt = Date()
            }
            scheduleSave()
        }
    }
    /// The card as it was before the last translation, for "Undo Translation".
    private(set) var cardBeforeTranslation: CharacterCard?
    var cardJobLabel: String? {
        if case .card(let label) = job { return label }
        return nil
    }
    var isChatting: Bool { job == .chat }
    var error: PresentedError?
    private(set) var isLoadingImage = false
    private(set) var job: Job?
    /// The provider currently being asked.
    private(set) var workingWith: AIProviderKind?
    /// Placeholder names shown while waiting for an analysis.
    private(set) var pendingTargetNames: [String] = []
    /// Providers that declined during the run in progress (shown while falling back).
    private(set) var declinedDuringRun: [AIProviderKind] = []
    /// Which provider wrote the latest analysis, and which declined before it.
    private(set) var resultProvider: AIProviderKind?
    private(set) var resultDeclined: [AIProviderKind] = []
    var isImporterPresented = false

    // MARK: History state

    let history: HistoryStore
    /// The History entry being shown; nil until the first analysis of a new image finishes.
    private(set) var currentEntryID: UUID?
    private var entryCreatedAt = Date()
    private var entryTargetNames: [String] = []
    private var entryTasteful = false
    private var isRestoring = false
    private var saveTask: Task<Void, Never>?
    private static let lastEntryKey = "lastOpenEntry"

    /// Which card's timeline the inspector shows (nil = all cards).
    var timelineCardID: PromptResult.ID?
    var isTimelineShown = false
    var inspectorMode: InspectorMode = .timeline

    /// The "Analyze Folder" sheet.
    var isBatchPresented = false
    /// "Make a Style from Images" sheet, with what it starts from (History picks, browser images).
    var styleSeed: StyleSeed?
    /// The tools of the last chat message, so a retry with another provider keeps them.
    @ObservationIgnored var chatTools: ChatTools?

    /// A question before or during a mod run ("Which style?"). Answering resumes the run.
    struct ModQuestion: Identifiable {
        let id = UUID()
        var modID: QuickMod.ID?
        var modName: String
        var question: String
        var options: [String]
        var allowsCustom: Bool
        var lastChoice: String?
        /// Called with the answer; nil means "let the AI choose".
        var resume: @MainActor (String?) -> Void
        /// Multi-pick mods: tick several. Set together with `resumeMany` ([] = let the AI choose).
        var allowsMultiple = false
        var lastChoices: [String] = []
        var resumeMany: (@MainActor ([String]) -> Void)?
    }

    var pendingModQuestion: ModQuestion?

    init(history: HistoryStore) {
        self.history = history
    }

    var isBusy: Bool { job != nil }

    /// What the app is busy with, for the "please wait" overlay.
    var busyDescription: String {
        let who = workingWith.map { " with \($0.displayName)" } ?? ""
        switch job {
        case .analysis?:
            if isWaitingForDepth { return "Making depth map…" }
            if references.contains(where: { !$0.aspects.isEmpty }) { return "Combining references\(who)…" }
            if image == nil, sourceText != nil { return "Writing prompts\(who)…" }
            return "Analyzing the image\(who)…"
        case .mod(let name, _)?: return "Applying \(name)\(who)…"
        case .chat?: return "Tom is thinking\(who)…"
        case .card(let label)?: return label
        case .surprise(let count)?: return "Dreaming up \(count == 1 ? "a surprise" : "\(count) surprises")\(who)…"
        case .working(let label)?: return label + who + "…"
        case nil: return ""
        }
    }
    var isAnalyzing: Bool { job == .analysis }
    var analyzingWith: AIProviderKind? { isAnalyzing ? workingWith : nil }

    /// The mod being applied and the cards it affects.
    var applyingMod: (name: String, cardIDs: Set<PromptResult.ID>)? {
        if case .mod(let name, let ids) = job { return (name, ids) }
        return nil
    }

    /// The last request, so "Try with …" can repeat it with another provider.
    private enum LastAction {
        case analyze([GeneratorTarget])
        case applyMod(QuickMod, Set<PromptResult.ID>?, [GeneratorTarget])
        case chat(String, Set<PromptResult.ID>?, [GeneratorTarget])
        case adapt(String, Bool, [GeneratorTarget])
        /// Any other job: re-run it with the given provider.
        case custom((AIProviderKind) -> Void)
    }
    private var lastAction: LastAction?

    private var task: Task<Void, Never>?
    private var currentRun: UUID?

    // MARK: Loading images

    @discardableResult
    func load(_ source: ImageImporter.Source) -> Task<Void, Never> {
        isLoadingImage = true
        error = nil
        return Task {
            defer { isLoadingImage = false }
            do {
                let (loaded, cardJSON) = try await Task.detached(priority: .userInitiated) {
                    let data: Data
                    let name: String?
                    switch source {
                    case .file(let url):
                        let scoped = url.startAccessingSecurityScopedResource()
                        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                        guard let read = try? Data(contentsOf: url) else { throw ImageLoadError.unreadable }
                        data = read
                        name = url.lastPathComponent
                    case .data(let d, let n):
                        data = d
                        name = n
                    }
                    // A Character Card PNG carries its card; import it for editing.
                    return (try ImageProcessor.load(data: data, name: name), CharacterCardPNG.readCard(from: data))
                }.value
                cancelAnalysis()
                flushSave()
                currentEntryID = nil
                sourceText = nil
                image = loaded
                resetResults()
                if let cardJSON {
                    card = CharacterCard.fromCardJSON(cardJSON)
                    workspaceTab = .card
                }
            } catch {
                self.error = PresentedError(error)
            }
        }
    }

    func load(url: URL) { load(.file(url)) }

    /// Returns false when the clipboard has no image.
    @discardableResult
    func pasteFromClipboard() -> Bool {
        guard let source = ImageImporter.clipboardSource() else {
            error = PresentedError(ImageLoadError.noImageFound)
            return false
        }
        load(source)
        return true
    }

    func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        Task {
            if let source = await ImageImporter.source(from: providers) {
                load(source)
            } else {
                error = PresentedError(ImageLoadError.unreadable)
            }
        }
        return true
    }

    func clear() {
        cancelAnalysis()
        flushSave()
        currentEntryID = nil
        UserDefaults.standard.removeObject(forKey: Self.lastEntryKey)
        image = nil
        sourceText = nil
        resetResults()
        error = nil
    }

    /// A short message at the bottom of the window ("Saved to History · Open").
    struct Toast: Identifiable, Equatable {
        let id = UUID()
        var message: String
        var entryID: UUID?
    }
    var toast: Toast?

    // MARK: Surprise Me

    var isSurprising: Bool {
        if case .surprise = job { return true }
        return false
    }

    /// Prompts you rated, across History and the current session (best first).
    func ratedPrompts() -> [(prompt: String, rating: Int)] {
        var seen = Set<String>()
        var all: [(String, Int)] = []
        let sources = results + history.entries.filter { $0.id != currentEntryID }.flatMap(\.results)
        for result in sources {
            for rated in result.ratedVersions where seen.insert(rated.prompt).inserted {
                all.append((rated.prompt, rated.rating))
            }
        }
        return all.sorted { $0.1 > $1.1 }
    }

    /// Invents `count` new prompt sets in your taste; each becomes its own History entry, and the first opens.
    func surprise(count: Int, targets: [GeneratorTarget], mods: [QuickMod], settings: SettingsStore, provider override: AIProviderKind? = nil) {
        guard !isBusy else { return }
        let rated = ratedPrompts()
        guard rated.count >= 3 else {
            error = PresentedError(
                title: "Rate a few prompts first",
                suggestion: "Give at least 3 prompts a score from 1 to 10 (the dots on each card). Then Surprise Me knows your taste."
            )
            return
        }
        // Image targets only: video prompts are made in the Video tab.
        let enabled = targets.filter { $0.isEnabled && !$0.isVideo }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        guard !enabled.isEmpty else {
            error = PresentedError(title: "Choose at least one target", suggestion: "Pick the image generators you want prompts for.")
            return
        }
        let liked = Array(rated.filter { $0.rating >= 7 }.prefix(15))
        let disliked = Array(rated.filter { $0.rating <= 4 }.suffix(8))
        let favorites = mods.filter { $0.rating >= 4 || $0.useCount >= 3 }
            .sorted { ($0.rating, $0.useCount) > ($1.rating, $1.useCount) }.prefix(8).map(\.name)
        let instructions = PromptBuilder.surpriseInstructions(
            liked: liked.isEmpty ? Array(rated.prefix(10)) : liked, disliked: disliked, favoriteMods: Array(favorites),
            targets: enabled, count: count, tasteful: settings.tasteful, language: settings.analysisLanguage
        )
        lastAction = .custom { [weak self] in self?.surprise(count: count, targets: targets, mods: mods, settings: settings, provider: $0) }

        perform(.surprise(count), override: override, settings: settings) { [weak self] provider, _ in
            let reply = try await provider.complete(instructions: instructions)
            try Task.checkCancellation()
            guard let self else { return }
            let ideas = Self.parseSurprises(reply, targets: enabled)
            guard !ideas.isEmpty else { throw ProviderError.unreadableResponse }
            var firstID: UUID?
            for (idea, prompts) in ideas {
                var entry = HistoryEntry(pixelWidth: 0, pixelHeight: 0, provider: provider.kind, targetNames: enabled.map(\.name), tasteful: settings.tasteful)
                entry.sourceText = idea
                entry.results = prompts.map { p in
                    var card = p
                    card.record(cause: "Surprise Me", provider: provider.kind)
                    return card
                }
                self.history.save(entry, image: nil)
                if firstID == nil { firstID = entry.id }
            }
            if let firstID {
                // Open once this job has finished.
                let message = ideas.count == 1 ? "Here's your surprise" : "\(ideas.count) surprises saved to History"
                Task { @MainActor in
                    await self.open(firstID)
                    self.showToast(Toast(message: message, entryID: nil))
                }
            }
        }
    }

    /// [{"idea", "prompts": [...]}] → (idea, cards).
    static func parseSurprises(_ text: String, targets: [GeneratorTarget]) -> [(String, [PromptResult])] {
        var cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.hasPrefix("```"), let nl = cleaned.firstIndex(of: "\n") {
            cleaned = String(cleaned[cleaned.index(after: nl)...])
            if cleaned.hasSuffix("```") { cleaned = String(cleaned.dropLast(3)) }
        }
        var json: Any?
        for candidate in [cleaned, cleaned.firstIndex(of: "[").flatMap { s in cleaned.lastIndex(of: "]").map { String(cleaned[s...$0]) } } ?? ""] {
            if let data = candidate.data(using: .utf8), let parsed = try? JSONSerialization.jsonObject(with: data) { json = parsed; break }
        }
        let items: [[String: Any]] = (json as? [[String: Any]]) ?? ((json as? [String: Any])?.values.first { $0 is [[String: Any]] } as? [[String: Any]]) ?? []
        return items.compactMap { item in
            let idea = (item["idea"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "Surprise"
            guard let prompts = item["prompts"],
                  let data = try? JSONSerialization.data(withJSONObject: prompts),
                  let parsed = try? PromptResponseParser.parse(String(decoding: data, as: UTF8.self), targets: targets),
                  !parsed.isEmpty
            else { return nil }
            return (idea, parsed)
        }
    }

    /// "New": saves the current session (it's autosaved to History), clears everything and
    /// returns to the start screen in the given mode. No confirmation needed: nothing is lost.
    func newSession(_ mode: StartMode) {
        let previous = currentEntryID
        clear()   // flushes any pending save (cards, references, edits) first
        startMode = mode
        if let previous, history.entry(previous) != nil {
            showToast(Toast(message: "Saved to History", entryID: previous))
        }
    }

    func showToast(_ toast: Toast) {
        self.toast = toast
        let id = toast.id
        Task {
            try? await Task.sleep(for: .seconds(4))
            if self.toast?.id == id { self.toast = nil }
        }
    }

    private func resetResults() {
        references = []
        referenceImages = [:]
        chat = []
        cardBeforeTranslation = nil
        card = CharacterCard()
        workspaceTab = .analysis
        results = []
        resultProvider = nil
        resultDeclined = []
    }

    // MARK: Analysis

    /// Runs the analysis. `provider` overrides the default for this run only (used by "Try with …").
    // MARK: Lock Character

    /// The saved characters (set by the app), for Lock Character.
    @ObservationIgnored weak var characters: CharacterStore?
    /// The character chosen in "Character: ▾" beside Analyze (kept between launches).
    var lockedCharacterID: UUID? = UserDefaults.standard.string(forKey: "lockedCharacter").flatMap(UUID.init) {
        didSet { UserDefaults.standard.set(lockedCharacterID?.uuidString, forKey: "lockedCharacter") }
    }
    /// "Don't ask again this session": use the locked character on every analysis without asking.
    var alwaysUseLockedCharacter = false
    /// The question shown before analyzing with a locked character.
    var characterQuestion: CharacterQuestion?

    struct CharacterQuestion: Identifiable {
        let id = UUID()
        let character: SavedCharacter
        let targets: [GeneratorTarget]
        let settings: SettingsStore
        let provider: AIProviderKind?
    }

    var lockedCharacter: SavedCharacter? {
        guard let lockedCharacterID else { return nil }
        return characters?.characters.first { $0.id == lockedCharacterID }
    }

    /// Answer to the character question: run the analysis with or without the character.
    func answerCharacterQuestion(use: Bool, dontAskAgain: Bool) {
        guard let question = characterQuestion else { return }
        characterQuestion = nil
        if dontAskAgain { alwaysUseLockedCharacter = use }
        if dontAskAgain && !use { lockedCharacterID = nil }
        analyze(targets: question.targets, settings: question.settings, provider: question.provider, useCharacter: use)
    }

    func analyze(targets: [GeneratorTarget], settings: SettingsStore, provider override: AIProviderKind? = nil, useCharacter: Bool? = nil) {
        if references.contains(where: { !$0.aspects.isEmpty }) {
            analyzeWithReferences(targets: targets, settings: settings, provider: override)
            return
        }
        if image == nil, !references.isEmpty {
            error = PresentedError(title: "Pick what each reference contributes", suggestion: "Tap chips like Pose, Hair or Wardrobe on a reference.")
            return
        }
        guard let image, !isBusy else { return }
        // Image targets only: video prompts are made in the Video tab.
        let enabled = targets.filter { $0.isEnabled && !$0.isVideo }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        guard !enabled.isEmpty else {
            error = PresentedError(title: "Choose at least one target", suggestion: "Pick the image generators you want prompts for.")
            return
        }
        // Lock Character: ask first (unless "don't ask again"), then use the character for the main person.
        var character: SavedCharacter?
        if let locked = lockedCharacter,
           !locked.appearance.trimmingCharacters(in: .whitespaces).isEmpty || locked.faceSentence != nil {
            switch useCharacter ?? (alwaysUseLockedCharacter ? true : nil) {
            case true?: character = locked
            case false?: break
            case nil:
                characterQuestion = CharacterQuestion(character: locked, targets: targets, settings: settings, provider: override)
                return
            }
        }
        let characterNote = character.map(PromptBuilder.lockedCharacterNote) ?? ""
        let instructions = PromptBuilder.analysisInstructions(
            targets: enabled, image: image, tasteful: settings.tasteful, guidance: settings.guidanceWithRules,
            language: settings.analysisLanguage, likeness: character != nil
        ) + characterNote
        let usedCharacter = character != nil
        lastAction = .custom { [weak self] in
            self?.analyze(targets: targets, settings: settings, provider: $0, useCharacter: usedCharacter)
        }
        entryTargetNames = enabled.map(\.name)
        entryTasteful = settings.tasteful

        if effectiveMainDepthMode != .off && !DepthModelStore.shared.isReady {
            error = PresentedError(DepthEstimatorError.modelMissing)
            return
        }
        let depthMode = effectiveMainDepthMode
        let (photoParts, focusNote) = Self.focusParts(for: image, region: focusRegion, only: focusOnly)
        let cameraNote = image.camera?.analysisNote ?? ""

        perform(.analysis, override: override, settings: settings) { [weak self] provider, declined in
            guard let self else { return }
            let parts: [ImagePart]
            let fullInstructions: String
            if depthMode == .off {
                parts = photoParts
                fullInstructions = instructions + focusNote + cameraNote
            } else {
                // Analyze waits for a depth map that's still being made (Stop cancels both).
                if self.mainDepthMap == nil {
                    self.isWaitingForDepth = true
                    defer { self.isWaitingForDepth = false }
                    _ = await withTaskCancellationHandler {
                        await self.startMainDepthMap()?.value
                    } onCancel: {
                        Task { @MainActor in self.cancelDepthMap() }
                    }
                    try Task.checkCancellation()
                }
                // Exactly the same request as "main photo + Depth reference": the map is an implicit Depth reference.
                guard let map = self.mainDepthMap,
                      let request = self.referenceRequest(targets: enabled, settings: settings, implicitDepth: map,
                                                          includeMain: depthMode == .withPhoto)
                else { throw DepthEstimatorError.failed }
                parts = request.images
                fullInstructions = request.instructions + (depthMode == .withPhoto ? cameraNote : "") + characterNote
            }
            let reply = try await provider.analyze(images: parts, instructions: fullInstructions)
            try Task.checkCancellation()
            let parsed = try PromptResponseParser.parse(reply, targets: enabled)
            self.mergeAnalysis(parsed, provider: provider.kind, declined: declined, character: character)
        }
        if isAnalyzing { pendingTargetNames = enabled.map(\.name) }
    }

    /// What to send for the main image: the whole image (+ a close-up of the focus area), or only the area.
    static func focusParts(for image: LoadedImage, region: CGRect?, only: Bool) -> ([ImagePart], String) {
        let whole = [ImagePart(caption: nil, image: image.encoded)]
        guard let region, region.width > 0.02, region.height > 0.02,
              let source = CGImageSourceCreateWithData(image.archive as CFData, nil),
              // Upright (EXIF orientation applied), like the preview the box was drawn on.
              let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: ImageProcessor.archiveLongSide,
              ] as CFDictionary),
              let crop = ReferencePayload.crop(cg, region, maxSide: Double(ImageProcessor.maxLongSide)),
              let data = ReferencePayload.jpeg(crop)
        else { return (whole, "") }
        let close = EncodedImage(data: data, mediaType: "image/jpeg")
        let w = Int(Double(image.pixelWidth) * region.width), h = Int(Double(image.pixelHeight) * region.height)
        let ratio = AspectRatio(width: w, height: h)
        if only {
            return ([ImagePart(caption: nil, image: close)], """


            Focus area: this image is a crop of a larger photo, \(w)×\(h) pixels, aspect ratio \(ratio) \
            (\(ratio.orientation)). Describe and frame the prompts for this crop only, with this aspect ratio \
            instead of the size given above.
            """)
        }
        let pct = { (v: CGFloat) in Int((v * 100).rounded()) }
        return (whole + [ImagePart(caption: "Image 2: a close-up of the focus area (from \(pct(region.minX))% to \(pct(region.maxX))% across and \(pct(region.minY))% to \(pct(region.maxY))% down the image above).", image: close)], """


        Focus area: the second image is a close-up of the part the user cares about most. Describe that area \
        in extra detail and make it the clear emphasis of every prompt, while still describing the whole scene \
        of the first image. Write the prompts for the first (whole) image.
        """)
    }

    /// Keeps each card's identity and history when the same target is analyzed again.
    private func mergeAnalysis(
        _ parsed: [PromptResult], provider: AIProviderKind, declined: [AIProviderKind],
        firstCause: String = "Analysis", againCause: String = "Analyze Again", character: SavedCharacter? = nil
    ) {
        let base = results.isEmpty ? firstCause : againCause
        let cause = declined.isEmpty ? base : "\(base) (\(names(declined)) declined)"
        if currentEntryID == nil {
            currentEntryID = UUID()
            entryCreatedAt = Date()
        }
        // Negative-prompt library: auto presets go into every negative prompt the AI wrote.
        let autoTerms = NegativeStore.shared.autoTerms
        let parsed = parsed.map { new in
            guard !autoTerms.isEmpty, let negative = new.negativePrompt else { return new }
            var new = new
            new.negativePrompt = NegativeStore.merge(negative, adding: autoTerms)
            return new
        }
        let face = character?.faceSentence
        let causeWithCharacter = character.map { cause + " · " + $0.name } ?? cause
        results = parsed.map { new in
            let prompt = face.map { FaceCode.ensure($0, in: new.prompt) } ?? new.prompt
            // A new analysis starts the face lock fresh (or drops an old one).
            if var card = results.first(where: { $0.targetName == new.targetName }) {
                card.faceLock = face
                card.characterName = face == nil ? nil : character?.name
                card.characterSeed = face == nil ? nil : character?.seed
                card.update(prompt: prompt, negativePrompt: new.negativePrompt, mods: [], cause: causeWithCharacter, provider: provider)
                return card
            }
            var card = new
            card.prompt = prompt
            card.faceLock = face
            card.characterName = face == nil ? nil : character?.name
            card.characterSeed = face == nil ? nil : character?.seed
            card.record(cause: causeWithCharacter, provider: provider)
            return card
        }
        resultProvider = provider
        resultDeclined = declined
    }

    // MARK: Quick mods

    /// Rewrites prompts so the mod fits naturally. `cardIDs` nil means every card.
    /// Applies a mod, first asking which variant when it's an "Always ask" mod.
    func applyAsking(
        _ mod: QuickMod, to cardIDs: Set<PromptResult.ID>? = nil, targets: [GeneratorTarget], settings: SettingsStore
    ) {
        guard mod.asksFirst else { apply(mod, to: cardIDs, targets: targets, settings: settings); return }
        var question = ModQuestion(
            modID: mod.id, modName: mod.name, question: "Which \(mod.name)?", options: mod.options,
            allowsCustom: mod.allowCustomOption, lastChoice: mod.lastChoice
        ) { [weak self] answer in
            self?.apply(mod.with(choice: answer), to: cardIDs, targets: targets, settings: settings)
        }
        if mod.allowsMultiple {
            question.allowsMultiple = true
            question.lastChoices = mod.lastChoices
            question.resumeMany = { [weak self] answers in
                self?.apply(mod.with(choices: answers), to: cardIDs, targets: targets, settings: settings)
            }
        }
        pendingModQuestion = question
    }

    /// Applies a stack, asking first (in order) for every "Always ask" mod in it.
    func applyStackAsking(
        _ stack: [QuickMod], to cardIDs: Set<PromptResult.ID>? = nil, targets: [GeneratorTarget], settings: SettingsStore
    ) {
        guard let i = stack.firstIndex(where: \.asksFirst) else {
            applyStack(stack, to: cardIDs, targets: targets, settings: settings)
            return
        }
        let mod = stack[i]
        var question = ModQuestion(
            modID: mod.id, modName: mod.name, question: "Which \(mod.name)?", options: mod.options,
            allowsCustom: mod.allowCustomOption, lastChoice: mod.lastChoice
        ) { [weak self] answer in
            var next = stack
            next[i] = mod.with(choice: answer)
            self?.applyStackAsking(next, to: cardIDs, targets: targets, settings: settings)
        }
        if mod.allowsMultiple {
            question.allowsMultiple = true
            question.lastChoices = mod.lastChoices
            question.resumeMany = { [weak self] answers in
                var next = stack
                next[i] = mod.with(choices: answers)
                self?.applyStackAsking(next, to: cardIDs, targets: targets, settings: settings)
            }
        }
        pendingModQuestion = question
    }

    /// Turns the AI's question into a picker; the answer re-runs the same job (no more questions).
    private func ask(
        _ question: (question: String, options: [String]), mods: [QuickMod],
        rerun: @escaping @MainActor (PromptBuilder.ModAsk) -> Void
    ) {
        var options = question.options
        if question.options.isEmpty || mods.count == 1 {
            for option in mods.flatMap(\.options) where !options.contains(where: { $0.caseInsensitiveCompare(option) == .orderedSame }) {
                options.append(option)
            }
        }
        let single = mods.count == 1 ? mods[0] : nil
        pendingModQuestion = ModQuestion(
            modID: single?.id, modName: mods.map(\.name).joined(separator: " → "), question: question.question,
            options: options, allowsCustom: true, lastChoice: single?.lastChoice
        ) { answer in
            rerun(PromptBuilder.ModAsk(question: question.question, answer: answer))
        }
    }

    func apply(
        _ mod: QuickMod, to cardIDs: Set<PromptResult.ID>? = nil, targets: [GeneratorTarget],
        settings: SettingsStore, provider override: AIProviderKind? = nil, ask answered: PromptBuilder.ModAsk? = nil
    ) {
        guard !isBusy else { return }
        for i in results.indices { results[i].commitManualEdit() }
        let cards = results.filter { cardIDs?.contains($0.id) ?? true }
        guard !cards.isEmpty else { return }
        let pairs = cards.map { (result: $0, target: Self.target(for: $0, in: targets)) }
        let askContext = answered ?? PromptBuilder.ModAsk(allowQuestion: mod.askMode == .auto)
        let instructions = PromptBuilder.modRewriteInstructions(prompts: pairs, mod: mod, tasteful: settings.tasteful, ask: askContext)
        let ids = Set(cards.map(\.id))
        lastAction = .applyMod(mod, cardIDs, targets)

        perform(.mod(name: mod.name, cardIDs: ids), override: override, settings: settings, speed: mod.speed) { [weak self] provider, declined in
            let reply = try await provider.complete(instructions: instructions)
            try Task.checkCancellation()
            if askContext.allowQuestion, let question = PromptResponseParser.modQuestion(in: reply) {
                self?.ask(question, mods: [mod]) { [weak self] answer in
                    self?.apply(mod, to: cardIDs, targets: targets, settings: settings, provider: override, ask: answer)
                }
                return
            }
            let parsed = try PromptResponseParser.parse(reply, targets: pairs.map(\.target))
            guard let self else { return }
            let cause = "Mod: \(mod.name)" + (mod.strength == 3 ? "" : " (\(QuickMod.strengthName(mod.strength)))") + (declined.isEmpty ? "" : " (\(self.names(declined)) declined)")
            for new in parsed {
                guard let i = self.results.firstIndex(where: { ids.contains($0.id) && $0.targetName == new.targetName })
                else { continue }
                let old = self.results[i]
                self.results[i].update(
                    prompt: new.prompt,
                    negativePrompt: new.negativePrompt ?? old.negativePrompt,
                    mods: old.appliedMods + [mod.name],
                    cause: cause,
                    provider: provider.kind
                )
            }
        }
    }

    /// Applies several mods in order in one call: one timeline step "Mods: A → B → C".
    func applyStack(
        _ stack: [QuickMod], to cardIDs: Set<PromptResult.ID>? = nil, targets: [GeneratorTarget],
        settings: SettingsStore, provider override: AIProviderKind? = nil, ask answered: PromptBuilder.ModAsk? = nil
    ) {
        guard !isBusy, !stack.isEmpty else { return }
        if stack.count == 1 { apply(stack[0], to: cardIDs, targets: targets, settings: settings, provider: override, ask: answered); return }
        for i in results.indices { results[i].commitManualEdit() }
        let cards = results.filter { cardIDs?.contains($0.id) ?? true }
        guard !cards.isEmpty else { return }
        let pairs = cards.map { (result: $0, target: Self.target(for: $0, in: targets)) }
        let askContext = answered ?? PromptBuilder.ModAsk(allowQuestion: stack.contains { $0.askMode == .auto })
        let instructions = PromptBuilder.modStackInstructions(prompts: pairs, mods: stack, tasteful: settings.tasteful, ask: askContext)
        let ids = Set(cards.map(\.id))
        let names = stack.map(\.name)
        lastAction = .custom { [weak self] in self?.applyStack(stack, to: cardIDs, targets: targets, settings: settings, provider: $0) }

        // The slowest speed any stacked mod asks for; none set → the global speed.
        let stackSpeed = stack.compactMap(\.speed).max { $0.rank < $1.rank }
        perform(.mod(name: names.joined(separator: " → "), cardIDs: ids), override: override, settings: settings, speed: stackSpeed) { [weak self] provider, declined in
            let reply = try await provider.complete(instructions: instructions)
            try Task.checkCancellation()
            if askContext.allowQuestion, let question = PromptResponseParser.modQuestion(in: reply) {
                self?.ask(question, mods: stack) { [weak self] answer in
                    self?.applyStack(stack, to: cardIDs, targets: targets, settings: settings, provider: override, ask: answer)
                }
                return
            }
            let parsed = try PromptResponseParser.parse(reply, targets: pairs.map(\.target))
            guard let self else { return }
            let cause = "Mods: " + names.joined(separator: " → ") + (declined.isEmpty ? "" : " (\(self.names(declined)) declined)")
            for new in parsed {
                guard let i = self.results.firstIndex(where: { ids.contains($0.id) && $0.targetName == new.targetName }) else { continue }
                let old = self.results[i]
                self.results[i].update(
                    prompt: new.prompt, negativePrompt: new.negativePrompt ?? old.negativePrompt,
                    mods: old.appliedMods + names, cause: cause, provider: provider.kind
                )
            }
        }
    }

    /// Rewrites prompts from a new camera position: one timeline step "Camera: Bird's-eye".
    func applyCamera(
        _ camera: CameraSetup, to cardIDs: Set<PromptResult.ID>? = nil, targets: [GeneratorTarget],
        settings: SettingsStore, provider override: AIProviderKind? = nil
    ) {
        guard !isBusy else { return }
        for i in results.indices { results[i].commitManualEdit() }
        let cards = results.filter { cardIDs?.contains($0.id) ?? true }
        guard !cards.isEmpty else { return }
        let pairs = cards.map { (result: $0, target: Self.target(for: $0, in: targets)) }
        let instructions = PromptBuilder.cameraInstructions(prompts: pairs, camera: camera, tasteful: settings.tasteful)
        let ids = Set(cards.map(\.id))
        lastAction = .custom { [weak self] in self?.applyCamera(camera, to: cardIDs, targets: targets, settings: settings, provider: $0) }

        perform(.mod(name: "Camera: " + camera.shortLabel, cardIDs: ids), override: override, settings: settings) { [weak self] provider, _ in
            let reply = try await provider.complete(instructions: instructions)
            try Task.checkCancellation()
            let parsed = try PromptResponseParser.parse(reply, targets: pairs.map(\.target))
            guard let self else { return }
            for new in parsed {
                guard let i = self.results.firstIndex(where: { ids.contains($0.id) && $0.targetName == new.targetName }) else { continue }
                let old = self.results[i]
                self.results[i].update(
                    prompt: new.prompt, negativePrompt: new.negativePrompt ?? old.negativePrompt,
                    mods: old.appliedMods, cause: "Camera: " + camera.shortLabel, provider: provider.kind
                )
            }
        }
    }

    /// Asks the AI for the best order of a stack. Returns the reordered mods and a short reason.
    func suggestOrder(for stack: [QuickMod], settings: SettingsStore) async throws -> ([QuickMod], String) {
        let reply = try await firstAnswer(settings: settings) { try await $0.complete(instructions: PromptBuilder.modOrderInstructions(mods: stack)) }
        guard let object = PromptResponseParser.jsonObject(in: reply) else { throw ProviderError.unreadableResponse }
        let names = PromptResponseParser.stringArray(object["order"])
        var ordered: [QuickMod] = []
        for name in names {
            if let mod = stack.first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }), !ordered.contains(mod) { ordered.append(mod) }
        }
        ordered += stack.filter { !ordered.contains($0) }
        return (ordered, (object["reason"] as? String) ?? "")
    }

    /// Shows what a mod would do to one prompt, without changing anything.
    func preview(_ mod: QuickMod, on result: PromptResult, targets: [GeneratorTarget], settings: SettingsStore) async throws -> PromptResult {
        let target = Self.target(for: result, in: targets)
        let instructions = PromptBuilder.modRewriteInstructions(
            prompts: [(result: result, target: target)], mod: mod, tasteful: settings.tasteful
        )
        let reply = try await firstAnswer(settings: settings) { try await $0.complete(instructions: instructions) }
        guard let first = try PromptResponseParser.parse(reply, targets: [target]).first else {
            throw ProviderError.unreadableResponse
        }
        return first
    }

    /// Drafts a mod that captures the look of a prompt (not its subject).
    func draftMod(fromPrompt prompt: String, aspects: [String], settings: SettingsStore) async throws -> QuickMod {
        var mod = try await draft(settings, instructions: PromptBuilder.modFromPromptInstructions(prompt: prompt, aspects: aspects)) {
            try PromptResponseParser.parseModDraft($0)
        }
        mod.changesPose = PromptBuilder.touchesPose(aspects)
        mod.aspects = aspects
        return mod
    }

    struct CommonThreads {
        struct Trigger: Hashable {
            var phrase: String
            var alternative: String
            var note: String
        }
        var summary: String
        var patterns: [String]
        var avoid: [String]
        var triggers: [Trigger] = []
        var notAllowed: [String] = []
        var tips: String = ""
        var mod: QuickMod?
    }

    /// One call: what the working prompts share, plus a drafted mod that writes prompts that way.
    func commonThreads(works: [String], weak: [String], refused: [String] = [], generator: String? = nil,
                       settings: SettingsStore) async throws -> CommonThreads {
        let instructions = PromptBuilder.commonThreadsInstructions(works: works, weak: weak, refused: refused, generator: generator)
        let reply = try await CallContext.$label.withValue("Prompt insights") {
            try await firstAnswer(settings: settings) { try await $0.complete(instructions: instructions) }
        }
        guard let object = PromptResponseParser.jsonObject(in: reply) else { throw ProviderError.unreadableResponse }
        var mod: QuickMod?
        if let modObject = object["mod"], let data = try? JSONSerialization.data(withJSONObject: modObject),
           let json = String(data: data, encoding: .utf8) {
            mod = try? PromptResponseParser.parseModDraft(json)
        }
        let summary = (object["summary"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let patterns = PromptResponseParser.stringArray(object["patterns"])
        guard !summary.isEmpty || !patterns.isEmpty || mod != nil else { throw ProviderError.unreadableResponse }
        let triggers = (object["triggers"] as? [[String: Any]] ?? []).compactMap { item -> CommonThreads.Trigger? in
            func text(_ key: String) -> String { ((item[key] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
            guard !text("phrase").isEmpty, !text("alternative").isEmpty else { return nil }
            return CommonThreads.Trigger(phrase: text("phrase"), alternative: text("alternative"), note: text("note"))
        }
        return CommonThreads(
            summary: summary, patterns: patterns, avoid: PromptResponseParser.stringArray(object["avoid"]),
            triggers: triggers, notAllowed: PromptResponseParser.stringArray(object["not_allowed"]),
            tips: ((object["tips"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines), mod: mod
        )
    }

    /// "Make a Style from Images": one call with all the picked images → a drafted mod.
    /// Most images in one style call; more are split into even batches and merged with one text call.
    static let styleBatchSize = 20

    /// Splits `count` images into even batches of at most `styleBatchSize`.
    static func styleBatches(_ count: Int) -> [Range<Int>] {
        guard count > 0 else { return [] }
        let batches = (count + styleBatchSize - 1) / styleBatchSize
        let size = (count + batches - 1) / batches
        return stride(from: 0, to: count, by: size).map { $0..<min($0 + size, count) }
    }

    /// Image side sent for style drafts: Low detail is cheaper, High sees finer grain and texture.
    static func styleImageSide(lowDetail: Bool) -> Int { lowDetail ? 512 : 1024 }

    func draftStyleMod(images: [Data], aspects: [String], lowDetail: Bool = false, extra: String = "",
                       settings: SettingsStore, progress: ((String) -> Void)? = nil) async throws -> QuickMod {
        try await TaskSound.shared.track {
            try await draftStyleModUntracked(images: images, aspects: aspects, lowDetail: lowDetail, extra: extra,
                                             settings: settings, progress: progress)
        }
    }

    private func draftStyleModUntracked(images: [Data], aspects: [String], lowDetail: Bool, extra: String,
                                        settings: SettingsStore, progress: ((String) -> Void)?) async throws -> QuickMod {
        let side = Self.styleImageSide(lowDetail: lowDetail)
        let batches = Self.styleBatches(images.count)
        var drafts: [QuickMod] = []
        for (number, range) in batches.enumerated() {
            try Task.checkCancellation()
            if batches.count > 1 { progress?("Batch \(number + 1) of \(batches.count)…") }
            let slice = Array(images[range])
            let parts = slice.enumerated().compactMap { index, data in
                ImageProcessor.encoded(data, maxSide: side).map {
                    ImagePart(caption: "Style example \(index + 1) of \(slice.count)", image: $0)
                }
            }
            guard parts.count >= 2 else { throw ImageLoadError.unreadable }
            let instructions = PromptBuilder.styleFromImagesInstructions(
                count: parts.count, aspects: aspects, extra: extra,
                batch: batches.count > 1 ? (number + 1, batches.count) : nil
            )
            let reply = try await CallContext.$label.withValue("Style from images") {
                try await firstAnswer(settings: settings) { try await $0.send(instructions: instructions, images: parts) }
            }
            drafts.append(try PromptResponseParser.parseModDraft(reply))
        }
        var mod: QuickMod
        if drafts.count == 1 {
            mod = drafts[0]
        } else {
            progress?("Merging \(drafts.count) batches…")
            let instructions = PromptBuilder.styleMergeInstructions(drafts: drafts, imageCount: images.count, aspects: aspects, extra: extra)
            let reply = try await CallContext.$label.withValue("Style from images") {
                try await firstAnswer(settings: settings) { try await $0.complete(instructions: instructions) }
            }
            mod = try PromptResponseParser.parseModDraft(reply)
        }
        mod.changesPose = PromptBuilder.touchesPose(aspects)
        mod.aspects = aspects
        return mod
    }

    /// "What do you want to capture?" in Make a Style from Images: one text call that picks the aspect chips.
    func captureAspects(goal: String, available: [String], settings: SettingsStore) async throws
        -> (aspects: [String], suggested: [String], note: String) {
        let instructions = PromptBuilder.captureAspectsInstructions(goal: goal, available: available)
        let reply = try await CallContext.$label.withValue("Capture aspects") {
            try await firstAnswer(settings: settings) { try await $0.complete(instructions: instructions) }
        }
        guard let object = PromptResponseParser.jsonObject(in: reply) else { throw PromptResponseParser.unreadable(reply) }
        let picked = (object["aspects"] as? [String] ?? []).compactMap { name in
            available.first { $0.caseInsensitiveCompare(name.trimmingCharacters(in: .whitespaces)) == .orderedSame }
        }
        let banned = ["face", "facial", "identity", "likeness", "lookalike", "look-alike"]
        let suggested = (object["new_aspects"] as? [String] ?? [])
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { name in !name.isEmpty && name.count <= 30 && !banned.contains { name.lowercased().contains($0) }
                && !available.contains { $0.caseInsensitiveCompare(name) == .orderedSame } }
        return (picked, Array(suggested.prefix(3)), (object["note"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines))
    }

    /// Sends each image alone, with a one-sentence question, to the active provider and returns the ones it
    /// declines, so the user can see and remove them. Only for finding images; the declined ones are not retried.
    func declinedStyleImages(_ images: [(id: UUID, data: Data)], lowDetail: Bool, settings: SettingsStore,
                             progress: (Int) -> Void) async throws -> [UUID] {
        try await TaskSound.shared.track {
            try await declinedStyleImagesUntracked(images, lowDetail: lowDetail, settings: settings, progress: progress)
        }
    }

    private func declinedStyleImagesUntracked(_ images: [(id: UUID, data: Data)], lowDetail: Bool, settings: SettingsStore,
                                              progress: (Int) -> Void) async throws -> [UUID] {
        let provider = try settings.provider(for: settings.activeProvider)
        let side = Self.styleImageSide(lowDetail: lowDetail)
        var declined: [UUID] = []
        for (index, item) in images.enumerated() {
            try Task.checkCancellation()
            progress(index + 1)
            guard let encoded = ImageProcessor.encoded(item.data, maxSide: side) else { continue }
            do {
                _ = try await CallContext.$label.withValue("Find declined image") {
                    try await provider.send(instructions: PromptBuilder.styleProbeInstructions, image: encoded)
                }
            } catch let error as ProviderError {
                guard case .refusal = error else { throw error }
                declined.append(item.id)
            }
        }
        return declined
    }

    /// "Ask AI…" in the mod editor: the whole mod back, changed the way the user asked.
    func reviseMod(_ mod: QuickMod, request: String, settings: SettingsStore) async throws -> (mod: QuickMod, note: String?) {
        try await draft(settings, label: "Mod edit", instructions: PromptBuilder.modRevisionInstructions(mod: mod, request: request)) {
            try PromptResponseParser.parseModRevision($0, base: mod)
        }
    }

    /// Drafts a new mod from a plain-language idea.
    func draftMod(idea: String, settings: SettingsStore) async throws -> QuickMod {
        try await draft(settings, instructions: PromptBuilder.modDraftInstructions(idea: idea)) {
            try PromptResponseParser.parseModDraft($0)
        }
    }

    /// Still-image prompts (Analysis and Mods tabs) or video prompts (Video tab).
    enum CardKind { case image, video }

    func isVideo(_ card: PromptResult, in targets: [GeneratorTarget]) -> Bool {
        Self.target(for: card, in: targets).isVideo
    }

    /// The cards of one kind, in order.
    func cards(_ kind: CardKind, in targets: [GeneratorTarget]) -> [PromptResult] {
        results.filter { isVideo($0, in: targets) == (kind == .video) }
    }

    func cardIDs(_ kind: CardKind, in targets: [GeneratorTarget]) -> Set<PromptResult.ID> {
        Set(cards(kind, in: targets).map(\.id))
    }

    static func target(for result: PromptResult, in targets: [GeneratorTarget]) -> GeneratorTarget {
        targets.first { $0.name == result.targetName }
            ?? GeneratorTarget(
                name: result.targetName,
                styleRules: "Keep the prompt's current format and structure.",
                usesNegativePrompt: result.negativePrompt != nil
            )
    }

    // MARK: Running requests

    /// Re-runs the last request with another provider, without changing the default.
    func retry(with provider: AIProviderKind, settings: SettingsStore) {
        switch lastAction {
        case .analyze(let targets):
            analyze(targets: targets, settings: settings, provider: provider)
        case .applyMod(let mod, let ids, let targets):
            apply(mod, to: ids, targets: targets, settings: settings, provider: provider)
        case .adapt(let text, let expand, let targets):
            adaptText(text, expand: expand, targets: targets, settings: settings, provider: provider)
        case .custom(let rerun):
            rerun(provider)
        case .chat(let text, let scope, let targets):
            sendChat(text, scope: scope, targets: targets, settings: settings, provider: provider, isRetry: true)
        case nil:
            break
        }
    }

    /// Runs `operation` with the provider chain, moving on when a provider declines.
    private func perform(
        _ job: Job, override: AIProviderKind?, settings: SettingsStore, speed: ResponseSpeed? = nil,
        operation: @escaping @MainActor (VisionProvider, [AIProviderKind]) async throws -> Void
    ) {
        let chain = settings.providerChain(startingWith: override ?? settings.activeProvider)
        let providers: [VisionProvider]
        do { providers = try chain.map { try settings.provider(for: $0, speed: speed) } } catch {
            self.error = PresentedError(error)
            return
        }

        error = nil
        switch job {
        case .chat: errorSource = .chat
        case .card: errorSource = .card
        default: errorSource = .main
        }
        declinedDuringRun = []
        self.job = job
        workingWith = providers.first?.kind

        let run = UUID()
        currentRun = run
        let started = ContinuousClock.now
        TaskSound.shared.begin()
        task = Task {
            var outcome: Bool? = false
            defer {
                UsageLog.shared.finishRun(run, totalSeconds: Self.seconds(since: started))
                if currentRun == run { finishRun() }
                TaskSound.shared.end(succeeded: outcome)
            }
            do {
                var declined: [AIProviderKind] = []
                for provider in providers {
                    workingWith = provider.kind
                    do {
                        try await CallContext.$label.withValue(job.timingLabel) {
                            try await CallContext.$runID.withValue(run) {
                                try await operation(provider, declined)
                            }
                        }
                        outcome = error == nil
                        return
                    } catch ProviderError.refusal(let kind) {
                        declined.append(kind)
                        declinedDuringRun = declined
                    }
                }
                // Everyone in the chain declined: offer the remaining providers that have keys.
                let options = AIProviderKind.allCases.filter { !chain.contains($0) && KeychainService.hasKey(for: $0) }
                error = .declined(by: declined, retryOptions: options)
            } catch is CancellationError {
                // Cancelled by the user or by loading a new image.
                outcome = nil
            } catch {
                if Task.isCancelled { outcome = nil } else { self.error = PresentedError(error) }
            }
        }
    }

    /// Runs a job that manages its own providers (image generation, batches), with the busy overlay and Stop.
    private func runJob(_ job: Job, operation: @escaping @MainActor () async throws -> Void) {
        guard !isBusy else { return }
        error = nil
        errorSource = .main
        declinedDuringRun = []
        self.job = job
        let run = UUID()
        currentRun = run
        let started = ContinuousClock.now
        TaskSound.shared.begin()
        task = Task {
            var outcome: Bool? = false
            defer {
                UsageLog.shared.finishRun(run, totalSeconds: Self.seconds(since: started))
                if currentRun == run { finishRun() }
                TaskSound.shared.end(succeeded: outcome)
            }
            do {
                try await CallContext.$label.withValue(job.timingLabel) {
                    try await CallContext.$runID.withValue(run) { try await operation() }
                }
                outcome = error == nil
            }
            catch is CancellationError { outcome = nil }
            catch { if Task.isCancelled { outcome = nil } else { self.error = PresentedError(error) } }
        }
    }

    /// Makes sure the current session has a History entry (so files can be stored with it).
    private func ensureEntry() -> UUID? {
        if let id = currentEntryID { return id }
        guard hasWork, !results.isEmpty else { return nil }
        currentEntryID = UUID()
        entryCreatedAt = Date()
        saveNow()
        return currentEntryID
    }

    // MARK: Image generation

    /// Generates an image from a card's prompt and keeps it with the card (and History).
    func generateImage(for cardID: PromptResult.ID, settings: SettingsStore) {
        guard let card = results.first(where: { $0.id == cardID }) else { return }
        let generators: [ImageGenerator]
        do { generators = try settings.imageGenerators() } catch {
            self.error = PresentedError(title: "Add an xAI or OpenAI key to generate images",
                                        suggestion: "Image generation uses Grok Imagine (xAI) or GPT Image (OpenAI). Add a key in Settings → Providers.",
                                        pointsToSettings: true)
            return
        }
        guard let entryID = ensureEntry() else { return }
        let prompt = card.prompt
        let aspect = image?.aspectRatio
        runJob(.working("Generating an image")) { [weak self] in
            var declined: [AIProviderKind] = []
            for generator in generators {
                self?.workingWith = generator.kind
                do {
                    let data = try await generator.generate(prompt: prompt, aspect: aspect)
                    try Task.checkCancellation()
                    guard let self, let i = self.results.firstIndex(where: { $0.id == cardID }) else { return }
                    let generated = GeneratedImage(provider: generator.kind, model: generator.model, prompt: prompt,
                                                   fileName: "gen-\(UUID().uuidString).png")
                    self.history.saveGenerated(data, entry: entryID, fileName: generated.fileName)
                    self.results[i].generations = (self.results[i].generations ?? []) + [generated]
                    self.lastGenerated = (cardID, generated.id)
                    return
                } catch ProviderError.refusal(let kind) {
                    declined.append(kind)
                    self?.declinedDuringRun = declined
                }
            }
            throw ProviderError.refusal(declined.first ?? settings.imageProvider)
        }
    }

    /// The image just generated, so the view can open it for comparison.
    var lastGenerated: (card: PromptResult.ID, image: GeneratedImage.ID)?

    func generatedImage(_ generated: GeneratedImage) -> NSImage? {
        guard let entry = currentEntryID else { return nil }
        return history.generatedImage(entry: entry, fileName: generated.fileName)
    }

    func generatedURL(_ generated: GeneratedImage) -> URL? {
        currentEntryID.map { history.generatedURL(entry: $0, fileName: generated.fileName) }
    }

    /// Adds a result image you made elsewhere (e.g. on grok.com) to a card, for comparing.
    func addResultImage(_ source: ImageImporter.Source, to cardID: PromptResult.ID) {
        guard let entryID = ensureEntry(), let card = results.first(where: { $0.id == cardID }) else { return }
        let prompt = card.prompt
        Task {
            let data: Data?
            switch source {
            case .file(let url):
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                data = try? Data(contentsOf: url)
            case .data(let d, _):
                data = d
            }
            guard let data, (try? ImageProcessor.load(data: data, name: nil)) != nil,
                  let i = results.firstIndex(where: { $0.id == cardID }) else {
                error = PresentedError(ImageLoadError.unreadable)
                return
            }
            let added = GeneratedImage(provider: nil, model: "Added by you", prompt: prompt, fileName: "result-\(UUID().uuidString).img")
            history.saveGenerated(data, entry: entryID, fileName: added.fileName)
            results[i].generations = (results[i].generations ?? []) + [added]
            lastGenerated = (cardID, added.id)
        }
    }

    func deleteGenerated(_ generatedID: GeneratedImage.ID, from cardID: PromptResult.ID) {
        guard let i = results.firstIndex(where: { $0.id == cardID }),
              let g = results[i].generations?.first(where: { $0.id == generatedID }) else { return }
        if let entry = currentEntryID { history.deleteGenerated(entry: entry, fileName: g.fileName) }
        results[i].generations?.removeAll { $0.id == generatedID }
    }

    func rateGenerated(_ generatedID: GeneratedImage.ID, on cardID: PromptResult.ID, rating: Int?) {
        guard let i = results.firstIndex(where: { $0.id == cardID }),
              let g = results[i].generations?.firstIndex(where: { $0.id == generatedID }) else { return }
        results[i].generations?[g].rating = rating
    }

    // MARK: Compare + "Make it more like"

    /// Compares a generated image with the original and proposes a better prompt. The round is kept on the card,
    /// and earlier rounds go along so a fix that didn't help isn't tried again.
    func compare(_ generated: GeneratedImage, cardID: PromptResult.ID, targets: [GeneratorTarget], settings: SettingsStore) async throws {
        guard let original = image, let card = results.first(where: { $0.id == cardID }),
              let url = generatedURL(generated), let data = try? Data(contentsOf: url) else { throw ProviderError.unreadableResponse }
        if let note = generated.note, let reason = ContentGuard.problem(in: note) { throw ContentGuard.Blocked(reason: reason) }
        let generatedImage = try ImageProcessor.load(data: data, name: "generated")
        let (instructions, maker) = Self.comparePlan(generated, card: card, targets: targets, tasteful: settings.tasteful)
        let reply = try await firstAnswer(settings: settings) {
            try await $0.analyze(images: [ImagePart(caption: "Image 1: the ORIGINAL", image: original.encoded),
                                          ImagePart(caption: "Image 2: the GENERATED attempt", image: generatedImage.encoded)],
                                 instructions: instructions)
        }
        let round = try Self.readRound(reply, generated: generated, card: card, maker: maker)
        if let i = results.firstIndex(where: { $0.id == cardID }) { results[i].addRound(round) }
        if let entry = currentEntryID, let miss = Self.miss(in: reply, generated: generated, card: card, image: entry) {
            AnalysisLearning.shared.record(miss)
            Task {
                await AnalysisLearning.shared.checkIfDue { instructions in
                    try await self.firstAnswer(settings: settings) { try await $0.complete(instructions: instructions) }
                }
            }
        }
    }

    /// What the comparison says about the analysis itself. A prompt changed by mods is meant to differ from the
    /// image, so then only the user's words count; a prompt marked Refused isn't used at all.
    static func miss(in reply: String, generated: GeneratedImage, card: PromptResult, image: UUID) -> AnalysisMiss? {
        guard let object = PromptResponseParser.jsonObject(in: reply),
              !card.markedVersions.contains(where: { $0.outcome == .refused && $0.prompt == generated.prompt }) else { return nil }
        let mods = card.versions.last { $0.prompt == generated.prompt }?.appliedMods ?? card.appliedMods
        let note = generated.note?.trimmingCharacters(in: .whitespacesAndNewlines)
        let miss = AnalysisMiss(imageID: image, resultID: generated.id,
                                missed: mods.isEmpty ? Array(PromptResponseParser.stringArray(object["missed"]).prefix(5)) : [],
                                note: note?.isEmpty == false ? note : nil)
        return miss.missed.isEmpty && miss.note == nil ? nil : miss
    }

    func noteGenerated(_ generatedID: GeneratedImage.ID, on cardID: PromptResult.ID, note: String) {
        guard let i = results.firstIndex(where: { $0.id == cardID }),
              let g = results[i].generations?.firstIndex(where: { $0.id == generatedID }) else { return }
        results[i].generations?[g].note = note.isEmpty ? nil : note
    }

    /// Read Pose: how the AI reads the edited person's painting, in words the user can correct. Only the painting is sent.
    func readPose(_ referenceID: UUID, settings: SettingsStore) async throws {
        guard let reference = references.first(where: { $0.id == referenceID }), let painting = reference.painting, !painting.isEmpty,
              let picture = PosePainter.picture([(painting, nil)], width: reference.pixelWidth, height: reference.pixelHeight),
              let png = ReferenceVision.pngData(picture) else { return }
        let person = reference.activePersonID
        let visible = PosePainter.visibleParts(painting, width: reference.pixelWidth, height: reference.pixelHeight)
        let note = PosePainter.key(for: visible) + " " + PosePainter.hiddenNote(painting, visible: visible)
        let reply = try await CallContext.$label.withValue("Read pose") {
            try await firstAnswer(settings: settings) {
                try await $0.analyze(images: [ImagePart(caption: "The painted pose", image: EncodedImage(data: png, mediaType: "image/png"))],
                                     instructions: PromptBuilder.readPoseInstructions(note: note))
            }
        }
        guard let text = (PromptResponseParser.jsonObject(in: reply)?["pose"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !text.isEmpty else { throw ProviderError.unreadableResponse }
        if let reason = ContentGuard.problem(in: text) { throw ContentGuard.Blocked(reason: reason) }
        changePainting(referenceID, of: person) { now in
            now.reading = text
            now.isReadingOld = now.strokes != painting.strokes || now.base != painting.base || now.hidden != painting.hidden
        }
    }

    /// Changes one person's painting, whoever is being edited now.
    func changePainting(_ referenceID: UUID, of person: UUID, _ change: (inout PosePainting) -> Void) {
        guard let i = references.firstIndex(where: { $0.id == referenceID }) else { return }
        if references[i].activePersonID == person {
            var painting = references[i].painting ?? PosePainting()
            change(&painting)
            references[i].painting = painting
        } else {
            references[i].update(person) { found in
                var painting = found.painting ?? PosePainting()
                change(&painting)
                found.painting = painting
            }
        }
    }

    /// Fill Body: the person's outline from the photo, in the parts' colours. False when no outline or figure is found.
    func fillBody(_ referenceID: UUID) async -> Bool {
        guard let reference = references.first(where: { $0.id == referenceID }), let pose = reference.pose,
              let archive = referenceImages[referenceID]?.archive else { return false }
        let person = reference.activePersonID
        let others = reference.allPeople.filter { $0.id != person }.compactMap(\.pose)
        let grid = await Task.detached(priority: .userInitiated) { () -> PaintGrid? in
            guard let image = ReferencePayload.covered(archive: archive, strokes: []),
                  let mask = PosePainter.personMask(image) else { return nil }
            return PosePainter.grid(mask: mask, pose: pose, perspective: reference.perspective, others: others, aspect: reference.aspectRatio)
        }.value
        guard let grid else { return false }
        changePainting(referenceID, of: person) { $0.paint { $0.base = grid; $0.strokes = [] } }
        return true
    }

    /// What Compare & Improve sends, and the target its lesson would be about.
    static func comparePlan(_ generated: GeneratedImage, card: PromptResult, targets: [GeneratorTarget], tasteful: Bool)
        -> (instructions: String, maker: GeneratorTarget?) {
        let target = target(for: card, in: targets)
        let maker = GeneratorTarget.maker(of: generated, card: target, in: targets)
        let rating = card.generations?.first { $0.id == generated.id }?.rating ?? generated.rating
        // Ratings may have been set after the round was made.
        let history = card.roundsBefore(generated).map { round in
            var round = round
            round.rating = card.generations?.first { $0.id == round.resultID }?.rating ?? round.rating
            round.note = card.generations?.first { $0.id == round.resultID }?.note ?? round.note
            return round
        }
        let instructions = PromptBuilder.compareInstructions(
            used: generated.prompt, usedNegative: card.negative(for: generated.prompt),
            current: card.prompt == generated.prompt ? nil : (card.prompt, card.negativePrompt),
            target: target, maker: maker, rating: rating, note: generated.note, history: history, skippedLessons: skippedLessons(card), tasteful: tasteful
        )
        return (instructions, maker)
    }

    private static func skippedLessons(_ card: PromptResult) -> [String] {
        (card.improveRounds ?? []).filter { $0.lessonState == .skipped }.compactMap(\.lesson)
    }

    /// Reads the reply. A lesson needs an earlier round to build on and passes the checks in `TargetLesson.usable`.
    static func readRound(_ reply: String, generated: GeneratedImage, card: PromptResult, maker: GeneratorTarget?) throws -> ImproveRound {
        guard let object = PromptResponseParser.jsonObject(in: reply),
              let prompt = (object["prompt"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !prompt.isEmpty
        else { throw ProviderError.unreadableResponse }
        if let reason = ContentGuard.problem(in: prompt) { throw ContentGuard.Blocked(reason: reason) }
        let list = { (key: String) in PromptResponseParser.stringArray(object[key]) }
        var round = ImproveRound(
            resultID: generated.id, generator: maker?.name ?? card.targetName, usedPrompt: generated.prompt, basePrompt: card.prompt,
            rating: card.generations?.first { $0.id == generated.id }?.rating ?? generated.rating,
            note: generated.note,
            differences: list("differences"), changes: list("changes"), prompt: prompt,
            negativePrompt: (object["negative_prompt"] as? String).flatMap { $0.isEmpty || $0.lowercased() == "null" ? nil : $0 }
        )
        if !card.roundsBefore(generated).isEmpty {
            round.better = list("better")
            round.unchanged = list("unchanged")
            round.worse = list("worse")
            if let maker, let lesson = TargetLesson.usable(object["lesson"] as? String,
                                                           known: maker.lessons.map(\.text) + skippedLessons(card)) {
                round.lesson = lesson
                round.lessonState = .suggested
            }
        }
        return round
    }

    /// Applies a comparison's improved prompt as a new version.
    func applyFix(_ round: ImproveRound, to cardID: PromptResult.ID) {
        guard let i = results.firstIndex(where: { $0.id == cardID }) else { return }
        var card = results[i]
        card.update(prompt: round.prompt, negativePrompt: round.negativePrompt ?? card.negativePrompt,
                    mods: card.appliedMods, cause: "Closer to original", provider: nil)
        card.updateRound(round.id) { $0.appliedAt = $0.appliedAt ?? Date() }
        results[i] = card
    }

    /// Save or Skip for a suggested lesson.
    func answerLesson(_ round: ImproveRound, on cardID: PromptResult.ID, save: Bool, targets: TargetStore) {
        guard let lesson = round.lesson, let i = results.firstIndex(where: { $0.id == cardID }) else { return }
        if save {
            guard let target = targets.targets.first(where: { $0.name == round.generator }) else { return }
            targets.addLesson(lesson, to: target.id)
        }
        results[i].updateRound(round.id) { $0.lessonState = save ? .saved : .skipped }
    }

    /// Starts over: the next comparison knows nothing about earlier rounds.
    func forgetRounds(on cardID: PromptResult.ID) {
        guard let i = results.firstIndex(where: { $0.id == cardID }) else { return }
        results[i].improveRounds = nil
    }

    // MARK: Characters

    struct CharacterDraft {
        var name: String
        var appearance: String
        var outfit: String
    }

    /// Describes the main person in the current image as a reusable, adult-only character.
    func describeCharacter(settings: SettingsStore) async throws -> CharacterDraft {
        guard let image else { throw CharacterError.noPerson }
        let reply = try await firstAnswer(settings: settings) {
            try await $0.analyze(image: image.encoded, instructions: PromptBuilder.characterDescribeInstructions())
        }
        guard let object = PromptResponseParser.jsonObject(in: reply) else { throw ProviderError.unreadableResponse }
        if object["has_person"] as? Bool == false { throw CharacterError.noPerson }
        guard object["adult"] as? Bool == true else { throw CharacterError.notAdult }
        let appearance = (object["appearance"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !appearance.isEmpty else { throw CharacterError.noPerson }
        return CharacterDraft(name: object["name"] as? String ?? "", appearance: appearance,
                              outfit: (object["outfit"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines))
    }

    /// Puts a saved character into the given cards (a new version on each).
    func insertCharacter(
        _ character: SavedCharacter, into cardIDs: Set<PromptResult.ID>? = nil, targets: [GeneratorTarget],
        settings: SettingsStore, provider override: AIProviderKind? = nil
    ) {
        guard !isBusy else { return }
        for i in results.indices { results[i].commitManualEdit() }
        let cards = results.filter { cardIDs?.contains($0.id) ?? true }
        guard !cards.isEmpty else { return }
        let pairs = cards.map { (result: $0, target: Self.target(for: $0, in: targets)) }
        let instructions = PromptBuilder.characterInsertInstructions(prompts: pairs, character: character, tasteful: settings.tasteful)
        let ids = Set(cards.map(\.id))
        lastAction = .custom { [weak self] in self?.insertCharacter(character, into: cardIDs, targets: targets, settings: settings, provider: $0) }

        perform(.mod(name: "Character: " + character.name, cardIDs: ids), override: override, settings: settings) { [weak self] provider, _ in
            let reply = try await provider.complete(instructions: instructions)
            try Task.checkCancellation()
            let parsed = try PromptResponseParser.parse(reply, targets: pairs.map(\.target))
            guard let self else { return }
            for new in parsed {
                guard let i = self.results.firstIndex(where: { ids.contains($0.id) && $0.targetName == new.targetName }) else { continue }
                let old = self.results[i]
                var prompt = new.prompt
                if let face = character.faceSentence { prompt = FaceCode.ensure(face, in: prompt) }
                self.results[i].faceLock = character.faceSentence
                self.results[i].characterName = character.name
                self.results[i].characterSeed = character.seed
                self.results[i].update(
                    prompt: prompt, negativePrompt: new.negativePrompt ?? old.negativePrompt,
                    mods: old.appliedMods, cause: "Character: " + character.name, provider: provider.kind
                )
            }
        }
    }

    /// Adds a negative preset's terms to a card (a new version).
    func addNegatives(_ preset: NegativePreset, to cardID: PromptResult.ID) {
        guard let i = results.firstIndex(where: { $0.id == cardID }) else { return }
        let card = results[i]
        let merged = NegativeStore.merge(card.negativePrompt, adding: preset.terms)
        guard merged != (card.negativePrompt ?? "") else { return }
        results[i].update(prompt: card.prompt, negativePrompt: merged, mods: card.appliedMods,
                          cause: "Negatives: " + preset.name, provider: nil)
    }

    // MARK: Colour palette

    /// Puts the image's measured palette into every prompt (a new version on each).
    func applyPalette(_ colors: [PaletteColor], targets: [GeneratorTarget], settings: SettingsStore, provider override: AIProviderKind? = nil) {
        guard !isBusy, !colors.isEmpty, !results.isEmpty else { return }
        for i in results.indices { results[i].commitManualEdit() }
        let pairs = results.map { (result: $0, target: Self.target(for: $0, in: targets)) }
        let instructions = PromptBuilder.paletteInstructions(prompts: pairs, palette: ColorPalette.describe(colors), tasteful: settings.tasteful)
        let ids = Set(results.map(\.id))
        lastAction = .custom { [weak self] in self?.applyPalette(colors, targets: targets, settings: settings, provider: $0) }
        perform(.mod(name: "Colour palette", cardIDs: ids), override: override, settings: settings) { [weak self] provider, _ in
            let reply = try await provider.complete(instructions: instructions)
            try Task.checkCancellation()
            let parsed = try PromptResponseParser.parse(reply, targets: pairs.map(\.target))
            guard let self else { return }
            for new in parsed {
                guard let i = self.results.firstIndex(where: { ids.contains($0.id) && $0.targetName == new.targetName }) else { continue }
                let old = self.results[i]
                self.results[i].update(prompt: new.prompt, negativePrompt: new.negativePrompt ?? old.negativePrompt,
                                       mods: old.appliedMods, cause: "Colour palette", provider: provider.kind)
            }
        }
    }

    // MARK: Video frames

    /// Frames picked from a video (in clip order): the first becomes the session's image, and one request with
    /// all frames writes prompts for the video targets.
    func makeVideoPrompts(frames: [(data: Data, caption: String)], targets: [GeneratorTarget], settings: SettingsStore) {
        guard frames.count >= 2, !isBusy else { return }
        let video = targets.filter(\.isVideo)
        let chosen = (video.contains(where: \.isEnabled) ? video.filter(\.isEnabled) : video)
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        guard !chosen.isEmpty else {
            error = PresentedError(title: "No video targets", suggestion: "Add or restore a video target (Veo, Kling…) in Settings → Targets.")
            return
        }
        Task {
            await load(.data(frames[0].data, name: frames[0].caption)).value
            guard image != nil else { return }
            workspaceTab = .video
            analyzeVideoFrames(frames, targets: chosen, settings: settings)
        }
    }

    private func analyzeVideoFrames(
        _ frames: [(data: Data, caption: String)], targets: [GeneratorTarget], settings: SettingsStore,
        provider override: AIProviderKind? = nil
    ) {
        guard let image, !isBusy else { return }
        let captions = frames.enumerated().map { "frame \($0.offset + 1): \($0.element.caption)" }
        let instructions = PromptBuilder.videoFramesInstructions(
            frameCaptions: captions, targets: targets, image: image, tasteful: settings.tasteful, language: settings.analysisLanguage
        )
        let parts = frames.enumerated().compactMap { index, frame in
            ImageProcessor.encoded(frame.data, maxSide: 1024).map {
                ImagePart(caption: "Frame \(index + 1) of \(frames.count) (\(frame.caption))", image: $0)
            }
        }
        lastAction = .custom { [weak self] in self?.analyzeVideoFrames(frames, targets: targets, settings: settings, provider: $0) }
        entryTargetNames = targets.map(\.name)
        entryTasteful = settings.tasteful
        perform(.analysis, override: override, settings: settings) { [weak self] provider, declined in
            let reply = try await CallContext.$label.withValue("Video from frames") {
                try await provider.analyze(images: parts, instructions: instructions)
            }
            try Task.checkCancellation()
            let parsed = try PromptResponseParser.parse(reply, targets: targets)
            self?.mergeAnalysis(parsed, provider: provider.kind, declined: declined,
                                firstCause: "Video from \(frames.count) frames", againCause: "Video Again")
        }
        if isAnalyzing { pendingTargetNames = targets.map(\.name) }
    }

    // MARK: Video tab

    /// The Video tab's source card (a still prompt) and the actions to add.
    var videoSourceID: PromptResult.ID?
    var videoActions: [String] = [""]

    /// "Make Video Prompt…" on an image card: opens the Video tab with that card as the source.
    func startVideo(from cardID: PromptResult.ID) {
        videoSourceID = cardID
        workspaceTab = .video
    }

    /// Writes video prompts (one per enabled video target, or all video targets if none is enabled) from a still
    /// prompt, with the actions added on top of what the subject already does. If they can't all happen at once,
    /// asks how to combine them first. Existing video cards get a new version; missing ones are added.
    func makeVideo(
        from cardID: PromptResult.ID, actions: [String], motion: String, camera: String, seconds: Int, sound: Bool,
        targets: [GeneratorTarget], settings: SettingsStore, resolution: String? = nil, provider override: AIProviderKind? = nil
    ) {
        guard !isBusy, let index = results.firstIndex(where: { $0.id == cardID }) else { return }
        let video = targets.filter(\.isVideo)
        let chosen = (video.contains(where: \.isEnabled) ? video.filter(\.isEnabled) : video)
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        guard !chosen.isEmpty else {
            error = PresentedError(title: "No video targets", suggestion: "Add or restore a video target (Veo, Kling…) in Settings → Targets.")
            errorSource = .main
            return
        }
        results[index].commitManualEdit()
        let source = results[index]
        let actions = actions.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        let instructions = PromptBuilder.videoFromPromptInstructions(
            prompt: source.prompt, negative: source.negativePrompt, actions: actions, motion: motion, camera: camera,
            seconds: seconds, sound: sound, resolution: resolution, targets: chosen, image: image,
            tasteful: settings.tasteful, language: settings.analysisLanguage
        )
        lastAction = .custom { [weak self] in
            self?.makeVideo(from: cardID, actions: actions, motion: motion, camera: camera, seconds: seconds, sound: sound,
                            targets: targets, settings: settings, resolution: resolution, provider: $0)
        }
        let cause = actions.isEmpty
            ? "Video from \(source.targetName)"
            : "Video from \(source.targetName) + " + Self.shortened(actions.joined(separator: ", "), to: 40)
        perform(.working("Writing video prompts"), override: override, settings: settings) { [weak self] provider, _ in
            let reply = try await CallContext.$label.withValue("Make video prompt") {
                try await provider.complete(instructions: instructions)
            }
            try Task.checkCancellation()
            guard let self else { return }
            if resolution == nil, let object = PromptResponseParser.jsonObject(in: reply),
               let note = (object["conflict"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !note.isEmpty {
                let options = PromptResponseParser.stringArray(object["options"])
                self.pendingModQuestion = ModQuestion(
                    modID: nil, modName: "Make Video Prompt", question: note, options: options, allowsCustom: true, lastChoice: nil
                ) { [weak self] answer in
                    self?.makeVideo(from: cardID, actions: actions, motion: motion, camera: camera, seconds: seconds, sound: sound,
                                    targets: targets, settings: settings, resolution: answer ?? "")
                }
                return
            }
            let parsed = try PromptResponseParser.parse(reply, targets: chosen)
            for card in parsed {
                if let i = self.results.firstIndex(where: { $0.targetName == card.targetName }) {
                    self.results[i].update(prompt: card.prompt, negativePrompt: card.negativePrompt ?? self.results[i].negativePrompt,
                                           mods: [], cause: cause, provider: provider.kind)
                } else {
                    var new = card
                    new.record(cause: cause, provider: provider.kind)
                    self.results.append(new)
                }
            }
        }
    }

    // MARK: Add action

    /// Adds an action on top of what the subject already does. If it can't all happen at once, asks which way
    /// to combine them (nothing changes until then). One new timeline version.
    func addAction(
        _ action: String, to cardID: PromptResult.ID, targets: [GeneratorTarget], settings: SettingsStore,
        resolution: String? = nil, provider override: AIProviderKind? = nil
    ) {
        let action = action.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !action.isEmpty, !isBusy, let index = results.firstIndex(where: { $0.id == cardID }) else { return }
        results[index].commitManualEdit()
        let card = results[index]
        let target = Self.target(for: card, in: targets)
        let instructions = PromptBuilder.addActionInstructions(
            prompt: card.prompt, negative: card.negativePrompt, target: target, action: action,
            resolution: resolution, tasteful: settings.tasteful
        )
        lastAction = .custom { [weak self] in
            self?.addAction(action, to: cardID, targets: targets, settings: settings, resolution: resolution, provider: $0)
        }
        let cause = "Added action: " + Self.shortened(action, to: 40)
        perform(.mod(name: "Add Action", cardIDs: [cardID]), override: override, settings: settings) { [weak self] provider, _ in
            let reply = try await CallContext.$label.withValue("Add action") {
                try await provider.complete(instructions: instructions)
            }
            try Task.checkCancellation()
            guard let object = PromptResponseParser.jsonObject(in: reply) else { throw PromptResponseParser.unreadable(reply) }
            guard let self else { return }
            if resolution == nil, let note = (object["conflict"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !note.isEmpty {
                let options = PromptResponseParser.stringArray(object["options"])
                self.pendingModQuestion = ModQuestion(
                    modID: nil, modName: "Add Action", question: note, options: options, allowsCustom: true, lastChoice: nil
                ) { [weak self] answer in
                    self?.addAction(action, to: cardID, targets: targets, settings: settings, resolution: answer ?? "")
                }
                return
            }
            guard let prompt = (object["prompt"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !prompt.isEmpty
            else { throw PromptResponseParser.unreadable(reply) }
            try ContentGuard.check([prompt])
            guard let i = self.results.firstIndex(where: { $0.id == cardID }) else { return }
            let old = self.results[i]
            let negative = (object["negative_prompt"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? old.negativePrompt
            self.results[i].update(prompt: prompt, negativePrompt: negative, mods: old.appliedMods,
                                   cause: cause, provider: provider.kind)
        }
    }

    // MARK: Length guard

    /// Rewrites a card's prompt to fit its target's word limit (a new version).
    func shorten(_ cardID: PromptResult.ID, targets: [GeneratorTarget], settings: SettingsStore, provider override: AIProviderKind? = nil) {
        guard !isBusy, let index = results.firstIndex(where: { $0.id == cardID }) else { return }
        results[index].commitManualEdit()
        let card = results[index]
        let target = Self.target(for: card, in: targets)
        guard let limit = target.effectiveWordLimit else { return }
        let instructions = PromptBuilder.shortenInstructions(prompt: card.prompt, target: target, limit: limit, tasteful: settings.tasteful)
        lastAction = .custom { [weak self] in self?.shorten(cardID, targets: targets, settings: settings, provider: $0) }
        perform(.mod(name: "Shorten", cardIDs: [cardID]), override: override, settings: settings) { [weak self] provider, _ in
            let reply = try await provider.complete(instructions: instructions)
            try Task.checkCancellation()
            guard let object = PromptResponseParser.jsonObject(in: reply),
                  let prompt = (object["prompt"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !prompt.isEmpty
            else { throw ProviderError.unreadableResponse }
            try ContentGuard.check([prompt])
            guard let self, let i = self.results.firstIndex(where: { $0.id == cardID }) else { return }
            let old = self.results[i]
            self.results[i].update(prompt: prompt, negativePrompt: old.negativePrompt, mods: old.appliedMods,
                                   cause: "Shortened to \(limit) words", provider: provider.kind)
        }
    }

    // MARK: Variations

    struct Variation: Identifiable, Hashable {
        let id = UUID()
        var title: String
        var prompt: String
    }

    /// Alternative versions of a card's prompt (shown in a sheet; nothing changes until you pick one).
    func variations(of cardID: PromptResult.ID, count: Int, wild: Bool, targets: [GeneratorTarget], settings: SettingsStore) async throws -> [Variation] {
        guard let card = results.first(where: { $0.id == cardID }) else { throw ProviderError.unreadableResponse }
        let target = Self.target(for: card, in: targets)
        let instructions = PromptBuilder.variationsInstructions(prompt: card.prompt, target: target, count: count, wild: wild, tasteful: settings.tasteful)
        let reply = try await firstAnswer(settings: settings) { try await $0.complete(instructions: instructions) }
        guard let object = PromptResponseParser.jsonObject(in: reply),
              let items = object["variations"] as? [[String: Any]] else { throw ProviderError.unreadableResponse }
        let list = items.compactMap { item -> Variation? in
            guard let prompt = (item["prompt"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !prompt.isEmpty,
                  ContentGuard.problem(in: prompt) == nil else { return nil }
            return Variation(title: (item["title"] as? String) ?? "Variation", prompt: prompt)
        }
        guard !list.isEmpty else { throw ProviderError.unreadableResponse }
        return list
    }

    // MARK: Prompt variables

    /// Turns a phrase of the prompt into a variable with options.
    func addVariable(_ variable: PromptVariable, to cardID: PromptResult.ID) {
        guard let i = results.firstIndex(where: { $0.id == cardID }) else { return }
        var list = results[i].variables ?? []
        // A new variable must point at text that's in the prompt; edits of an existing one are always kept.
        guard list.contains(where: { $0.id == variable.id }) || results[i].prompt.contains(variable.current) else { return }
        list.removeAll { $0.id == variable.id }
        var variable = variable
        if !variable.options.contains(variable.current) { variable.options.insert(variable.current, at: 0) }
        list.append(variable)
        results[i].variables = list
        scheduleSave()
    }

    func removeVariable(_ id: PromptVariable.ID, from cardID: PromptResult.ID) {
        guard let i = results.firstIndex(where: { $0.id == cardID }) else { return }
        results[i].variables?.removeAll { $0.id == id }
        scheduleSave()
    }

    /// Puts another option into the prompt: one timeline step "name → value".
    func setVariable(_ id: PromptVariable.ID, to value: String, on cardID: PromptResult.ID) {
        setVariables([id: value], on: cardID, cause: nil)
    }

    /// Picks a random other option for every variable: one timeline step.
    func randomizeVariables(on cardID: PromptResult.ID) {
        guard let i = results.firstIndex(where: { $0.id == cardID }) else { return }
        var picks: [PromptVariable.ID: String] = [:]
        for variable in results[i].variables ?? [] where !variable.isMissing(in: results[i].prompt) {
            let now = variable.present(in: results[i].prompt)
            if let pick = variable.options.filter({ $0 != now }).randomElement() { picks[variable.id] = pick }
        }
        setVariables(picks, on: cardID, cause: "Randomized variables")
    }

    private func setVariables(_ picks: [PromptVariable.ID: String], on cardID: PromptResult.ID, cause: String?) {
        guard !picks.isEmpty, let i = results.firstIndex(where: { $0.id == cardID }) else { return }
        results[i].commitManualEdit()
        var prompt = results[i].prompt
        var variables = results[i].variables ?? []
        var changes: [String] = []
        for j in variables.indices {
            guard let value = picks[variables[j].id], let now = variables[j].present(in: prompt), value != now,
                  let range = prompt.range(of: now) else { continue }
            prompt.replaceSubrange(range, with: value)
            changes.append("\(variables[j].name) → \(value)")
            variables[j].current = value
        }
        guard !changes.isEmpty else { return }
        let old = results[i]
        results[i].variables = variables
        results[i].update(prompt: prompt, negativePrompt: old.negativePrompt, mods: old.appliedMods,
                          cause: cause ?? changes.joined(separator: ", "), provider: nil)
    }

    /// AI suggestions for a variable: a short name and alternative phrases that fit the same spot.
    func suggestVariableOptions(phrase: String, prompt: String, settings: SettingsStore) async throws -> (name: String, options: [String]) {
        let reply = try await CallContext.$label.withValue("Variable options") {
            try await firstAnswer(settings: settings) {
                try await $0.complete(instructions: PromptBuilder.variableOptionsInstructions(phrase: phrase, prompt: prompt))
            }
        }
        guard let object = PromptResponseParser.jsonObject(in: reply) else { throw ProviderError.unreadableResponse }
        let name = (object["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return (name, PromptResponseParser.options(in: object["options"]))
    }

    /// Uses a variation as the card's prompt (a new timeline version; the old one stays in History).
    func useVariation(_ variation: Variation, on cardID: PromptResult.ID, wild: Bool) {
        guard let i = results.firstIndex(where: { $0.id == cardID }) else { return }
        let old = results[i]
        results[i].update(prompt: variation.prompt, negativePrompt: old.negativePrompt, mods: old.appliedMods,
                          cause: (wild ? "Wild variation: " : "Variation: ") + variation.title, provider: nil)
    }

    // MARK: Organize view

    /// Cards whose prompt is being sorted into sections right now.
    private(set) var organizing: Set<PromptResult.ID> = []
    /// Cards whose last sort failed (with a short reason), so the view can offer Try Again.
    private(set) var organizeErrors: [PromptResult.ID: String] = [:]

    /// Classifies a card's prompt once per text; cached on the card (and saved in History).
    /// Runs quietly in the background, without the busy overlay.
    func organize(_ cardID: PromptResult.ID, settings: SettingsStore) {
        guard !organizing.contains(cardID),
              let card = results.first(where: { $0.id == cardID }), card.currentOrganization == nil else { return }
        let prompt = card.prompt
        guard !prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        organizing.insert(cardID)
        organizeErrors[cardID] = nil
        Task {
            defer { organizing.remove(cardID) }
            do {
                let answer = try await CallContext.$label.withValue("Organize") {
                    try await firstAnswer(settings: settings) {
                        try await $0.complete(instructions: PromptBuilder.organizeInstructions(prompt: prompt))
                    }
                }
                guard let object = PromptResponseParser.jsonObject(in: answer),
                      let items = object["phrases"] as? [[String: Any]] else { throw ProviderError.unreadableResponse }
                let phrases: [(String, PromptSection)] = items.compactMap { item in
                    guard let text = item["text"] as? String else { return nil }
                    let section = PromptSection(rawValue: (item["section"] as? String ?? "").lowercased()) ?? .other
                    return (text, section)
                }
                let organized = OrganizedPrompt.align(prompt: prompt, phrases: phrases)
                // Only store it if the prompt didn't change meanwhile.
                if let i = results.firstIndex(where: { $0.id == cardID }), results[i].prompt == prompt {
                    results[i].cacheOrganization(organized)
                }
            } catch {
                let p = PresentedError(error)
                organizeErrors[cardID] = p.title
            }
        }
    }

    /// The organization a section edit started from, per card, so each keystroke rebuilds from the same base.
    @ObservationIgnored private var sectionEditBase: [PromptResult.ID: OrganizedPrompt] = [:]

    /// Editing a section in the Organize view changes the real prompt as you type (so Copy always copies
    /// the up-to-date prompt). The timeline version is recorded when you leave the field.
    func liveEditSection(_ section: PromptSection, of cardID: PromptResult.ID, to text: String) {
        guard let i = results.firstIndex(where: { $0.id == cardID }) else { return }
        if sectionEditBase[cardID] == nil {
            guard let current = results[i].currentOrganization else { return }
            results[i].commitManualEdit()
            sectionEditBase[cardID] = current
        }
        guard let base = sectionEditBase[cardID] else { return }
        let updated = base.replacing(section, with: text)
        guard updated.prompt != results[i].prompt else { return }
        results[i].prompt = updated.prompt
        results[i].cacheOrganization(updated)
    }

    /// Leaving a section field: records the edit as one timeline version.
    func commitSectionEdit(_ section: PromptSection, of cardID: PromptResult.ID) {
        sectionEditBase[cardID] = nil
        guard let i = results.firstIndex(where: { $0.id == cardID }), results[i].hasUncommittedEdit else { return }
        let organized = results[i].currentOrganization
        results[i].record(cause: "Edited \(section.title)")
        if let organized { results[i].cacheOrganization(organized) }
    }

    /// For small one-off requests (previews, drafts): first provider in the chain that doesn't decline.
    /// Researches a photographer or style online (one web-search call, through the provider chain) and
    /// returns the mod with its profile: technique and aesthetics only, plus the sources.
    func researchProfile(_ mod: QuickMod, settings: SettingsStore) async throws -> QuickMod {
        try await TaskSound.shared.track { try await researchProfileUntracked(mod, settings: settings) }
    }

    private func researchProfileUntracked(_ mod: QuickMod, settings: SettingsStore) async throws -> QuickMod {
        guard let profile = mod.profile else { return mod }
        let instructions = PromptBuilder.profileResearchInstructions(kind: profile.kind, name: profile.subject)
        var firstRefusal: ProviderError?
        for kind in settings.providerChain(startingWith: settings.activeProvider) {
            let provider = try settings.provider(for: kind)
            do {
                let result = try await CallContext.$label.withValue("Research \(profile.kind.title.lowercased())") {
                    try await provider.research(instructions: instructions, maxSearches: ProfileResearch.maxSearches)
                }
                guard let object = PromptResponseParser.jsonObject(in: result.text) else {
                    throw PromptResponseParser.unreadable(result.text)
                }
                let rules = StyleProfile.technicalOnly((object["rules"] as? String) ?? "")
                guard !rules.isEmpty else { throw ProviderError.emptyResponse(kind) }
                var updated = mod
                updated.rules = rules
                if let summary = (object["summary"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !summary.isEmpty {
                    updated.summary = summary
                }
                var seen = Set<String>()
                let sources = (PromptResponseParser.stringArray(object["sources"]) + result.sources)
                    .filter { $0.hasPrefix("http") && seen.insert($0).inserted }
                updated.profile?.sources = Array(sources.prefix(12))
                updated.profile?.researchedAt = .now
                let note = ((object["note"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                updated.profile?.note = note.isEmpty ? nil : note
                return updated
            } catch let refusal as ProviderError {
                guard case .refusal = refusal else { throw refusal }
                firstRefusal = firstRefusal ?? refusal
            }
        }
        throw firstRefusal ?? ProviderError.unreadableResponse
    }

    private func firstAnswer(
        settings: SettingsStore, startingWith primary: AIProviderKind? = nil, speed: ResponseSpeed? = nil,
        _ call: (VisionProvider) async throws -> String
    ) async throws -> String {
        let chain = settings.providerChain(startingWith: primary ?? settings.activeProvider)
        var firstRefusal: ProviderError?
        for kind in chain {
            let provider = try settings.provider(for: kind, speed: kind == primary ? speed : nil)
            lastAnswerSource = "\(provider.kind.displayName) (\(provider.model))"
            do {
                return try await call(provider)
            } catch let refusal as ProviderError {
                guard case .refusal = refusal else { throw refusal }
                firstRefusal = firstRefusal ?? refusal
            }
        }
        throw firstRefusal ?? ProviderError.unreadableResponse
    }

    /// The provider and model that gave (or refused) the last text answer, e.g. "Grok (grok-4.3)".
    @ObservationIgnored private(set) var lastAnswerSource: String?

    /// A mod or style draft the provider wouldn't write, naming who declined and their reason.
    struct DraftDeclined: LocalizedError {
        let source: String
        let reason: String?
        var errorDescription: String? { "\(source) declined to write this mod" }
        var recoverySuggestion: String? {
            [reason.map { "Its answer: “\($0)”" }, "Rephrase it, or try another provider or model."].compactMap { $0 }.joined(separator: " ")
        }
    }

    /// A refusal, restated so it names the provider and model that declined.
    private func naming(_ error: Error) -> Error {
        guard let error = error as? ProviderError else { return error }
        switch error {
        case .declinedWithReason(let reason): return DraftDeclined(source: lastAnswerSource ?? "The provider", reason: reason)
        case .refusal: return DraftDeclined(source: lastAnswerSource ?? "The provider", reason: nil)
        default: return error
        }
    }

    /// Runs a draft call and parses it; a refusal names the provider and model.
    private func draft<T>(
        _ settings: SettingsStore, label: String? = nil, instructions: String, parse: (String) throws -> T
    ) async throws -> T {
        let (start, speed) = draftStart(settings)
        do {
            let reply = try await CallContext.$label.withValue(label ?? "Mod draft") {
                try await firstAnswer(settings: settings, startingWith: start, speed: speed) {
                    try await $0.complete(instructions: instructions)
                }
            }
            return try parse(reply)
        } catch {
            throw naming(error)
        }
    }

    /// Mod drafts start with the provider chosen in Settings → Providers → "Create mods with".
    /// With Grok, "Fast drafts" uses its fastest, non-reasoning setting.
    private func draftStart(_ settings: SettingsStore) -> (AIProviderKind, ResponseSpeed?) {
        let start = settings.modDrafter
        let fast = UserDefaults.standard.object(forKey: "fastModDrafts") as? Bool ?? true
        return (start, start == .xAI && fast ? .fastest : nil)
    }

    private func names(_ kinds: [AIProviderKind]) -> String {
        ListFormatter.localizedString(byJoining: kinds.map(\.displayName))
    }

    /// Stops whatever is running.
    func cancelAnalysis() {
        task?.cancel()
        finishRun()
    }

    static func seconds(since start: ContinuousClock.Instant) -> Double {
        let d = start.duration(to: .now).components
        return Double(d.seconds) + Double(d.attoseconds) / 1e18
    }

    private func finishRun() {
        currentRun = nil
        task = nil
        job = nil
        workingWith = nil
        pendingTargetNames = []
        declinedDuringRun = []
    }

    // MARK: Multi-reference

    /// Adds reference images; pose and head crop are found on-device right away.
    func addReferences(_ sources: [ImageImporter.Source], forceDepth: Bool = false) {
        guard !sources.isEmpty else { return }
        isAddingReferences = true
        Task {
            defer { isAddingReferences = false }
            for source in sources {
                guard let loaded = try? await Task.detached(priority: .userInitiated, operation: {
                    switch source {
                    case .file(let url): try ImageProcessor.load(url: url)
                    case .data(let data, let name): try ImageProcessor.load(data: data, name: name)
                    }
                }).value else {
                    error = PresentedError(ImageLoadError.unreadable)
                    continue
                }
                var reference = ReferenceImage(sourceName: loaded.sourceName, pixelWidth: loaded.pixelWidth, pixelHeight: loaded.pixelHeight)
                if let cg = loaded.preview.cgImage(forProposedRect: nil, context: nil, hints: nil) {
                    let found = await ReferenceVision.analyze(cg)
                    found.apply(to: &reference)
                    // A depth map is tagged Depth right away, with limb depth read from it.
                    if let depth = DepthMap.read(cg), forceDepth || depth.looksLikeDepthMap {
                        reference.aspects = [ReferenceAspects.depth]
                        reference.forEachPerson { $0.headCrop = nil }
                        Self.applyDepth(depth, to: &reference)
                    }
                }
                referenceImages[reference.id] = loaded
                references.append(reference)
            }
        }
    }

    /// The main image's depth map as a Depth (pose) reference: double-click on the map under the image.
    /// Not added twice; Analyze isn't started.
    func useMainDepthMapAsPose() {
        guard let map = mainDepthMap, let png = ReferenceVision.pngData(map) else { return }
        let name = ((image?.sourceName ?? "Image") as NSString).deletingPathExtension + " depth"
        if references.contains(where: { $0.sourceName == name && $0.aspects.contains(ReferenceAspects.depth) }) {
            showToast(.init(message: "Already a pose reference", entryID: nil))
            return
        }
        addReferences([.data(png, name: name)], forceDepth: true)
        showToast(.init(message: "Added as a pose reference", entryID: nil))
    }

    func addReferencesFromDrop(_ providers: [NSItemProvider]) -> Bool {
        Task {
            var sources: [ImageImporter.Source] = []
            for provider in providers {
                if let source = await ImageImporter.source(from: [provider]) { sources.append(source) }
            }
            addReferences(sources)
        }
        return true
    }

    func pasteReference() {
        if let source = ImageImporter.clipboardSource() { addReferences([source]) }
        else { error = PresentedError(ImageLoadError.noImageFound) }
    }

    func removeReference(_ id: UUID) {
        references.removeAll { $0.id == id }
        referenceImages[id] = nil
        // Your main-image depth choice applies again once no Depth reference is left.
        if mainDepthMode != .off, mainDepthMap == nil, !hasDepthReference { makeMainDepthMap() }
    }

    func toggleAspect(_ aspect: String, on id: UUID) {
        guard let i = references.firstIndex(where: { $0.id == id }) else { return }
        if let a = references[i].aspects.firstIndex(of: aspect) { references[i].aspects.remove(at: a) }
        else {
            references[i].aspects.append(aspect)
            if aspect == ReferenceAspects.depth, references[i].depthNearIsBright == nil,
               let cg = referenceImages[id]?.preview.cgImage(forProposedRect: nil, context: nil, hints: nil),
               let depth = DepthMap.read(cg) {
                Self.applyDepth(depth, to: &references[i])
            }
        }
    }

    /// The Face tab's expression. Shaping one picks Expression on the reference, so it's sent.
    func setExpression(_ face: FaceExpression?, on id: UUID) {
        guard let i = references.firstIndex(where: { $0.id == id }) else { return }
        references[i].expression = face
        if face != nil, !references[i].aspects.contains(ReferenceAspects.expression) {
            references[i].aspects.append(ReferenceAspects.expression)
        }
    }

    /// "Shape an Expression…": a reference to shape a face on, from the main image when there is one (its photo isn't
    /// sent for that), otherwise a plain grey picture. Uses the one made earlier if it's still there.
    func expressionReference() async -> UUID? {
        let name = "Expression"
        if let old = references.first(where: { $0.sourceName == name }) { return old.id }
        let loaded: LoadedImage
        if let image {
            loaded = image
        } else {
            guard let context = CGContext(data: nil, width: 512, height: 512, bitsPerComponent: 8, bytesPerRow: 0,
                                          space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
            else { return nil }
            context.setFillColor(CGColor(gray: 0.6, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: 512, height: 512))
            guard let grey = context.makeImage(), let png = ReferenceVision.pngData(grey),
                  let made = try? ImageProcessor.load(data: png, name: name) else { return nil }
            loaded = made
        }
        var reference = ReferenceImage(sourceName: name, pixelWidth: loaded.pixelWidth, pixelHeight: loaded.pixelHeight)
        if image != nil, let cg = loaded.preview.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            let found = await ReferenceVision.analyze(cg)
            found.apply(to: &reference)
        }
        reference.expression = FaceExpression()
        reference.aspects = [ReferenceAspects.expression]
        referenceImages[reference.id] = loaded
        references.append(reference)
        return reference.id
    }

    /// Makes an on-device depth map of a reference and adds it as a Depth-tagged reference next to it.
    /// With `replace`, the photo reference is removed, so the photo never leaves this Mac.
    func makeDepthReference(from id: UUID, replace: Bool) {
        guard DepthModelStore.shared.isReady else { error = PresentedError(DepthEstimatorError.modelMissing); return }
        guard let original = references.first(where: { $0.id == id }), let loaded = referenceImages[id],
              let cg = loaded.preview.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }
        isAddingReferences = true
        Task {
            defer { isAddingReferences = false }
            do {
                let map = try await DepthEstimator.depthMap(for: cg, maxSide: 1536)
                guard let png = ReferenceVision.pngData(map) else { throw DepthEstimatorError.failed }
                let base = (original.sourceName as NSString?)?.deletingPathExtension ?? "Reference"
                let depthImage = try ImageProcessor.load(data: png, name: "\(base) depth.png",
                                                          originalSize: (original.pixelWidth, original.pixelHeight))
                var reference = ReferenceImage(sourceName: depthImage.sourceName, pixelWidth: original.pixelWidth,
                                               pixelHeight: original.pixelHeight)
                reference.aspects = [ReferenceAspects.depth]
                // Same framing as the photo, so the pose found on the photo lines up with the map.
                reference.pose = original.pose
                reference.perspective = original.perspective
                reference.people = original.people
                reference.activePerson = original.activePerson
                reference.frontPerson = original.frontPerson
                if let reading = DepthMap.read(map) { Self.applyDepth(reading, to: &reference) }
                reference.depthNearIsBright = true
                referenceImages[reference.id] = depthImage
                if let i = references.firstIndex(where: { $0.id == id }) {
                    references.insert(reference, at: i + 1)
                    if replace { removeReference(id) }
                } else {
                    references.append(reference)
                }
            } catch {
                self.error = PresentedError(error)
            }
        }
    }

    /// PNG of a reference image (used to export depth maps).
    func referencePNG(_ id: UUID) -> Data? {
        guard let loaded = referenceImages[id],
              let source = CGImageSourceCreateWithData(loaded.archive as CFData, nil),
              let cg = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
        return ReferenceVision.pngData(cg)
    }

    /// Stores which way round the depth map is and fills limb depth (toward/away) where you haven't set it.
    private static func applyDepth(_ depth: DepthMap.Reading, to reference: inout ReferenceImage) {
        reference.depthNearIsBright = depth.nearIsBright
        reference.forEachPerson { reference in
            guard let pose = reference.pose else { return }
            for (limb, value) in DepthMap.limbDepth(depth, pose: pose)
            where (reference.perspective.limbDepth[limb] ?? .neutral) == .neutral {
                reference.perspective.limbDepth[limb] = value
            }
        }
    }

    /// Aspects claimed by more than one reference: the later reference wins.
    var aspectConflicts: [(aspect: String, letters: [String])] {
        var owners: [String: [String]] = [:]
        for (index, ref) in references.enumerated() {
            // A depth map claims the pose, so it conflicts with another reference's Pose.
            let claimed = Set(ref.aspects.map { $0 == ReferenceAspects.depth ? "Pose" : $0 })
            for aspect in claimed { owners[aspect, default: []].append(ReferencePayload.letter(index)) }
        }
        return owners.filter { $0.value.count > 1 }.map { ($0.key, $0.value) }.sorted { $0.aspect < $1.aspect }
    }

    /// References with duplicate aspects removed (the later reference keeps it).
    private var effectiveReferences: [ReferenceImage] {
        var claimed = Set<String>()
        var result: [ReferenceImage] = []
        for ref in references.reversed() {
            var r = ref
            r.aspects = ref.aspects.filter { claimed.insert($0).inserted }
            result.insert(r, at: 0)
        }
        return result
    }

    /// What each reference will send, in order (used by the preview and the request).
    func referenceParts() -> [(reference: ReferenceImage, letter: String, parts: [ReferencePayload.Part])] {
        effectiveReferences.enumerated().compactMap { index, ref in
            guard let image = referenceImages[ref.id], !ref.aspects.isEmpty else { return nil }
            let letter = ReferencePayload.letter(index)
            return (ref, letter, ReferencePayload.parts(for: ref, archive: image.archive, letter: letter))
        }
    }

    /// The captioned images to send for the references, and what each one provides.
    private static func referencePayload(
        _ built: [(reference: ReferenceImage, letter: String, parts: [ReferencePayload.Part])]
    ) -> (images: [ImagePart], summaries: [PromptBuilder.ReferenceSummary]) {
        var images: [ImagePart] = []
        var summaries: [PromptBuilder.ReferenceSummary] = []
        for item in built {
            for part in item.parts {
                if let encoded = part.image { images.append(ImagePart(caption: part.title, image: encoded)) }
            }
            summaries.append(PromptBuilder.ReferenceSummary(
                letter: item.letter,
                aspects: item.reference.aspects.map {
                    $0 == ReferenceAspects.depth
                        ? "Pose (body pose, orientation in the frame, limb placement and camera angle, read from its depth map)"
                        // Words only: no face from a photo is used.
                        : $0 == ReferenceAspects.expression && item.reference.expressionIsWordsOnly
                        ? "Expression, gaze and head position (given in words)"
                        : $0
                },
                partTitles: item.parts.map(\.title), notes: item.parts.compactMap(\.note)
            ))
        }
        return (images, summaries)
    }

    /// The images and instructions for a reference analysis. `implicitDepth` adds the main image's own depth map
    /// as a Depth reference (Analyze with Depth Map on); without `includeMain` only the map is sent.
    func referenceRequest(
        targets enabled: [GeneratorTarget], settings: SettingsStore,
        built: [(reference: ReferenceImage, letter: String, parts: [ReferencePayload.Part])]? = nil,
        implicitDepth: CGImage? = nil, includeMain: Bool = true
    ) -> (images: [ImagePart], instructions: String)? {
        var built = built ?? referenceParts()
        if let map = implicitDepth, let png = ReferenceVision.pngData(map) {
            var reference = ReferenceImage(sourceName: "Depth map of the main image",
                                           pixelWidth: image?.pixelWidth ?? map.width, pixelHeight: image?.pixelHeight ?? map.height)
            reference.aspects = [ReferenceAspects.depth]
            reference.depthNearIsBright = true
            let letter = ReferencePayload.letter(built.count)
            built.append((reference, letter, ReferencePayload.parts(for: reference, archive: png, letter: letter)))
        }
        guard !built.isEmpty else { return nil }
        let main = includeMain ? image : nil
        var images: [ImagePart] = []
        if let main { images.append(ImagePart(caption: "Main image", image: main.encoded)) }
        let (referenceImages, summaries) = Self.referencePayload(built)
        images += referenceImages
        let instructions = PromptBuilder.referenceInstructions(
            targets: enabled, mainImage: main, references: summaries, tasteful: settings.tasteful,
            guidance: settings.guidanceWithRules, language: settings.analysisLanguage,
            frame: main == nil && implicitDepth != nil ? image : nil
        )
        return (images, instructions)
    }

    /// "Remove This Change": undoes one earlier version step inside each card's current prompt and keeps every
    /// later change. Exact word-level revert on this Mac when possible, otherwise one text call. Each card gets a
    /// new version, so nothing is lost. Returns how it went, for the chat note.
    @discardableResult
    func removeChanges(_ versionIDs: [UUID], targets: [GeneratorTarget], settings: SettingsStore,
                       resolution: String? = nil, provider override: AIProviderKind? = nil,
                       onDone: ((String) -> Void)? = nil) -> Bool {
        guard !isBusy else { return false }
        var remote: [(key: String, cardID: PromptResult.ID, item: PromptBuilder.ChangeToRemove, mods: [String])] = []
        var localCount = 0
        for versionID in versionIDs {
            guard let c = results.firstIndex(where: { $0.versions.contains { $0.id == versionID } }) else { continue }
            results[c].commitManualEdit()
            let card = results[c]
            guard let k = card.versions.firstIndex(where: { $0.id == versionID }), k > 0 else { continue }
            let before = card.versions[k - 1], after = card.versions[k]
            // Removing the step that put the character's face in also lets the face sentence go.
            if let lock = card.faceLock, after.prompt.contains(lock), !before.prompt.contains(lock) {
                results[c].faceLock = nil
                results[c].characterName = nil
                results[c].characterSeed = nil
            }
            let addedMods = Set(after.appliedMods).subtracting(before.appliedMods)
            let mods = card.appliedMods.filter { !addedMods.contains($0) }
            let cause = "Removed v\(k + 1): " + Self.shortened(after.cause, to: 50)
            let negativeChanged = (before.negativePrompt ?? "") != (after.negativePrompt ?? "")
            let prompt = WordDiff.revert(change: before.prompt, to: after.prompt, in: card.prompt)
            let negative: String?? = negativeChanged
                ? WordDiff.revert(change: before.negativePrompt ?? "", to: after.negativePrompt ?? "", in: card.negativePrompt ?? "").map { text -> String? in text.isEmpty ? nil : text }
                : .some(card.negativePrompt)
            if resolution == nil, let prompt, let negative {
                results[c].update(prompt: prompt, negativePrompt: negative, mods: mods,
                                  cause: cause + " (on this Mac)", provider: nil)
                localCount += 1
            } else {
                let key = String(remote.count + 1)
                remote.append((key, card.id, PromptBuilder.ChangeToRemove(
                    key: key, target: Self.target(for: card, in: targets), cause: after.cause,
                    before: before.prompt, after: after.prompt, current: card.prompt,
                    negativeBefore: before.negativePrompt, negativeAfter: after.negativePrompt,
                    negativeCurrent: card.negativePrompt), mods))
            }
        }
        guard !remote.isEmpty else {
            if localCount > 0 { onDone?("Removed on this Mac") }
            return localCount > 0
        }
        let instructions = PromptBuilder.removeChangeInstructions(remote.map(\.item), resolution: resolution, tasteful: settings.tasteful)
        let remaining = versionIDs
        lastAction = .custom { [weak self] in
            self?.removeChanges(remaining, targets: targets, settings: settings, resolution: resolution, provider: $0, onDone: onDone)
        }
        perform(.mod(name: "Remove Change", cardIDs: Set(remote.map(\.cardID))), override: override, settings: settings) { [weak self] provider, _ in
            let reply = try await CallContext.$label.withValue("Remove change") {
                try await provider.complete(instructions: instructions)
            }
            try Task.checkCancellation()
            guard let object = PromptResponseParser.jsonObject(in: reply) else { throw PromptResponseParser.unreadable(reply) }
            guard let self else { return }
            if resolution == nil, let note = (object["conflict"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !note.isEmpty {
                let ids = remote.compactMap { entry in
                    self.results.first { $0.id == entry.cardID }?.versions.first { v in remaining.contains(v.id) }?.id
                }
                self.pendingModQuestion = ModQuestion(
                    modID: nil, modName: "Remove Change", question: note,
                    options: PromptResponseParser.stringArray(object["options"]), allowsCustom: true, lastChoice: nil
                ) { [weak self] answer in
                    self?.removeChanges(ids, targets: targets, settings: settings, resolution: answer ?? "", onDone: onDone)
                }
                return
            }
            let entries = (object["prompts"] as? [[String: Any]]) ?? []
            var updates: [(PromptResult.ID, String, String?, [String], String)] = []
            for entry in entries {
                let key = (entry["key"] as? String) ?? (entry["key"] as? Int).map(String.init) ?? ""
                guard let item = remote.first(where: { $0.key == key }),
                      let prompt = (entry["prompt"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !prompt.isEmpty
                else { continue }
                updates.append((item.cardID, prompt, entry["negative_prompt"] as? String, item.mods, item.item.cause))
            }
            guard !updates.isEmpty else { throw PromptResponseParser.unreadable(reply) }
            try ContentGuard.check(updates.map(\.1))
            for (id, prompt, negative, mods, removedCause) in updates {
                guard let i = self.results.firstIndex(where: { $0.id == id }) else { continue }
                let old = self.results[i]
                let k = old.versions.firstIndex { remaining.contains($0.id) }.map { $0 + 1 } ?? 0
                self.results[i].update(prompt: prompt, negativePrompt: negative.flatMap { $0.isEmpty ? nil : $0 } ?? old.negativePrompt,
                                       mods: mods, cause: "Removed v\(k): " + Self.shortened(removedCause, to: 50) + " (with AI)",
                                       provider: provider.kind)
            }
            onDone?(localCount > 0 ? "Removed (on this Mac and with AI)" : "Removed with AI")
        }
        return true
    }

    /// Removes one chat reply's prompt changes and keeps everything after them.
    func removeChat(_ messageID: ChatMessage.ID, targets: [GeneratorTarget], settings: SettingsStore) {
        guard let m = chat.firstIndex(where: { $0.id == messageID }), !chat[m].undone else { return }
        removeChanges(chat[m].changedVersionIDs, targets: targets, settings: settings) { [weak self] note in
            guard let self, let m = self.chat.firstIndex(where: { $0.id == messageID }) else { return }
            self.chat[m].undone = true
            self.chat[m].removedNote = note
        }
    }

    /// "Apply References": the current prompts of these cards get only what the tagged references provide
    /// (the main image isn't sent again; the prompt already describes it). Each card gets a new version.
    func applyReferences(to cardIDs: [PromptResult.ID], targets: [GeneratorTarget], settings: SettingsStore,
                         resolution: String? = nil, provider override: AIProviderKind? = nil) {
        guard !isBusy else { return }
        let built = referenceParts()
        guard !built.isEmpty else {
            error = PresentedError(title: "Pick what each reference contributes", suggestion: "Tap chips like Pose, Hair or Wardrobe on a reference.")
            return
        }
        for id in cardIDs { if let i = results.firstIndex(where: { $0.id == id }) { results[i].commitManualEdit() } }
        let cards = cardIDs.compactMap { id in results.first { $0.id == id } }
        guard !cards.isEmpty else { return }
        let (images, summaries) = Self.referencePayload(built)
        let keyed = cards.enumerated().map { index, card in
            (key: String(index + 1), id: card.id, edit: PromptBuilder.CardToEdit(
                key: String(index + 1), target: Self.target(for: card, in: targets),
                prompt: card.prompt, negative: card.negativePrompt))
        }
        let instructions = PromptBuilder.applyReferencesInstructions(
            cards: keyed.map(\.edit), references: summaries, tasteful: settings.tasteful, resolution: resolution
        )
        lastAction = .custom { [weak self] in
            self?.applyReferences(to: cardIDs, targets: targets, settings: settings, resolution: resolution, provider: $0)
        }
        let letters = built.map { "\($0.letter): \($0.reference.aspects.joined(separator: ", "))" }.joined(separator: "; ")
        let cause = "Applied references (" + Self.shortened(letters, to: 60) + ")"
        perform(.mod(name: "Apply References", cardIDs: Set(cardIDs)), override: override, settings: settings) { [weak self] provider, _ in
            let reply = try await CallContext.$label.withValue("Apply references") {
                try await provider.analyze(images: images, instructions: instructions)
            }
            try Task.checkCancellation()
            guard let object = PromptResponseParser.jsonObject(in: reply) else { throw PromptResponseParser.unreadable(reply) }
            guard let self else { return }
            if resolution == nil, let note = (object["conflict"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !note.isEmpty {
                self.pendingModQuestion = ModQuestion(
                    modID: nil, modName: "Apply References", question: note,
                    options: PromptResponseParser.stringArray(object["options"]), allowsCustom: true, lastChoice: nil
                ) { [weak self] answer in
                    self?.applyReferences(to: cardIDs, targets: targets, settings: settings, resolution: answer ?? "")
                }
                return
            }
            let entries = (object["prompts"] as? [[String: Any]]) ?? []
            var updates: [(PromptResult.ID, String, String?)] = []
            for entry in entries {
                let key = (entry["key"] as? String) ?? (entry["key"] as? Int).map(String.init) ?? ""
                guard let card = keyed.first(where: { $0.key == key }),
                      let prompt = (entry["prompt"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !prompt.isEmpty
                else { continue }
                updates.append((card.id, prompt, entry["negative_prompt"] as? String))
            }
            guard !updates.isEmpty else { throw PromptResponseParser.unreadable(reply) }
            try ContentGuard.check(updates.map(\.1))
            for (id, prompt, negative) in updates {
                guard let i = self.results.firstIndex(where: { $0.id == id }) else { continue }
                let old = self.results[i]
                let newNegative = negative.flatMap { $0.isEmpty ? nil : $0 } ?? old.negativePrompt
                self.results[i].update(prompt: prompt, negativePrompt: newNegative, mods: old.appliedMods,
                                       cause: cause, provider: provider.kind)
            }
        }
    }

    /// One request: optional main image + only the needed parts of each reference.
    func analyzeWithReferences(targets: [GeneratorTarget], settings: SettingsStore, provider override: AIProviderKind? = nil) {
        guard !isBusy else { return }
        // Image targets only: video prompts are made in the Video tab.
        let enabled = targets.filter { $0.isEnabled && !$0.isVideo }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        guard !enabled.isEmpty else {
            error = PresentedError(title: "Choose at least one target", suggestion: "Pick the image generators you want prompts for.")
            return
        }
        let built = referenceParts()
        guard !built.isEmpty else {
            error = PresentedError(title: "Pick what each reference contributes", suggestion: "Tap chips like Pose, Hair or Wardrobe on a reference.")
            return
        }
        guard let request = referenceRequest(targets: enabled, settings: settings, built: built) else { return }
        let images = request.images, instructions = request.instructions
        lastAction = .custom { [weak self] in self?.analyzeWithReferences(targets: targets, settings: settings, provider: $0) }
        entryTargetNames = enabled.map(\.name)
        entryTasteful = settings.tasteful

        perform(.analysis, override: override, settings: settings) { [weak self] provider, declined in
            let reply = try await provider.analyze(images: images, instructions: instructions)
            try Task.checkCancellation()
            let parsed = try PromptResponseParser.parse(reply, targets: enabled)
            guard let self else { return }
            self.mergeAnalysis(parsed, provider: provider.kind, declined: declined,
                               firstCause: "Analysis with references", againCause: "Analyze Again")
        }
        if isAnalyzing { pendingTargetNames = enabled.map(\.name) }
    }

    /// "Auto (3D)": pre-fills perspective with Vision's 3D body pose. Returns false when depth couldn't be estimated.
    func autoPerspective(for id: UUID) async -> Bool {
        guard let i = references.firstIndex(where: { $0.id == id }), let image = referenceImages[id],
              let cg = image.preview.cgImage(forProposedRect: nil, context: nil, hints: nil)
        else { return false }
        let person = references[i].activePersonID
        let pose2D = references[i].pose
        var estimate: PosePerspective?
        if references[i].hasSeveralPeople, let pose = pose2D, let box = pose.box {
            // The 3D reading takes one person, so show it only the one being edited. Some cuts give it nothing: try a few
            // margins, the tight ones first, so the others stay out of the picture.
            for margin in [0.15, 0.3, 0, 0.5] where estimate == nil {
                let area = box.insetBy(dx: -box.width * margin, dy: -box.height * margin).intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
                guard area.width > 0.01, area.height > 0.01, let cut = ReferencePayload.crop(cg, area, maxSide: 2048) else { continue }
                var inside = pose
                inside.joints = pose.joints.mapValues { CGPoint(x: ($0.x - area.minX) / area.width, y: ($0.y - area.minY) / area.height) }
                estimate = await ReferenceVision.estimatePerspective(cut, pose2D: inside)
            }
        } else {
            estimate = await ReferenceVision.estimatePerspective(cg, pose2D: pose2D)
        }
        guard let estimate,
              let j = references.firstIndex(where: { $0.id == id }), references[j].activePersonID == person
        else { return false }
        references[j].perspective = estimate
        return true
    }

    /// "Find Everyone": looks again and adds the people who don't have a figure yet. Returns how many were added.
    func findMorePeople(for id: UUID) async -> Int {
        guard let image = referenceImages[id], let cg = image.preview.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return 0 }
        let found = await ReferenceVision.analyze(cg)
        guard let i = references.firstIndex(where: { $0.id == id }) else { return 0 }
        let aspect = references[i].aspectRatio
        // A figure the user has moved is still the person it was found on.
        let known = references[i].allPeople.compactMap { person in
            person.pose.map { PoseData(joints: $0.original ?? $0.joints, description: "") }
        }
        let new = found.people.filter { person in
            person.pose.map { pose in !known.contains { $0.isSameBody(as: pose, aspect: aspect) } } ?? false
        }
        let before = references[i].allPeople.count
        if !new.isEmpty { references[i].addPeople(new) }
        return references[i].allPeople.count - before
    }

    /// Exports a reference's pose as an OpenPose-style PNG (for ControlNet).
    func posePNG(for id: UUID) -> Data? {
        guard let ref = references.first(where: { $0.id == id }) else { return nil }
        // Plain OpenPose colours and no letters: that's what ControlNet reads.
        let front = ref.includedPeople.filter { $0.person.id == ref.frontPerson }
        let figures = (ref.includedPeople.filter { $0.person.id != ref.frontPerson } + front)
            .compactMap { item in item.person.pose.map { (pose: $0, person: Int?.none, letter: String?.none) } }
        guard !figures.isEmpty, let figure = ReferenceVision.stickFigures(figures, width: ref.pixelWidth, height: ref.pixelHeight)
        else { return nil }
        return ReferenceVision.pngData(figure)
    }

    // MARK: Character card

    /// "Character Card" under the image: analyzes first if needed, then shows the card tab.
    func openCharacterCard(targets: [GeneratorTarget], settings: SettingsStore) {
        workspaceTab = .card
        if card.creator.isEmpty, !settings.cardCreator.isEmpty { card.creator = settings.cardCreator }
        if results.isEmpty, image != nil, !isBusy { analyze(targets: targets, settings: settings) }
    }

    /// The richest prompt, used as a detailed description of the image.
    var appearanceText: String? {
        results.max { $0.prompt.count < $1.prompt.count }?.prompt
    }

    /// Ticks the library traits that clearly apply to the image.
    func scanTraits(library: [String], settings: SettingsStore, provider override: AIProviderKind? = nil) {
        lastAction = .custom { [weak self] in self?.scanTraits(library: library, settings: settings, provider: $0) }
        guard let image, !library.isEmpty else { return }
        let instructions = PromptBuilder.cardTraitScanInstructions(traits: library, guidance: settings.cardPrompt(.scan))
        perform(.card("Scanning the image for traits…"), override: override, settings: settings) { [weak self] provider, _ in
            let reply = try await provider.analyze(image: image.encoded, instructions: instructions)
            try Task.checkCancellation()
            guard let self, let object = PromptResponseParser.jsonObject(in: reply) else { throw ProviderError.unreadableResponse }
            try PromptResponseParser.checkCardRefusal(object)
            let found = PromptResponseParser.stringArray(object["traits"]).compactMap { name in
                library.first { $0.caseInsensitiveCompare(name) == .orderedSame }
            }
            var included = self.card.includedTraits
            for trait in found where !included.contains(trait) { included.append(trait) }
            self.card.includedTraits = included
        }
    }

    /// Adds specific, consistent visual traits suggested from the image.
    func extractCustomTraits(settings: SettingsStore, provider override: AIProviderKind? = nil) {
        lastAction = .custom { [weak self] in self?.extractCustomTraits(settings: settings, provider: $0) }
        guard let image else { return }
        let instructions = PromptBuilder.cardTraitExtractInstructions(existing: card.customTraits, guidance: settings.cardPrompt(.extract))
        perform(.card("Extracting traits from the image…"), override: override, settings: settings) { [weak self] provider, _ in
            let reply = try await provider.analyze(image: image.encoded, instructions: instructions)
            try Task.checkCancellation()
            guard let self, let object = PromptResponseParser.jsonObject(in: reply) else { throw ProviderError.unreadableResponse }
            try PromptResponseParser.checkCardRefusal(object)
            var traits = self.card.customTraits
            for trait in PromptResponseParser.stringArray(object["traits"])
            where !traits.contains(where: { $0.caseInsensitiveCompare(trait) == .orderedSame }) {
                traits.append(trait)
            }
            self.card.customTraits = traits
        }
    }

    /// Generates 3 options for every field, plus tags and example dialogue.
    func generateCard(settings: SettingsStore, provider override: AIProviderKind? = nil) {
        lastAction = .custom { [weak self] in self?.generateCard(settings: settings, provider: $0) }
        guard let image else { return }
        if card.creator.isEmpty, !settings.cardCreator.isEmpty { card.creator = settings.cardCreator }
        let instructions = PromptBuilder.cardGenerateInstructions(
            card: card, appearance: appearanceText, guidance: settings.cardPrompt(.generate),
            language: settings.cardLanguage, translateTags: settings.translateTags
        )
        perform(.card("Writing your character…"), override: override, settings: settings) { [weak self] provider, _ in
            let reply = try await provider.analyze(image: image.encoded, instructions: instructions)
            try Task.checkCancellation()
            guard let self, let object = PromptResponseParser.jsonObject(in: reply) else { throw ProviderError.unreadableResponse }
            try PromptResponseParser.checkCardRefusal(object)
            var updated = self.card
            var any = false
            for field in CardField.allCases {
                let options = Array(PromptResponseParser.stringArray(object[field.jsonKey]).prefix(3))
                if !options.isEmpty { updated.setOptions(options, for: field); any = true }
            }
            guard any else { throw ProviderError.unreadableResponse }
            let tags = PromptResponseParser.stringArray(object["tags"])
            if !tags.isEmpty { updated.tags = tags }
            if let dialogue = object["example_dialogue"] as? String, !dialogue.isEmpty { updated.exampleDialogue = dialogue }
            self.card = updated
        }
    }

    /// Three fresh options for one field.
    func regenerate(_ field: CardField, settings: SettingsStore, provider override: AIProviderKind? = nil) {
        lastAction = .custom { [weak self] in self?.regenerate(field, settings: settings, provider: $0) }
        guard let image else { return }
        let instructions = PromptBuilder.cardRegenerateInstructions(
            field: field, card: card, appearance: appearanceText, guidance: settings.cardPrompt(.regenerate),
            language: settings.cardLanguage
        )
        perform(.card("Rewriting \(field.title.lowercased())…"), override: override, settings: settings) { [weak self] provider, _ in
            let reply = try await provider.analyze(image: image.encoded, instructions: instructions)
            try Task.checkCancellation()
            guard let self, let object = PromptResponseParser.jsonObject(in: reply) else { throw ProviderError.unreadableResponse }
            try PromptResponseParser.checkCardRefusal(object)
            let options = Array(PromptResponseParser.stringArray(object["options"] ?? object[field.jsonKey]).prefix(3))
            guard !options.isEmpty else { throw ProviderError.unreadableResponse }
            self.card.setOptions(options, for: field)
        }
    }

    /// Translates the whole card (or one field) into `language` in one call. Undo restores the previous text.
    func translateCard(to language: String, field: CardField? = nil, settings: SettingsStore, provider override: AIProviderKind? = nil) {
        lastAction = .custom { [weak self] in self?.translateCard(to: language, field: field, settings: settings, provider: $0) }
        var fields: [String: Any] = [:]
        let chosen = field.map { [$0] } ?? CardField.allCases
        for f in chosen where !card.text(f).isEmpty { fields[f.rawValue] = card.text(f) }
        if field == nil {
            if !card.exampleDialogue.isEmpty { fields["example_dialogue"] = card.exampleDialogue }
            if settings.translateTags, !card.tags.isEmpty { fields["tags"] = card.tags }
        }
        guard !fields.isEmpty else { return }
        let instructions = PromptBuilder.translateCardInstructions(fields: fields, language: language)
        perform(.card("Translating to \(language)…"), override: override, settings: settings) { [weak self] provider, _ in
            let reply = try await provider.complete(instructions: instructions)
            try Task.checkCancellation()
            guard let self, let object = PromptResponseParser.jsonObject(in: reply) else { throw ProviderError.unreadableResponse }
            let before = self.card
            var updated = self.card
            var changed = false
            for f in chosen {
                if let text = (object[f.rawValue] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty {
                    updated[f].text = text
                    updated[f].selected = nil
                    changed = true
                }
            }
            if let dialogue = object["example_dialogue"] as? String, !dialogue.isEmpty { updated.exampleDialogue = dialogue; changed = true }
            let tags = PromptResponseParser.stringArray(object["tags"])
            if !tags.isEmpty { updated.tags = tags }
            guard changed else { throw ProviderError.unreadableResponse }
            self.cardBeforeTranslation = before
            self.card = updated
        }
    }

    func undoCardTranslation() {
        guard let before = cardBeforeTranslation else { return }
        card = before
        cardBeforeTranslation = nil
    }

    // MARK: Translating prompts

    /// Translates prompts (all, or the given cards) as new timeline versions ("Translated to Svenska").
    func translatePrompts(
        _ cardIDs: Set<PromptResult.ID>? = nil, to language: String, targets: [GeneratorTarget], settings: SettingsStore,
        provider override: AIProviderKind? = nil
    ) {
        guard !isBusy else { return }
        for i in results.indices { results[i].commitManualEdit() }
        let cards = results.filter { cardIDs?.contains($0.id) ?? true }
        guard !cards.isEmpty else { return }
        lastAction = .custom { [weak self] in self?.translatePrompts(cardIDs, to: language, targets: targets, settings: settings, provider: $0) }
        let pairs = cards.map { (result: $0, target: Self.target(for: $0, in: targets)) }
        let instructions = PromptBuilder.translatePromptsInstructions(prompts: pairs, language: language)
        let ids = Set(cards.map(\.id))
        perform(.mod(name: "Translation to \(language)", cardIDs: ids), override: override, settings: settings) { [weak self] provider, _ in
            let reply = try await provider.complete(instructions: instructions)
            try Task.checkCancellation()
            let parsed = try PromptResponseParser.parse(reply, targets: pairs.map(\.target))
            guard let self else { return }
            for new in parsed {
                guard let i = self.results.firstIndex(where: { ids.contains($0.id) && $0.targetName == new.targetName }) else { continue }
                let old = self.results[i]
                self.results[i].update(
                    prompt: new.prompt, negativePrompt: new.negativePrompt ?? old.negativePrompt,
                    mods: old.appliedMods, cause: "Translated to \(language)", provider: provider.kind
                )
            }
        }
    }

    /// PNG bytes of the card (image + embedded Character Card V2 JSON).
    func cardPNG() throws -> Data {
        guard let image else { throw CharacterCardPNG.CardError.encodeFailed }
        return try CharacterCardPNG.makePNG(imageData: image.archive, card: card.v2JSON(), cropToPortrait: card.cropToPortrait)
    }

    // MARK: Starting from text

    /// "Use as-is": one "Original" card with the text exactly as typed. No AI call.
    func startFromText(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isBusy else { return }
        beginTextSession(trimmed)
        currentEntryID = UUID()
        entryCreatedAt = Date()
        var card = PromptResult(targetName: "Original", prompt: trimmed)
        card.record(cause: "Text input")
        results = [card]
    }

    /// "Adapt to targets": one text-only call that writes the text for each checked target.
    func adaptText(
        _ text: String, expand: Bool, targets: [GeneratorTarget], settings: SettingsStore,
        provider override: AIProviderKind? = nil
    ) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isBusy else { return }
        // Image targets only: video prompts are made in the Video tab.
        let enabled = targets.filter { $0.isEnabled && !$0.isVideo }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        guard !enabled.isEmpty else {
            error = PresentedError(title: "Choose at least one target", suggestion: "Pick the image generators you want prompts for.")
            return
        }
        // A new text replaces the session; adapting the same text again keeps the cards and adds versions.
        if sourceText != trimmed || image != nil { beginTextSession(trimmed) }
        // Tagged references go along in the same call: they decide their aspects, the text everything else.
        let (images, summaries) = Self.referencePayload(referenceParts())
        let withReferences = !summaries.isEmpty
        let instructions = PromptBuilder.textAdaptInstructions(
            text: trimmed, targets: enabled, expand: expand, tasteful: settings.tasteful, references: summaries
        )
        lastAction = .adapt(trimmed, expand, targets)
        entryTargetNames = enabled.map(\.name)
        entryTasteful = settings.tasteful

        perform(.analysis, override: override, settings: settings) { [weak self] provider, declined in
            let reply = images.isEmpty
                ? try await provider.complete(instructions: instructions)
                : try await provider.analyze(images: images, instructions: instructions)
            try Task.checkCancellation()
            let parsed = try PromptResponseParser.parse(reply, targets: enabled)
            guard let self else { return }
            // Keep a hand-made "Original" card alongside the adapted ones.
            let original = self.results.first { $0.targetName == "Original" }
            self.mergeAnalysis(
                parsed, provider: provider.kind, declined: declined,
                firstCause: (expand ? "Expanded from text" : "Adapted from text") + (withReferences ? " with references" : ""),
                againCause: withReferences ? "Adapt Again with references" : "Adapt Again"
            )
            if let original, !self.results.contains(where: { $0.id == original.id }) {
                self.results.insert(original, at: 0)
            }
        }
        if isAnalyzing { pendingTargetNames = enabled.map(\.name) }
    }

    private func beginTextSession(_ text: String) {
        // References added on the start page belong to this text; an earlier session's don't.
        let kept = isComposingText ? (references, referenceImages) : ([], [:])
        cancelAnalysis()
        flushSave()
        currentEntryID = nil
        image = nil
        resetResults()
        referenceImages = kept.1
        references = kept.0
        sourceText = text
        error = nil
    }

    // MARK: History

    private func scheduleSave() {
        guard !isRestoring, currentEntryID != nil else { return }
        saveTask?.cancel()
        saveTask = Task {
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled else { return }
            saveNow()
        }
    }

    /// Writes any pending change right away (before switching images).
    private func flushSave() {
        guard saveTask != nil else { return }
        saveTask?.cancel()
        saveTask = nil
        saveNow()
    }

    private func saveNow() {
        saveTask = nil
        guard let id = currentEntryID, hasWork, !results.isEmpty || !card.isEmpty else { return }
        var entry = history.entry(id) ?? HistoryEntry(
            id: id, createdAt: entryCreatedAt, pixelWidth: image?.pixelWidth ?? 0, pixelHeight: image?.pixelHeight ?? 0
        )
        entry.updatedAt = Date()
        entry.sourceName = image?.sourceName
        entry.sourceText = sourceText
        entry.provider = resultProvider
        entry.declined = resultDeclined
        if !entryTargetNames.isEmpty { entry.targetNames = entryTargetNames }
        entry.tasteful = entryTasteful
        entry.results = results
        entry.chat = chat.isEmpty ? nil : chat
        entry.card = card.isEmpty ? nil : card
        entry.references = references.isEmpty ? nil : references
        history.save(entry, image: image)
        history.saveReferences(referenceImages, for: entry)
        UserDefaults.standard.set(id.uuidString, forKey: Self.lastEntryKey)
    }

    /// Reopens a saved analysis: image, cards, mod tags and timelines.
    func open(_ id: UUID) async {
        guard id != currentEntryID, let entry = history.entry(id) else { return }
        cancelAnalysis()
        flushSave()
        isLoadingImage = true
        defer { isLoadingImage = false }
        do {
            let loaded: LoadedImage? = !history.hasImage(entry.id) && (entry.isTextEntry || entry.references != nil)
                ? nil : try await history.loadImage(for: entry)
            let refImages = await history.loadReferenceImages(for: entry)
            isRestoring = true
            defer { isRestoring = false }
            image = loaded
            sourceText = entry.sourceText
            currentEntryID = entry.id
            entryCreatedAt = entry.createdAt
            entryTargetNames = entry.targetNames
            entryTasteful = entry.tasteful
            results = entry.results
            chat = entry.chat ?? []
            card = entry.card ?? CharacterCard()
            cardBeforeTranslation = nil
            referenceImages = refImages
            references = (entry.references ?? []).filter { refImages[$0.id] != nil }
            workspaceTab = .analysis
            resultProvider = entry.provider
            resultDeclined = entry.declined
            error = nil
            timelineCardID = nil
            UserDefaults.standard.set(id.uuidString, forKey: Self.lastEntryKey)
        } catch {
            self.error = PresentedError(
                title: "Couldn't open this analysis",
                suggestion: "Its saved image may have been removed. You can delete the entry from History."
            )
        }
    }

    /// Restores the entry that was open when the app last quit.
    func restoreLastEntry() async {
        guard image == nil,
              let raw = UserDefaults.standard.string(forKey: Self.lastEntryKey),
              let id = UUID(uuidString: raw), history.entry(id) != nil
        else { return }
        await open(id)
    }

    /// Opens an entry's image as a fresh, unsaved analysis.
    func startNew(from id: UUID) async {
        guard let entry = history.entry(id) else { return }
        cancelAnalysis()
        flushSave()
        do {
            let loaded = try await history.loadImage(for: entry)
            isRestoring = true
            defer { isRestoring = false }
            currentEntryID = nil
            image = loaded
            resetResults()
            error = nil
        } catch {
            self.error = PresentedError(ImageLoadError.unreadable)
        }
    }

    func deleteEntries(_ ids: Set<UUID>) {
        if let current = currentEntryID, ids.contains(current) {
            cancelAnalysis()
            saveTask?.cancel()
            saveTask = nil
            currentEntryID = nil
            UserDefaults.standard.removeObject(forKey: Self.lastEntryKey)
            image = nil
            resetResults()
        }
        history.delete(ids)
    }

    func deleteAllHistory() {
        deleteEntries(Set(history.entries.map(\.id)))
    }

    // MARK: Timeline

    func showTimeline(for cardID: PromptResult.ID?) {
        timelineCardID = cardID
        inspectorMode = .timeline
        isTimelineShown = true
    }

    func showChat() {
        inspectorMode = .chat
        isTimelineShown = true
    }

    // MARK: Assistant chat

    /// Sends a chat request. `scope` nil means every card; `provider` overrides the chat provider for this message.
    func sendChat(
        _ text: String, scope: Set<PromptResult.ID>?, targets: [GeneratorTarget], settings: SettingsStore,
        tools: ChatTools? = nil, provider override: AIProviderKind? = nil, isRetry: Bool = false
    ) {
        let request = text.trimmingCharacters(in: .whitespacesAndNewlines)
        // With tools, chat also works without prompts (managing mods, targets, characters…).
        guard !request.isEmpty, !isBusy, !results.isEmpty || tools != nil else { return }
        if tools != nil { chatTools = tools }
        let tools = tools ?? chatTools
        for i in results.indices { results[i].commitManualEdit() }
        let cards = results.filter { scope?.contains($0.id) ?? true }
        guard !cards.isEmpty || tools != nil else { return }
        let pairs = cards.map { (result: $0, target: Self.target(for: $0, in: targets)) }
        let history = isRetry ? Array(chat.dropLast()) : chat
        if !isRetry { chat.append(ChatMessage(role: .user, text: request)) }
        lastAction = .chat(request, scope, targets)

        let name = settings.displayAssistantName
        let seesImage = settings.chatSeesImage && image != nil
        let instructions = PromptBuilder.chatInstructions(
            assistantName: name, prompts: pairs, history: history, request: request,
            seesImage: seesImage, tasteful: settings.tasteful, hasTools: tools != nil,
            language: settings.analysisLanguage
        )
        let encoded = image?.encoded
        let ids = Set(cards.map(\.id))
        let cause = "\(name): " + Self.shortened(request, to: 40)

        perform(.chat, override: override ?? settings.chatProvider, settings: settings) { [weak self] provider, _ in
            let images = seesImage ? encoded.map { [ImagePart(caption: nil, image: $0)] } ?? [] : []
            // Proposals from this attempt only (a provider that declines midway leaves none behind).
            let box = ProposalBox()
            let handler: ToolHandler? = tools.map { tools in
                { @Sendable call in await MainActor.run { tools.run(call, proposals: &box.items) } }
            }
            let reply = try await provider.send(
                instructions: instructions, images: images, tools: tools == nil ? [] : ChatTools.specs, handler: handler
            )
            try Task.checkCancellation()
            guard let self else { return }
            let parsed = PromptResponseParser.parseChat(reply, targets: pairs.map(\.target))

            var message = ChatMessage(role: .assistant, text: parsed.reply, provider: provider.kind)
            message.proposals = box.items
            for change in parsed.changes {
                guard let i = self.results.firstIndex(where: { ids.contains($0.id) && $0.targetName == change.targetName })
                else { continue }
                let old = self.results[i]
                guard old.prompt != change.prompt || (old.negativePrompt ?? "") != (change.negativePrompt ?? old.negativePrompt ?? "")
                else { continue }
                self.results[i].update(
                    prompt: change.prompt,
                    negativePrompt: change.negativePrompt ?? old.negativePrompt,
                    mods: old.appliedMods,
                    cause: cause,
                    provider: provider.kind
                )
                if let version = self.results[i].versions.last { message.changedVersionIDs.append(version.id) }
                message.changedCardIDs.append(old.id)
            }
            if !message.changedCardIDs.isEmpty { message.request = request }
            self.chat.append(message)
        }
    }

    /// Reverts the prompts a chat reply changed (as new "Revert" versions, so nothing is lost).
    func undoChat(_ messageID: ChatMessage.ID) {
        guard let m = chat.firstIndex(where: { $0.id == messageID }), !chat[m].undone else { return }
        for versionID in chat[m].changedVersionIDs {
            guard let c = results.firstIndex(where: { $0.versions.contains { $0.id == versionID } }),
                  let v = results[c].versions.firstIndex(where: { $0.id == versionID }), v > 0
            else { continue }
            results[c].restore(versionAt: v - 1)
        }
        chat[m].undone = true
    }

    // MARK: Chat proposals (tools)

    /// Applies a proposal the user confirmed; one undoable step in the change log.
    func applyProposal(_ proposalID: ChatProposal.ID, in messageID: ChatMessage.ID, tools: ChatTools, undoManager: UndoManager?, assistantName: String) {
        guard let m = chat.firstIndex(where: { $0.id == messageID }),
              let p = chat[m].proposals.firstIndex(where: { $0.id == proposalID }),
              chat[m].proposals[p].state == .pending
        else { return }
        let action = chat[m].proposals[p].action
        do {
            let steps = try tools.apply(action)
            let messageID = messageID
            let changeID = ChangeLog.shared.record(
                source: assistantName, summary: action.title, undoManager: undoManager,
                undo: { [weak self] in steps.undo(); self?.setProposalState(.undone, proposalID, in: messageID) },
                redo: { [weak self] in steps.redo(); self?.setProposalState(.applied, proposalID, in: messageID) }
            )
            chat[m].proposals[p].state = .applied
            chat[m].proposals[p].changeID = changeID
        } catch {
            chat[m].proposals[p].state = .failed
            chat[m].proposals[p].problem = error.localizedDescription
        }
    }

    func cancelProposal(_ proposalID: ChatProposal.ID, in messageID: ChatMessage.ID) {
        setProposalState(.cancelled, proposalID, in: messageID, onlyIf: .pending)
    }

    private func setProposalState(_ state: ChatProposal.State, _ proposalID: ChatProposal.ID, in messageID: ChatMessage.ID, onlyIf: ChatProposal.State? = nil) {
        guard let m = chat.firstIndex(where: { $0.id == messageID }),
              let p = chat[m].proposals.firstIndex(where: { $0.id == proposalID }),
              onlyIf.map({ chat[m].proposals[p].state == $0 }) ?? true
        else { return }
        chat[m].proposals[p].state = state
    }

    func clearChat() {
        chat = []
    }

    static func shortened(_ text: String, to length: Int) -> String {
        let flat = text.replacingOccurrences(of: "\n", with: " ")
        return flat.count <= length ? flat : String(flat.prefix(length - 1)) + "…"
    }

    /// Reverts a card to an earlier version, as a new step in its timeline.
    func revert(cardID: PromptResult.ID, toVersion index: Int) {
        guard let i = results.firstIndex(where: { $0.id == cardID }) else { return }
        results[i].restore(versionAt: index)
    }
}

/// Collects the proposals of one chat request while its tool calls run.
@MainActor
final class ProposalBox {
    var items: [ChatProposal] = []
}
