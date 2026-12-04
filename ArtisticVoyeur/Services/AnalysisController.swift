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

/// State for the main window: the current image, the analysis in flight, and its results.
@MainActor
@Observable
final class AnalysisController {
    private(set) var image: LoadedImage?
    var results: [PromptResult] = []
    var error: PresentedError?
    private(set) var isLoadingImage = false
    private(set) var analyzingWith: AIProviderKind?
    /// Placeholder names shown while waiting.
    private(set) var pendingTargetNames: [String] = []
    /// Providers that declined during the run in progress (shown while falling back).
    private(set) var declinedDuringRun: [AIProviderKind] = []
    /// Which provider wrote the current results, and which declined before it.
    private(set) var resultProvider: AIProviderKind?
    private(set) var resultDeclined: [AIProviderKind] = []
    /// The targets of the last analysis, so a retry runs the same request.
    private var lastTargets: [GeneratorTarget] = []
    var isImporterPresented = false

    var isAnalyzing: Bool { analyzingWith != nil }

    private var analysisTask: Task<Void, Never>?
    private var currentRun: UUID?

    // MARK: Loading images

    func load(_ source: ImageImporter.Source) {
        isLoadingImage = true
        error = nil
        Task {
            defer { isLoadingImage = false }
            do {
                let loaded = try await Task.detached(priority: .userInitiated) {
                    switch source {
                    case .file(let url): try ImageProcessor.load(url: url)
                    case .data(let data, let name): try ImageProcessor.load(data: data, name: name)
                    }
                }.value
                cancelAnalysis()
                image = loaded
                results = []
                resultProvider = nil
                resultDeclined = []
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
        image = nil
        results = []
        resultProvider = nil
        resultDeclined = []
        error = nil
    }

    // MARK: Analysis

    /// Runs the analysis. `provider` overrides the default for this run only (used by "Try with …").
    func analyze(targets: [GeneratorTarget], settings: SettingsStore, provider override: AIProviderKind? = nil) {
        guard let image, !isAnalyzing else { return }
        let enabled = targets.filter(\.isEnabled)
        guard !enabled.isEmpty else {
            error = PresentedError(title: "Choose at least one target", suggestion: "Pick the image generators you want prompts for.")
            return
        }
        let chain = settings.providerChain(startingWith: override ?? settings.activeProvider)
        let providers: [VisionProvider]
        do { providers = try chain.map { try settings.provider(for: $0) } } catch {
            self.error = PresentedError(error)
            return
        }

        let instructions = PromptBuilder.analysisInstructions(
            targets: enabled, image: image, tasteful: settings.tasteful, guidance: settings.analysisGuidance
        )
        lastTargets = targets
        error = nil
        declinedDuringRun = []
        analyzingWith = providers[0].kind
        pendingTargetNames = enabled.map(\.name)

        let run = UUID()
        currentRun = run
        analysisTask = Task {
            defer {
                if currentRun == run { finishRun() }
            }
            do {
                var declined: [AIProviderKind] = []
                for provider in providers {
                    analyzingWith = provider.kind
                    do {
                        let reply = try await provider.analyze(image: image.encoded, instructions: instructions)
                        try Task.checkCancellation()
                        results = try PromptResponseParser.parse(reply, targets: enabled)
                        resultProvider = provider.kind
                        resultDeclined = declined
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
            } catch {
                if !Task.isCancelled { self.error = PresentedError(error) }
            }
        }
    }

    /// Re-runs the last analysis with another provider, without changing the default.
    func retry(with provider: AIProviderKind, settings: SettingsStore) {
        analyze(targets: lastTargets, settings: settings, provider: provider)
    }

    func cancelAnalysis() {
        analysisTask?.cancel()
        finishRun()
    }

    private func finishRun() {
        currentRun = nil
        analysisTask = nil
        analyzingWith = nil
        pendingTargetNames = []
        declinedDuringRun = []
    }
}
