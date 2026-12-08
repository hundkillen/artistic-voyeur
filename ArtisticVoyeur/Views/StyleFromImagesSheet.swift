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

/// One image the user can pick.
struct StyleCandidate: Identifiable {
    let id = UUID()
    let key: String
    let data: Data
    let thumbnail: NSImage
    let origin: String
    let pixelSize: String
}

/// "Make a Style from Images": collect images (pages, files, History, the browser), pick 3–10 that share a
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
    static let maximumPicks = 10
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

    private var canDraft: Bool {
        (Self.minimumPicks...Self.maximumPicks).contains(picked.count) && !aspects.isEmpty && !isDrafting
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            header
            if draft == nil {
                sourceBar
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
    }

    // MARK: Sections

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(seed.forVideo ? "Video from Frames" : "Make a Style from Images", systemImage: seed.forVideo ? "film.stack" : "photo.stack")
                .font(.title2.weight(.semibold))
            Text(seed.forVideo && draft == nil
                 ? "Add a clip (or frames in order), keep the frames you want, then Make Video Prompt writes prompts for your video generators."
                 : draft == nil
                 ? "Collect images that share a look, pick \(Self.minimumPicks) to \(Self.maximumPicks), and one AI call turns what they have in common into a Quick Mod."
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

                Button("Fetch Images", systemImage: "arrow.down.circle", action: fetchPages)
                    .buttonStyle(.glassProminent)
                    .disabled(WebImageCollector.pageURLs(in: urlText).isEmpty || loading > 0)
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
            if loading > 0, !candidates.isEmpty {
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
                        .strokeBorder(number != nil ? Color.accentColor : .clear, lineWidth: 3)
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
        .help("\(candidate.origin) · \(candidate.pixelSize)")
        .accessibilityLabel("Image from \(candidate.origin)")
        .accessibilityAddTraits(number != nil ? .isSelected : [])
        .contextMenu {
            Button(number == nil ? "Pick" : "Unpick") { toggle(candidate.id) }
                .disabled(number == nil && isFull)
            Button("Remove", role: .destructive) {
                picked.removeAll { $0 == candidate.id }
                candidates.removeAll { $0.id == candidate.id }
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

            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text("Capture").font(.callout).foregroundStyle(.secondary)
                AspectChips(selection: $aspects)
            }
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
                Text("Looking at \(picked.count) images…").foregroundStyle(.secondary)
            }
            if let errorText {
                Label(errorText, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                    .font(.callout)
                    .lineLimit(2)
            }
            Spacer()
            Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
            if draft == nil {
                Button("Make Video Prompt", systemImage: "film", action: makeVideoPrompt)
                    .buttonStyle(.glass)
                    .disabled(picked.count < 2 || isDrafting || targets.videoTargets.isEmpty || controller.isBusy)
                    .help(targets.videoTargets.isEmpty
                          ? "Add a video target (Veo, Kling…) in Settings → Targets first"
                          : "Writes prompts for your video targets from the picked frames, in the order they appear here. The first frame becomes the image of a new analysis.")
                Button("Draft Mod", systemImage: "sparkles", action: generate)
                    .buttonStyle(.glassProminent)
                    .keyboardShortcut(.defaultAction)
                    .disabled(!canDraft)
                    .help(picked.count < Self.minimumPicks ? "Pick at least \(Self.minimumPicks) images" : "One AI call with the picked images")
            } else {
                Button("Draft Again", systemImage: "arrow.clockwise", action: generate)
                    .buttonStyle(.glass)
                    .disabled(!canDraft)
                Button("Add Mod") {
                    guard var mod = draft else { return }
                    mod.name = store.uniqueName(mod.name.trimmingCharacters(in: .whitespaces).isEmpty ? "New Style" : mod.name)
                    store.add(mod, toTab: store.selectedTabID)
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
        if !seed.pageURLs.isEmpty {
            urlText = seed.pageURLs.map(\.absoluteString).joined(separator: "\n")
            fetchPages()
        }
    }

    private func fetchPages() {
        let pages = WebImageCollector.pageURLs(in: urlText)
        guard !pages.isEmpty else { return }
        notes = []
        Task {
            loading += 1
            defer { loading -= 1 }
            for page in pages {
                let result = await WebImageCollector.collect(from: page)
                if let note = result.note {
                    notes.append("\(page.host() ?? page.absoluteString): \(note)")
                }
                await addRemote(result.imageURLs, origin: page.host())
            }
        }
    }

    /// Downloads images a few at a time, keeping the page's order; tiny ones (icons, pixels) are skipped.
    private func addRemote(_ urls: [URL], origin: String? = nil) async {
        let fresh = urls.filter { url in !candidates.contains { $0.key == url.absoluteString } }
        guard !fresh.isEmpty else { return }
        loading += 1
        defer { loading -= 1 }
        var skipped = 0
        for batch in stride(from: 0, to: fresh.count, by: 8).map({ Array(fresh[$0..<min($0 + 8, fresh.count)]) }) {
            guard candidates.count < Self.candidateLimit, !Task.isCancelled else { break }
            let results = await withTaskGroup(of: (Int, WebImageCollector.Downloaded?).self) { group in
                for (index, url) in batch.enumerated() {
                    group.addTask { (index, await WebImageCollector.download(url)) }
                }
                var collected: [(Int, WebImageCollector.Downloaded?)] = []
                for await item in group { collected.append(item) }
                return collected.sorted { $0.0 < $1.0 }
            }
            for (index, downloaded) in results {
                guard let downloaded, let thumbnail = NSImage(data: downloaded.thumbnail) else { skipped += 1; continue }
                let url = batch[index]
                appendCandidate(StyleCandidate(
                    key: url.absoluteString, data: downloaded.data, thumbnail: thumbnail,
                    origin: origin ?? url.host() ?? "the web", pixelSize: "\(downloaded.pixelWidth) × \(downloaded.pixelHeight)"
                ), autoPick: false)
            }
        }
        if skipped > 0, skipped == fresh.count {
            notes.append("None of the \(fresh.count) images could be downloaded (the site may block apps, or they were too small).")
        }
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
        guard candidates.count < Self.candidateLimit, let data = try? Data(contentsOf: url) else { return }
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

    private func appendCandidate(_ candidate: StyleCandidate, autoPick: Bool) {
        guard candidates.count < Self.candidateLimit, !candidates.contains(where: { $0.key == candidate.key }) else { return }
        candidates.append(candidate)
        if autoPick, picked.count < Self.maximumPicks { picked.append(candidate.id) }
    }

    /// The picked frames in grid order (clip order for a video) → prompts for the video targets.
    private func makeVideoPrompt() {
        let frames = candidates.filter { picked.contains($0.id) }.map { (data: $0.data, caption: $0.origin) }
        guard frames.count >= 2 else { return }
        controller.makeVideoPrompts(frames: frames, targets: targets.targets, settings: settings)
        dismiss()
    }

    private func generate() {
        let images = picked.compactMap { id in candidates.first { $0.id == id }?.data }
        let chosen = AspectChips.ordered(aspects)
        isDrafting = true
        errorText = nil
        Task {
            defer { isDrafting = false }
            do {
                draft = try await controller.draftStyleMod(images: images, aspects: chosen, settings: settings)
            } catch {
                let presented = PresentedError(error)
                errorText = [presented.title, presented.suggestion].compactMap { $0 }.joined(separator: ". ")
            }
        }
    }
}
