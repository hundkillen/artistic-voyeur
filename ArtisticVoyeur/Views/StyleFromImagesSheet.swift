import SwiftUI
import UniformTypeIdentifiers

/// What "Make a Style from Images" starts with: History picks, images sent by the Chrome extension, or pages.
struct StyleSeed: Identifiable {
    let id = UUID()
    var entryIDs: [UUID] = []
    var imageURLs: [URL] = []
    var pageURLs: [URL] = []
    /// The page the browser images came from, for the caption.
    var sourcePage: URL?
    /// Opened from the Video tab: asks for a clip right away and leads with Make Video Prompt.
    var forVideo = false
}

/// One image the user can pick. Fetched web images wait in a temporary folder instead of memory, so a
/// fetch can be as large as you like.
struct StyleCandidate: Identifiable {
    let id = UUID()
    let key: String
    private let memory: Data?
    let file: URL?
    let thumbnail: NSImage
    let origin: String
    let pixelSize: String

    init(key: String, data: Data, thumbnail: NSImage, origin: String, pixelSize: String) {
        self.key = key; memory = data; file = nil
        self.thumbnail = thumbnail; self.origin = origin; self.pixelSize = pixelSize
    }

    init(key: String, file: URL, thumbnail: NSImage, origin: String, pixelSize: String) {
        self.key = key; memory = nil; self.file = file
        self.thumbnail = thumbnail; self.origin = origin; self.pixelSize = pixelSize
    }

    var data: Data { memory ?? file.flatMap { try? Data(contentsOf: $0) } ?? Data() }
}

/// How far a Fetch Images run has come.
struct StyleFetchProgress {
    var limit: Int?
    var pages = 0
    var images = 0
}

/// "Make a Style from Images": collect images (pages, files, History, the browser), pick 3–20 that share a
/// look, choose what to capture, and one AI call drafts a Quick Mod to review and save.
struct StyleFromImagesSheet: View {
    let seed: StyleSeed

    @Environment(AnalysisController.self) private var controller
    @Environment(HistoryStore.self) private var history
    @Environment(ModStore.self) private var store
    @Environment(SettingsStore.self) private var settings
    @Environment(TargetStore.self) private var targets
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let minimumPicks = 3
    /// More than `AnalysisController.styleBatchSize` are drafted in batches and merged.
    static let maximumPicks = 100
    /// Make Video Prompt sends all frames in one call.
    static let maximumVideoFrames = 20
    /// Most images read from added folders (web fetches have their own count).
    static let candidateLimit = 240

    @State private var candidates: [StyleCandidate] = []
    @State private var picked: [UUID] = []
    @State private var urlText = ""
    @State private var notes: [String] = []
    @State private var loading = 0
    @State private var isImporting = false
    @State private var isDropTargeted = false
    @State private var aspects: Set<String> = ["Style/Medium", "Lighting", "Color grade", "Mood", "Camera & lens"]
    @State private var draft: QuickMod?
    @State private var isDrafting = false
    @State private var errorText: String?
    @State private var didStart = false
    @AppStorage(VideoFrames.frameCountKey) private var frameCount = 8
    @AppStorage("styleFetchLimit") private var fetchLimit = 80
    @AppStorage("styleFetchAll") private var fetchAll = false
    @AppStorage("styleFollowLinks") private var followLinks = false
    /// Low detail (512 px, cheaper) or High (1024 px, sees grain and texture).
    @AppStorage("styleLowDetail") private var lowDetail = false
    /// The user's own instruction that goes along with every style draft.
    @AppStorage("styleExtraInstruction") private var extraInstruction = ""
    /// "What do you want to capture?": the AI picks chips from it, and it's the focus of the draft.
    @State private var captureGoal = ""
    @State private var isPickingAspects = false
    @State private var captureNote: String?
    @State private var suggestedAspects: [String] = []
    @Environment(\.undoManager) private var undoManager
    /// Images the provider declined on their own (found with Find Declined Images).
    @State private var declined: Set<UUID> = []
    @State private var lastFailedAsRefusal = false
    @State private var probe: (done: Int, total: Int)?
    @State private var probeTask: Task<Void, Never>?
    @State private var draftStatus: String?
    @State private var fetchTask: Task<Void, Never>?
    @State private var fetchProgress: StyleFetchProgress?
    @State private var downloadFolder: URL?

    private var canDraft: Bool {
        (Self.minimumPicks...Self.maximumPicks).contains(picked.count) && !aspects.isEmpty && !isDrafting
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            header
            if draft == nil {
                sourceBar
                fetchOptions
                notesList
                grid
                aspectRow
            } else {
                draftView
            }
            footer
        }
        .padding(24)
        .frame(width: 860, height: 780)
        .animation(reduceMotion ? nil : .smooth, value: draft == nil)
        .fileImporter(isPresented: $isImporting, allowedContentTypes: [.image, .movie, .folder], allowsMultipleSelection: true) { result in
            if case .success(let urls) = result { addFiles(urls) }
        }
        .task {
            guard !didStart else { return }
            didStart = true
            await start()
        }
        .onChange(of: StyleCollection.shared.items.count) { old, new in
            if new > old, !seed.forVideo { Task { await addCollected() } }
        }
        .onDisappear {
            fetchTask?.cancel()
            if let downloadFolder { try? FileManager.default.removeItem(at: downloadFolder) }
        }
    }

    // MARK: Sections

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(seed.forVideo ? "Video from Frames" : "Make a Style from Images", systemImage: seed.forVideo ? "film.stack" : "photo.stack")
                .font(.title2.weight(.semibold))
            Text(seed.forVideo && draft == nil
                 ? "Add a clip (or frames in order), keep the frames you want, then Make Video Prompt writes prompts for your video generators."
                 : draft == nil
                 ? "Collect images that share a look, pick \(Self.minimumPicks) to \(Self.maximumPicks), and the AI turns what they have in common into a Quick Mod (one call per \(AnalysisController.styleBatchSize) images, then one to merge)."
                 : "Here's the mod drafted from your \(picked.count) images. Tweak anything, then add it.")
                .foregroundStyle(.secondary)
        }
    }

    private var sourceBar: some View {
        GlassEffectContainer(spacing: 10) {
            HStack(alignment: .center, spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: "link").foregroundStyle(.secondary)
                    TextField("Page addresses", text: $urlText, prompt: Text("Paste one or more gallery or page addresses"), axis: .vertical)
                        .textFieldStyle(.plain)
                        .lineLimit(1...3)
                        .onSubmit(fetchPages)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .glassEffect(.regular, in: .rect(cornerRadius: 14))

                if fetchTask != nil {
                    Button("Stop", systemImage: "stop.circle") { fetchTask?.cancel() }
                        .buttonStyle(.glass)
                        .help("Stop fetching; the images found so far stay")
                } else {
                    Button("Fetch Images", systemImage: "arrow.down.circle", action: fetchPages)
                        .buttonStyle(.glassProminent)
                        .disabled(WebImageCollector.pageURLs(in: urlText).isEmpty || loading > 0)
                }
                Button("Add Images or Video…", systemImage: "plus") { isImporting = true }
                    .buttonStyle(.glass)
                Menu {
                    Picker("Frames per Video", selection: $frameCount) {
                        ForEach(VideoFrames.frameCountChoices, id: \.self) { Text("\($0) frames").tag($0) }
                    }
                    .pickerStyle(.inline)
                } label: {
                    Label("\(frameCount)", systemImage: "film.stack")
                }
                .menuIndicator(.hidden)
                .buttonStyle(.glass)
                .fixedSize()
                .help("Frames taken from each video you add, spread evenly over the clip")
            }
            .controlSize(.large)
        }
    }

    private var fetchOptions: some View {
        HStack(spacing: 18) {
            HStack(spacing: 6) {
                Text("Fetch up to")
                TextField("Images to fetch", value: $fetchLimit, format: .number)
                    .textFieldStyle(.roundedBorder)
                    .multilineTextAlignment(.trailing)
                    .frame(width: 64)
                    .disabled(fetchAll)
                    .labelsHidden()
                    .onChange(of: fetchLimit) { _, value in if value < 1 { fetchLimit = 1 } }
                Text(fetchLimit == 1 && !fetchAll ? "image" : "images")
                Toggle("All", isOn: $fetchAll)
                    .toggleStyle(.checkbox)
            }
            .help("How many images Fetch Images downloads in all from the pasted pages. All keeps going until the pages (and Tumblr archives) run out, or you press Stop.")

            Toggle(isOn: $followLinks) {
                Label("Follow links one step", systemImage: "arrow.turn.down.right")
            }
            .toggleStyle(.switch)
            .controlSize(.mini)
            .help("Also reads the pages the gallery's pictures link to, and its next pages. Same site only, one step deep, robots.txt checked for every page, with a short pause between pages.")
            Spacer(minLength: 0)
        }
        .font(.callout)
        .foregroundStyle(.secondary)
        .disabled(fetchTask != nil)
        .padding(.horizontal, 4)
    }

    @ViewBuilder
    private var notesList: some View {
        if !notes.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(Array(notes.enumerated()), id: \.offset) { _, note in
                    Label(note, systemImage: "info.circle.fill")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .symbolRenderingMode(.hierarchical)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .topTrailing) {
                Button("Dismiss", systemImage: "xmark") { notes = [] }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .foregroundStyle(.tertiary)
            }
        }
    }

    private var grid: some View {
        ZStack {
            if candidates.isEmpty {
                ContentUnavailableView {
                    Label(loading > 0 ? "Finding images…" : "Drop images, a video or a folder here", systemImage: loading > 0 ? "hourglass" : "square.and.arrow.down.on.square")
                } description: {
                    Text(loading > 0
                         ? "Downloading what the pages show."
                         : "Videos (mp4, mov) give \(frameCount) frames each, made on your Mac. Or paste gallery addresses above, select analyses in History and choose Make Style from These, or right-click a page in Chrome → Send Page Images to Artistic Voyeur.")
                }
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 128, maximum: 180), spacing: 10)], spacing: 10) {
                        ForEach(candidates) { candidate in
                            tile(candidate)
                        }
                    }
                    .padding(10)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.background.secondary.opacity(0.6), in: .rect(cornerRadius: 18))
        .overlay {
            RoundedRectangle(cornerRadius: 18)
                .strokeBorder(isDropTargeted ? Color.accentColor : Color.secondary.opacity(0.18),
                              style: StrokeStyle(lineWidth: isDropTargeted ? 2.5 : 1, dash: candidates.isEmpty ? [7, 5] : []))
        }
        .overlay(alignment: .bottomTrailing) {
            if let progress = fetchProgress {
                HStack(spacing: 10) {
                    ProgressView().controlSize(.small)
                    Text(fetchStatus(progress))
                        .font(.callout.monospacedDigit())
                    Button("Stop") { fetchTask?.cancel() }
                        .buttonStyle(.glass)
                        .controlSize(.small)
                }
                .padding(.leading, 12).padding(.trailing, 6).padding(.vertical, 5)
                .glassEffect(.regular, in: .capsule)
                .padding(12)
            } else if loading > 0, !candidates.isEmpty {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Loading images…").font(.callout)
                }
                .padding(.horizontal, 12).padding(.vertical, 7)
                .glassEffect(.regular, in: .capsule)
                .padding(12)
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            let files = urls.filter(\.isFileURL)
            let web = urls.filter { ["http", "https"].contains($0.scheme?.lowercased() ?? "") }
            if !files.isEmpty { addFiles(files) }
            if !web.isEmpty { Task { await addRemote(web) } }
            return !(files.isEmpty && web.isEmpty)
        } isTargeted: { isDropTargeted = $0 }
    }

    private func tile(_ candidate: StyleCandidate) -> some View {
        let number = picked.firstIndex(of: candidate.id).map { $0 + 1 }
        let isFull = picked.count >= Self.maximumPicks
        return Button {
            toggle(candidate.id)
        } label: {
            Color.clear
                .aspectRatio(1, contentMode: .fit)
                .overlay {
                    Image(nsImage: candidate.thumbnail)
                        .resizable()
                        .scaledToFill()
                }
                .clipShape(.rect(cornerRadius: 12))
                .overlay {
                    RoundedRectangle(cornerRadius: 12)
                        .strokeBorder(declined.contains(candidate.id) ? Color.red : number != nil ? Color.accentColor : .clear, lineWidth: 3)
                }
                .overlay(alignment: .bottomLeading) {
                    if declined.contains(candidate.id) {
                        Label("Declined", systemImage: "exclamationmark.octagon.fill")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background(.red, in: .capsule)
                            .padding(6)
                    }
                }
                .overlay(alignment: .topTrailing) {
                    if let number {
                        Text("\(number)")
                            .font(.callout.weight(.bold).monospacedDigit())
                            .foregroundStyle(.white)
                            .frame(width: 26, height: 26)
                            .glassEffect(.regular.tint(.accentColor), in: .circle)
                            .padding(6)
                    }
                }
                .opacity(number == nil && isFull ? 0.45 : 1)
                .contentShape(.rect(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .help(declined.contains(candidate.id)
              ? "The AI declined this image on its own. Remove it, or unpick it, before drafting."
              : "\(candidate.origin) · \(candidate.pixelSize)")
        .accessibilityLabel("Image from \(candidate.origin)")
        .accessibilityAddTraits(number != nil ? .isSelected : [])
        .contextMenu {
            Button(number == nil ? "Pick" : "Unpick") { toggle(candidate.id) }
                .disabled(number == nil && isFull)
            Button("Remove", role: .destructive) {
                picked.removeAll { $0 == candidate.id }
                candidates.removeAll { $0.id == candidate.id }
                declined.remove(candidate.id)
            }
        }
    }

    private var captureGoalRow: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                TextField("What do you want to capture? (optional, e.g. the photographer's style, a character, only the light)",
                          text: $captureGoal)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(pickAspects)
                if isPickingAspects {
                    ProgressView().controlSize(.small)
                } else {
                    Button("Pick Aspects", systemImage: "sparkles", action: pickAspects)
                        .labelStyle(.iconOnly)
                        .buttonStyle(.glass)
                        .disabled(captureGoal.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .help("The AI ticks the aspects needed to capture this (text only, no images). The text also guides the draft.")
                }
            }
            if captureNote != nil || !suggestedAspects.isEmpty {
                HStack(spacing: 8) {
                    if let captureNote {
                        Label(captureNote, systemImage: "info.circle")
                            .font(.callout).foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                    ForEach(suggestedAspects, id: \.self) { name in
                        Button("Add “\(name)”", systemImage: "plus") {
                            let added = AspectChips.addCustom(name)
                            setAspects(aspects.union([added]))
                            suggestedAspects.removeAll { $0 == name }
                        }
                        .buttonStyle(.glass)
                        .controlSize(.small)
                        .help("Adds this as one of your own aspects and ticks it")
                    }
                }
            }
        }
    }

    /// Changes the ticked aspects so ⌘Z brings the previous ones back.
    private func setAspects(_ new: Set<String>) {
        let old = aspects
        guard new != old else { return }
        withAnimation(.snappy) { aspects = new }
        undoManager?.registerUndo(withTarget: UndoBox.shared) { _ in
            Task { @MainActor in setAspects(old) }
        }
        undoManager?.setActionName("Pick Aspects")
    }

    private func pickAspects() {
        let goal = captureGoal.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !goal.isEmpty, !isPickingAspects else { return }
        let available = AspectChips.ordered(Set(PromptBuilder.capturableAspects + AspectChips.custom(from: UserDefaults.standard.string(forKey: "customAspects") ?? "")))
        isPickingAspects = true
        captureNote = nil
        suggestedAspects = []
        Task {
            defer { isPickingAspects = false }
            do {
                let result = try await controller.captureAspects(goal: goal, available: available, settings: settings)
                if !result.aspects.isEmpty { setAspects(Set(result.aspects)) }
                suggestedAspects = result.suggested
                captureNote = result.note.isEmpty ? nil : result.note
            } catch {
                captureNote = PresentedError(error).title
            }
        }
    }

    private var aspectRow: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Text("\(picked.count) of \(Self.maximumPicks) picked")
                    .font(.callout.weight(.semibold).monospacedDigit())
                    .foregroundStyle(picked.count >= Self.minimumPicks ? .primary : .secondary)
                if picked.count < Self.minimumPicks {
                    Text("Pick at least \(Self.minimumPicks).").font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                if !StyleCollection.shared.items.isEmpty, !seed.forVideo {
                    Button("Clear Collection (\(StyleCollection.shared.items.count))") {
                        StyleCollection.shared.clear()
                    }
                    .buttonStyle(.glass)
                    .help("Empties the browser's Style Collection (the images stay here until you close this window)")
                }
                if !declined.isEmpty {
                    Button("Remove \(declined.count) Declined", role: .destructive) {
                        picked.removeAll { declined.contains($0) }
                        candidates.removeAll { declined.contains($0.id) }
                        declined = []
                    }
                    .buttonStyle(.glass)
                }
                if candidates.count > picked.count, picked.count < Self.maximumPicks {
                    Button("Pick First \(min(Self.maximumPicks, candidates.count))") {
                        picked = Array(candidates.prefix(Self.maximumPicks).map(\.id))
                    }
                    .buttonStyle(.glass)
                }
                if !picked.isEmpty {
                    Button("Clear Picks") { picked = [] }.buttonStyle(.glass)
                }
                if !candidates.isEmpty {
                    Button("Remove Unpicked") {
                        candidates.removeAll { !picked.contains($0.id) }
                    }
                    .buttonStyle(.glass)
                    .disabled(picked.isEmpty)
                }
            }
            .controlSize(.small)

            VStack(alignment: .leading, spacing: 6) {
                captureGoalRow
                Text("Capture (the mod changes only these; everything else stays as it is)")
                    .font(.callout).foregroundStyle(.secondary)
                AspectChips(selection: $aspects)
            }

            HStack(spacing: 12) {
                Picker("Detail", selection: $lowDetail) {
                    Text("Low").tag(true)
                    Text("High").tag(false)
                }
                .pickerStyle(.segmented)
                .fixedSize()
                .help("Low sends 512 px images: cheaper, sees the overall light and color. High sends 1024 px: sees grain, texture and fine detail.")
                TextField("Always add", text: $extraInstruction, prompt: Text("Your instruction for every style (optional), e.g. “Keep it warm and grainy”"))
                    .textFieldStyle(.roundedBorder)
                    .help("Goes along with every style you draft, until you clear it")
            }
            .controlSize(.small)
        }
    }

    private var draftView: some View {
        VStack(alignment: .leading, spacing: 14) {
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(picked.compactMap { id in candidates.first { $0.id == id } }) { candidate in
                        Image(nsImage: candidate.thumbnail)
                            .resizable()
                            .scaledToFill()
                            .frame(width: 64, height: 64)
                            .clipShape(.rect(cornerRadius: 10))
                    }
                }
            }
            .scrollIndicators(.hidden)
            ScrollView {
                ModEditorForm(mod: Binding(get: { draft ?? QuickMod(name: "", icon: "", colorName: "purple", rules: "") }, set: { draft = $0 }), showsTabs: false)
                    .padding(.vertical, 4)
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private var footer: some View {
        HStack(spacing: 10) {
            if draft != nil {
                Button("Back to Images", systemImage: "chevron.left") { draft = nil }
                    .buttonStyle(.glass)
                    .disabled(isDrafting)
            }
            if isDrafting {
                ProgressView().controlSize(.small)
                Text(draftStatus ?? "Looking at \(picked.count) images…").foregroundStyle(.secondary)
            }
            if let probe {
                ProgressView().controlSize(.small)
                Text("Checking image \(probe.done) of \(probe.total)…").foregroundStyle(.secondary)
                Button("Stop") { probeTask?.cancel() }.buttonStyle(.glass).controlSize(.small)
            }
            if let errorText {
                Label(errorText, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                    .font(.callout)
                    .lineLimit(2)
            }
            if lastFailedAsRefusal, draft == nil, probe == nil, !isDrafting {
                Button("Find Declined Images", systemImage: "magnifyingglass", action: findDeclined)
                    .buttonStyle(.glass)
                    .help("Sends each picked image alone with a one-sentence question to \(settings.activeProvider.displayName) (\(probeCost)), and marks the ones it declines so you can remove them")
            }
            Spacer()
            if draft == nil, !isDrafting, probe == nil, picked.count >= Self.minimumPicks {
                Text(draftCost)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .help("Estimate with \(settings.activeProvider.displayName) at your prices in Settings → Usage")
            }
            Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
            if draft == nil {
                Button("Make Video Prompt", systemImage: "film", action: makeVideoPrompt)
                    .buttonStyle(.glass)
                    .disabled(picked.count < 2 || picked.count > Self.maximumVideoFrames || isDrafting || targets.videoTargets.isEmpty || controller.isBusy)
                    .help(targets.videoTargets.isEmpty
                          ? "Add a video target (Veo, Kling…) in Settings → Targets first"
                          : "Writes prompts for your video targets from the picked frames, in the order they appear here. The first frame becomes the image of a new analysis.")
                Button("Draft Mod", systemImage: "sparkles", action: generate)
                    .buttonStyle(.glassProminent)
                    .keyboardShortcut(.defaultAction)
                    .disabled(!canDraft)
                    .help(picked.count < Self.minimumPicks ? "Pick at least \(Self.minimumPicks) images" : draftCost)
            } else {
                Button("Draft Again", systemImage: "arrow.clockwise", action: generate)
                    .buttonStyle(.glass)
                    .disabled(!canDraft)
                Button("Add Mod") {
                    guard var mod = draft else { return }
                    mod.name = store.uniqueName(mod.name.trimmingCharacters(in: .whitespaces).isEmpty ? "New Style" : mod.name)
                    store.add(mod, toTab: store.selectedTabID)
                    // The collected images have been used.
                    StyleCollection.shared.clear()
                    controller.showToast(.init(message: "Mod “\(mod.name)” saved", entryID: nil))
                    dismiss()
                }
                .buttonStyle(.glassProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(isDrafting)
            }
        }
    }

    // MARK: Actions

    private func toggle(_ id: UUID) {
        if let index = picked.firstIndex(of: id) {
            picked.remove(at: index)
        } else if picked.count < Self.maximumPicks {
            picked.append(id)
        }
    }

    private func start() async {
        if seed.forVideo { isImporting = true }
        if !seed.entryIDs.isEmpty {
            for id in seed.entryIDs where history.hasImage(id) {
                if let data = try? Data(contentsOf: history.imageURL(for: id)) {
                    let name = history.entry(id)?.title ?? "History"
                    append(data: data, key: "history:\(id)", origin: name, autoPick: true)
                }
            }
            if seed.entryIDs.contains(where: { !history.hasImage($0) }) {
                notes.append("Analyses made from text have no image and were left out.")
            }
        }
        if !seed.imageURLs.isEmpty {
            await addRemote(seed.imageURLs, origin: seed.sourcePage?.host())
        }
        if !seed.forVideo { await addCollected() }
        if !seed.pageURLs.isEmpty {
            urlText = seed.pageURLs.map(\.absoluteString).joined(separator: "\n")
            fetchPages()
        }
    }

    private func fetchPages() {
        let pages = WebImageCollector.pageURLs(in: urlText)
        guard !pages.isEmpty, fetchTask == nil else { return }
        notes = []
        let limit = fetchAll ? nil : max(1, fetchLimit)
        let follow = followLinks
        fetchProgress = StyleFetchProgress(limit: limit)
        fetchTask = Task {
            loading += 1
            defer {
                loading -= 1
                fetchTask = nil
                fetchProgress = nil
            }
            var skippedLinked = 0
            pageLoop: for page in pages {
                let walker = PageWalker(start: page, followLinks: follow)
                while let step = await walker.next() {
                    fetchProgress?.pages += 1
                    if let note = step.note {
                        if step.depth == 0 {
                            notes.append("\(step.page.host() ?? step.page.absoluteString): \(note)")
                        } else {
                            skippedLinked += 1
                        }
                    }
                    let done = fetchProgress?.images ?? 0
                    let added = await addRemote(step.imageURLs, origin: page.host(), limit: limit.map { $0 - done },
                                                reportsFailures: step.depth == 0 && step.page == page)
                    fetchProgress?.images += added
                    if Task.isCancelled { break pageLoop }
                    if let limit, (fetchProgress?.images ?? 0) >= limit { break pageLoop }
                }
                if Task.isCancelled { break }
            }
            if skippedLinked > 0 {
                notes.append(skippedLinked == 1
                             ? "1 linked page couldn't be read (or its site asks apps not to) and was skipped."
                             : "\(skippedLinked) linked pages couldn't be read (or their site asks apps not to) and were skipped.")
            }
        }
    }

    private func fetchStatus(_ progress: StyleFetchProgress) -> String {
        let pages = progress.pages == 1 ? "1 page" : "\(progress.pages) pages"
        let images = progress.limit.map { "\(progress.images) of \($0) images" } ?? "\(progress.images) images"
        return "\(images) · \(pages) read"
    }

    /// A temporary folder for fetched images, removed when the sheet closes.
    private func fetchFolder() -> URL? {
        if let downloadFolder { return downloadFolder }
        let folder = FileManager.default.temporaryDirectory.appending(path: "StyleFetch-\(UUID().uuidString)", directoryHint: .isDirectory)
        guard (try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)) != nil else { return nil }
        downloadFolder = folder
        return folder
    }

    /// Downloads images a few at a time, keeping the page's order; tiny ones (icons, pixels) are skipped.
    /// Each is shrunk to 1024 px and waits in a temporary folder. Returns how many were added.
    /// Images from the browser's Style Collection: added (and picked) as they come in, also while the sheet is open.
    private func addCollected() async {
        let waiting = StyleCollection.shared.items.filter { item in !candidates.contains { $0.key == item.image.absoluteString } }
        guard !waiting.isEmpty else { return }
        let before = Set(candidates.map(\.id))
        for item in waiting {
            await addRemote([item.image], origin: item.page?.host(), reportsFailures: false)
        }
        for candidate in candidates where !before.contains(candidate.id) && picked.count < Self.maximumPicks {
            if StyleCollection.shared.items.contains(where: { $0.image.absoluteString == candidate.key }), !picked.contains(candidate.id) {
                picked.append(candidate.id)
            }
        }
    }

    @discardableResult
    private func addRemote(_ urls: [URL], origin: String? = nil, limit: Int? = nil, reportsFailures: Bool = true) async -> Int {
        let fresh = urls.filter { url in !candidates.contains { $0.key == url.absoluteString } }
        guard !fresh.isEmpty, (limit ?? 1) > 0 else { return 0 }
        loading += 1
        defer { loading -= 1 }
        let folder = fetchFolder()
        var skipped = 0
        var added = 0
        batches: for batch in stride(from: 0, to: fresh.count, by: 8).map({ Array(fresh[$0..<min($0 + 8, fresh.count)]) }) {
            guard !Task.isCancelled else { break }
            let results = await withTaskGroup(of: (Int, WebImageCollector.Downloaded?).self) { group in
                for (index, url) in batch.enumerated() {
                    group.addTask { (index, await WebImageCollector.download(url, saveIn: folder)) }
                }
                var collected: [(Int, WebImageCollector.Downloaded?)] = []
                for await item in group { collected.append(item) }
                return collected.sorted { $0.0 < $1.0 }
            }
            for (index, downloaded) in results {
                guard let downloaded, let thumbnail = NSImage(data: downloaded.thumbnail) else { skipped += 1; continue }
                if let limit, added >= limit {
                    if let file = downloaded.file { try? FileManager.default.removeItem(at: file) }
                    continue
                }
                let url = batch[index]
                let key = url.absoluteString, from = origin ?? url.host() ?? "the web"
                let size = "\(downloaded.pixelWidth) × \(downloaded.pixelHeight)"
                let candidate = downloaded.file.map {
                    StyleCandidate(key: key, file: $0, thumbnail: thumbnail, origin: from, pixelSize: size)
                } ?? StyleCandidate(key: key, data: downloaded.data, thumbnail: thumbnail, origin: from, pixelSize: size)
                if appendCandidate(candidate, autoPick: false) { added += 1 }
            }
            if let limit, added >= limit { break batches }
        }
        if reportsFailures, skipped > 0, skipped == fresh.count {
            notes.append("None of the \(fresh.count) images could be downloaded (the site may block apps, or they were too small).")
        }
        return added
    }

    private func addFiles(_ urls: [URL]) {
        var files: [URL] = []
        for url in urls {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            if (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
                let enumerator = FileManager.default.enumerator(at: url, includingPropertiesForKeys: [.contentTypeKey], options: [.skipsHiddenFiles, .skipsPackageDescendants])
                while let file = enumerator?.nextObject() as? URL, files.count < Self.candidateLimit {
                    if (try? file.resourceValues(forKeys: [.contentTypeKey]).contentType)?.conforms(to: .image) == true {
                        files.append(file)
                    }
                }
                files.sort { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
                // Read now, while the folder's access is open.
                for file in files { appendFile(file) }
                files = []
            } else if (try? url.resourceValues(forKeys: [.contentTypeKey]).contentType)?.conforms(to: .movie) == true {
                addVideo(url)
            } else {
                appendFile(url)
            }
        }
    }

    /// A video: `frameCount` frames spread over the clip, made on device; they're picked right away.
    private func addVideo(_ url: URL) {
        let count = frameCount
        Task {
            loading += 1
            defer { loading -= 1 }
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            do {
                let frames = try await VideoFrames.extract(from: url, count: count)
                for frame in frames {
                    append(data: frame.jpeg, key: "\(url.path)#\(frame.time)",
                           origin: "\(url.lastPathComponent) · \(VideoFrames.timestamp(frame.time))", autoPick: true)
                }
            } catch is CancellationError {
            } catch {
                notes.append("\(url.lastPathComponent): couldn't read frames from this video.")
            }
        }
    }

    private func appendFile(_ url: URL) {
        guard let data = try? Data(contentsOf: url) else { return }
        append(data: data, key: url.path, origin: url.lastPathComponent, autoPick: false)
    }

    private func append(data: Data, key: String, origin: String, autoPick: Bool) {
        guard !candidates.contains(where: { $0.key == key }),
              let inspected = WebImageCollector.inspect(data, minSide: 64),
              let thumbnail = NSImage(data: inspected.thumbnail)
        else { return }
        appendCandidate(StyleCandidate(
            key: key, data: data, thumbnail: thumbnail, origin: origin,
            pixelSize: "\(inspected.pixelWidth) × \(inspected.pixelHeight)"
        ), autoPick: autoPick)
    }

    @discardableResult
    private func appendCandidate(_ candidate: StyleCandidate, autoPick: Bool) -> Bool {
        guard !candidates.contains(where: { $0.key == candidate.key }) else { return false }
        candidates.append(candidate)
        if autoPick, picked.count < Self.maximumPicks { picked.append(candidate.id) }
        return true
    }

    /// The picked frames in grid order (clip order for a video) → prompts for the video targets.
    private func makeVideoPrompt() {
        let frames = candidates.filter { picked.contains($0.id) }.map { (data: $0.data, caption: $0.origin) }
        guard frames.count >= 2 else { return }
        controller.makeVideoPrompts(frames: frames, targets: targets.targets, settings: settings)
        dismiss()
    }

    /// The "Always add" instruction plus what the user wants to capture this time.
    private var draftExtra: String {
        let goal = captureGoal.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !goal.isEmpty else { return extraInstruction }
        return [extraInstruction.trimmingCharacters(in: .whitespacesAndNewlines),
                "For this style, what the user wants to capture is: \(goal). Focus the rules on that, within the chosen aspects."]
            .filter { !$0.isEmpty }.joined(separator: " ")
    }

    private func generate() {
        let images = picked.compactMap { id in candidates.first { $0.id == id }?.data }
        let chosen = AspectChips.ordered(aspects)
        isDrafting = true
        errorText = nil
        lastFailedAsRefusal = false
        draftStatus = nil
        Task {
            defer { isDrafting = false; draftStatus = nil }
            do {
                draft = try await controller.draftStyleMod(
                    images: images, aspects: chosen, lowDetail: lowDetail, extra: draftExtra, settings: settings
                ) { status in draftStatus = status }
            } catch {
                if case ProviderError.refusal = error { lastFailedAsRefusal = true }
                let presented = PresentedError(error)
                errorText = [presented.title, presented.suggestion].compactMap { $0 }.joined(separator: ". ")
            }
        }
    }

    /// Sends each picked image alone and marks the ones the provider declines.
    private func findDeclined() {
        let items = picked.compactMap { id in candidates.first { $0.id == id }.map { (id: id, data: $0.data) } }
        guard !items.isEmpty else { return }
        errorText = nil
        probe = (0, items.count)
        probeTask = Task {
            defer { probe = nil }
            do {
                let found = try await controller.declinedStyleImages(items, lowDetail: lowDetail, settings: settings) { done in
                    probe = (done, items.count)
                }
                declined = Set(found)
                lastFailedAsRefusal = false
                errorText = found.isEmpty
                    ? "No single image was declined on its own: it may be the combination or the chosen aspects."
                    : nil
            } catch is CancellationError {
            } catch {
                errorText = PresentedError(error).title
            }
        }
    }

    // MARK: Cost

    /// Rough tokens per image: providers count about (width × height) / 750 for a square-ish picture.
    private var tokensPerImage: Double { lowDetail ? 360 : 1_400 }

    private func dollars(input: Double, output: Double) -> Double {
        let kind = settings.activeProvider.rawValue
        return input / 1_000_000 * (settings.price("\(kind).input") ?? 0) + output / 1_000_000 * (settings.price("\(kind).output") ?? 0)
    }

    private func money(_ value: Double) -> String {
        value.formatted(.currency(code: "USD").precision(.fractionLength(value < 0.1 ? 3 : 2)))
    }

    /// "≈ $0.06 · 1 call" or "≈ $0.31 · 3 batches + merge".
    private var draftCost: String {
        let images = Double(picked.count)
        let batches = AnalysisController.styleBatches(picked.count).count
        let merge = batches > 1
        let input = images * tokensPerImage + Double(batches) * 1_500 + (merge ? Double(batches) * 700 + 1_500 : 0)
        let output = Double(batches) * 700 + (merge ? 700 : 0)
        let calls = merge ? "\(batches) batches + merge" : "1 call"
        return "≈ \(money(dollars(input: input, output: output))) · \(calls)"
    }

    private var probeCost: String {
        let images = Double(picked.count)
        return "\(picked.count) small calls, ≈ \(money(dollars(input: images * (tokensPerImage + 60), output: images * 40)))"
    }
}

/// A stable target for undo steps registered by SwiftUI views.
@MainActor
final class UndoBox {
    static let shared = UndoBox()
}
