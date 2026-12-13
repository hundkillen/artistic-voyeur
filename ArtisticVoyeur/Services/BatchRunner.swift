import AppKit
import Observation
import UniformTypeIdentifiers

/// Analyzes every image in a folder, one at a time, saving each to History. Exports the prompts afterwards.
@MainActor
@Observable
final class BatchRunner {
    /// One runner for the app, so a batch keeps going when the sheet is closed.
    static let shared = BatchRunner()
    enum Status: Equatable {
        case waiting, working
        case done(UUID)
        case failed(String)
    }

    struct Item: Identifiable, Equatable {
        let id = UUID()
        let url: URL
        var status: Status = .waiting
        /// Ticked to be analyzed.
        var included = true
        var results: [PromptResult] = []
        var name: String { url.lastPathComponent }
    }

    private(set) var folder: URL?
    private(set) var items: [Item] = []
    private(set) var isRunning = false
    private var task: Task<Void, Never>?

    var doneCount: Int { items.filter { if case .done = $0.status { true } else { false } }.count }
    var failedCount: Int { items.filter { if case .failed = $0.status { true } else { false } }.count }
    var finishedCount: Int { doneCount + failedCount }

    /// Forgets the folder and its list (not what's already saved in History).
    func clear() {
        stop()
        folder = nil
        items = []
    }

    func setIncluded(_ included: Bool, for id: Item.ID) {
        guard !isRunning, let i = items.firstIndex(where: { $0.id == id }) else { return }
        items[i].included = included
    }

    func setAllIncluded(_ included: Bool) {
        guard !isRunning else { return }
        for i in items.indices where items[i].status == .waiting { items[i].included = included }
    }

    /// Ticked images not yet done (what Start will analyze).
    var pendingCount: Int {
        items.filter { $0.included && ($0.status == .waiting || isFailed($0)) }.count
    }

    func choose(_ folder: URL) {
        stop()
        self.folder = folder
        let scoped = folder.startAccessingSecurityScopedResource()
        defer { if scoped { folder.stopAccessingSecurityScopedResource() } }
        let urls = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentTypeKey],
                                                                 options: [.skipsHiddenFiles])) ?? []
        items = urls
            .filter { (try? $0.resourceValues(forKeys: [.contentTypeKey]).contentType?.conforms(to: .image)) == true }
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
            .map { Item(url: $0) }
        // Big folders start with nothing ticked, so nothing costly runs by accident.
        if items.count > 10 { for i in items.indices { items[i].included = false } }
    }

    func start(targets: [GeneratorTarget], settings: SettingsStore, history: HistoryStore) {
        guard !isRunning, let folder else { return }
        let enabled = targets.filter(\.isEnabled)
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        guard !enabled.isEmpty else { return }
        isRunning = true
        TaskSound.shared.begin()
        task = Task {
            let scoped = folder.startAccessingSecurityScopedResource()
            defer {
                if scoped { folder.stopAccessingSecurityScopedResource() }
                isRunning = false
                TaskSound.shared.end(succeeded: Task.isCancelled ? nil : true)
            }
            for index in items.indices where items[index].included && (items[index].status == .waiting || isFailed(items[index])) {
                if Task.isCancelled { break }
                items[index].status = .working
                do {
                    let (entryID, results) = try await analyze(items[index].url, targets: enabled, settings: settings, history: history)
                    items[index].results = results
                    items[index].status = .done(entryID)
                } catch is CancellationError {
                    items[index].status = .waiting
                    break
                } catch {
                    items[index].status = .failed(PresentedError(error).title)
                }
            }
        }
    }

    func stop() {
        task?.cancel()
        task = nil
    }

    private func isFailed(_ item: Item) -> Bool { if case .failed = item.status { true } else { false } }

    private func analyze(_ url: URL, targets: [GeneratorTarget], settings: SettingsStore, history: HistoryStore) async throws -> (UUID, [PromptResult]) {
        let data = try Data(contentsOf: url)
        let name = url.lastPathComponent
        let image = try await Task.detached(priority: .userInitiated) { try ImageProcessor.load(data: data, name: name) }.value
        let instructions = PromptBuilder.analysisInstructions(
            targets: targets, image: image, tasteful: settings.tasteful, guidance: settings.guidanceWithRules,
            language: settings.analysisLanguage
        )
        // Same provider chain as the main window: a refusal moves on to the next provider.
        var declined: [AIProviderKind] = []
        for kind in settings.providerChain(startingWith: settings.activeProvider) {
            let provider = try settings.provider(for: kind)
            do {
                let reply = try await provider.analyze(image: image.encoded, instructions: instructions)
                try Task.checkCancellation()
                let autoTerms = NegativeStore.shared.autoTerms
                let cause = declined.isEmpty ? "Batch analysis" : "Batch analysis (\(declined.map(\.displayName).joined(separator: ", ")) declined)"
                let results = try PromptResponseParser.parse(reply, targets: targets).map { result -> PromptResult in
                    var result = result
                    if !autoTerms.isEmpty, let negative = result.negativePrompt {
                        result.negativePrompt = NegativeStore.merge(negative, adding: autoTerms)
                    }
                    result.record(cause: cause, provider: kind)
                    return result
                }
                var entry = HistoryEntry(pixelWidth: image.pixelWidth, pixelHeight: image.pixelHeight)
                entry.sourceName = name
                entry.provider = kind
                entry.declined = declined
                entry.targetNames = targets.map(\.name)
                entry.tasteful = settings.tasteful
                entry.results = results
                entry.tags = ["Batch: " + (folder?.lastPathComponent ?? "Folder")]
                history.save(entry, image: image)
                return (entry.id, results)
            } catch let error as ProviderError {
                guard case .refusal = error else { throw error }
                declined.append(kind)
            }
        }
        throw ProviderError.refusal(declined.last ?? settings.activeProvider)
    }

    // MARK: Export

    enum ExportFormat { case markdown, csv }

    func export(_ format: ExportFormat) {
        let done = items.filter { !$0.results.isEmpty }
        guard !done.isEmpty else { return }
        let panel = NSSavePanel()
        let base = (folder?.lastPathComponent ?? "Batch") + " prompts"
        switch format {
        case .markdown:
            panel.allowedContentTypes = [UTType(filenameExtension: "md") ?? .plainText]
            panel.nameFieldStringValue = base + ".md"
        case .csv:
            panel.allowedContentTypes = [.commaSeparatedText]
            panel.nameFieldStringValue = base + ".csv"
        }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let text = format == .markdown ? markdown(done) : csv(done)
        try? text.data(using: .utf8)?.write(to: url, options: .atomic)
    }

    private func markdown(_ items: [Item]) -> String {
        items.map { item in
            "# \(item.name)\n\n" + item.results.map { r in
                var block = "## \(r.targetName)\n\n\(r.prompt)"
                if let n = r.negativePrompt, !n.isEmpty { block += "\n\n**Negative prompt:** \(n)" }
                return block
            }.joined(separator: "\n\n")
        }.joined(separator: "\n\n---\n\n") + "\n"
    }

    private func csv(_ items: [Item]) -> String {
        func field(_ s: String) -> String { "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\"" }
        var lines = ["file,target,prompt,negative_prompt"]
        for item in items {
            for r in item.results {
                lines.append([item.name, r.targetName, r.prompt, r.negativePrompt ?? ""].map(field).joined(separator: ","))
            }
        }
        return lines.joined(separator: "\n") + "\n"
    }
}
