import AppKit
import Observation

/// An error ready to show in the UI.
struct PresentedError: Identifiable, Equatable {
    let id = UUID()
    var title: String
    var message: String?
    var suggestion: String?
    var pointsToSettings = false

    init(title: String, message: String? = nil, suggestion: String? = nil, pointsToSettings: Bool = false) {
        self.title = title
        self.message = message
        self.suggestion = suggestion
        self.pointsToSettings = pointsToSettings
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
        error = nil
    }

    // MARK: Analysis

    func analyze(targets: [GeneratorTarget], settings: SettingsStore) {
        guard let image, !isAnalyzing else { return }
        let enabled = targets.filter(\.isEnabled)
        guard !enabled.isEmpty else {
            error = PresentedError(title: "Choose at least one target", suggestion: "Pick the image generators you want prompts for.")
            return
        }
        let provider: VisionProvider
        do { provider = try settings.provider(for: settings.activeProvider) } catch {
            self.error = PresentedError(error)
            return
        }

        let instructions = PromptBuilder.analysisInstructions(targets: enabled, image: image)
        error = nil
        analyzingWith = provider.kind
        pendingTargetNames = enabled.map(\.name)

        let run = UUID()
        currentRun = run
        analysisTask = Task {
            defer {
                if currentRun == run { finishRun() }
            }
            do {
                let reply = try await provider.analyze(image: image.encoded, instructions: instructions)
                try Task.checkCancellation()
                results = try PromptResponseParser.parse(reply, targets: enabled)
            } catch is CancellationError {
                // Cancelled by the user or by loading a new image.
            } catch {
                if !Task.isCancelled { self.error = PresentedError(error) }
            }
        }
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
    }
}
