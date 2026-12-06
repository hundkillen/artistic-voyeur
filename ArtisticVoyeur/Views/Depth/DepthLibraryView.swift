import SwiftUI
import UniformTypeIdentifiers

/// The Depth Library window: make depth maps for a whole folder on this Mac, browse them, and use one as a
/// pose reference.
struct DepthLibraryView: View {
    @Environment(AnalysisController.self) private var controller
    @State private var library = DepthLibrary.shared
    @State private var model = DepthModelStore.shared
    @State private var query = ""
    @State private var sort: Sort = .newest
    @State private var selection: Set<DepthLibrary.Item.ID> = []
    @State private var recursive = true
    @State private var confirmingDelete = false
    @Environment(\.dismissWindow) private var dismissWindow
    @Environment(\.openWindow) private var openWindow

    enum Sort: String, CaseIterable { case newest = "Newest", name = "Name" }

    private var shown: [DepthLibrary.Item] {
        let filtered = query.isEmpty ? library.items : library.items.filter {
            $0.file.localizedCaseInsensitiveContains(query) || ($0.sourceName ?? "").localizedCaseInsensitiveContains(query)
        }
        switch sort {
        case .newest: return filtered.sorted { $0.created > $1.created }
        case .name: return filtered.sorted { ($0.sourceName ?? $0.file).localizedStandardCompare($1.sourceName ?? $1.file) == .orderedAscending }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            if !model.isReady {
                ContentUnavailableView {
                    Label("Depth maps are made on this Mac", systemImage: "square.3.layers.3d.down.right")
                } description: {
                    Text("Download Apple's depth model once (\(DepthModelStore.sizeText)). After that, whole folders are processed offline.")
                } actions: {
                    DepthModelControls(showsRemove: false)
                }
            } else if library.folder == nil {
                ContentUnavailableView {
                    Label("Choose a folder for your depth maps", systemImage: "folder.badge.plus")
                } description: {
                    Text("Maps are saved there as PNG files (name-depth.png) with a small index, so you can use them anywhere.")
                } actions: {
                    Button("Choose Folder…") { library.chooseFolder() }
                        .buttonStyle(.glassProminent)
                }
            } else {
                if let run = library.run { RunBanner(run: run) }
                if library.items.isEmpty && library.run == nil {
                    ContentUnavailableView {
                        Label("No depth maps yet", systemImage: "square.3.layers.3d.down.right")
                    } description: {
                        Text("Point it at a folder of photos and it makes a depth map of each, here on this Mac.")
                    } actions: {
                        Button("Make Depth Maps from Folder…", action: pickSource)
                            .buttonStyle(.glassProminent)
                    }
                } else {
                    grid
                }
            }
        }
        .frame(minWidth: 640, minHeight: 460)
        .toolbar { toolbar }
        .searchable(text: $query, placement: .toolbar, prompt: "Search maps")
        .navigationTitle("Depth Library")
        .navigationSubtitle(library.folder.map { "\(library.items.count) maps in \($0.lastPathComponent)" } ?? "")
        .confirmationDialog("Move \(selection.count) depth map\(selection.count == 1 ? "" : "s") to the Trash?", isPresented: $confirmingDelete) {
            Button("Move to Trash", role: .destructive) {
                library.delete(selection)
                selection = []
            }
        } message: {
            Text("You can put them back from the Trash in Finder.")
        }
    }

    private var grid: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150, maximum: 210), spacing: 14)], spacing: 14) {
                ForEach(shown) { item in
                    DepthTile(item: item, isSelected: selection.contains(item.id))
                        .onTapGesture { toggle(item.id, extend: NSEvent.modifierFlags.contains(.command) || NSEvent.modifierFlags.contains(.shift)) }
                        .onTapGesture(count: 2) { use([item.id]) }
                        .onDrag {
                            guard let data = library.pngData(item) else { return NSItemProvider() }
                            let provider = NSItemProvider(item: data as NSData, typeIdentifier: UTType.png.identifier)
                            provider.suggestedName = item.file
                            return provider
                        }
                        .contextMenu {
                            let ids = selection.contains(item.id) ? selection : [item.id]
                            Button("Use as Pose Reference") { use(ids) }
                            Button("Reveal in Finder") { library.reveal(ids) }
                            Button("Export PNG…") { PNGExport.save(library.pngData(item), name: item.file) }
                            Divider()
                            Button("Move to Trash…", role: .destructive) {
                                selection = ids
                                confirmingDelete = true
                            }
                        }
                }
            }
            .padding(18)
        }
        .onKeyPress(.delete) {
            guard !selection.isEmpty else { return .ignored }
            confirmingDelete = true
            return .handled
        }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItemGroup {
            if model.isReady && library.folder != nil {
                Button {
                    use(selection)
                } label: {
                    Label("Use as Pose Reference", systemImage: "figure.stand")
                }
                .disabled(selection.isEmpty)
                .help("Add the selected maps as Depth references (only the map is sent). Hold ⌥ to keep the library open.")

                Picker("Sort", selection: $sort) {
                    ForEach(Sort.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.menu)
                .help("Sort maps")

                Menu {
                    Button("Make Depth Maps from Folder…", action: pickSource)
                    Toggle("Include Subfolders", isOn: $recursive)
                    Divider()
                    Button("Add Existing Depth Maps…") { library.importMaps() }
                    Button("Change Library Folder…") { library.chooseFolder() }
                } label: {
                    Label("Add", systemImage: "plus")
                }
                .disabled(library.isRunning)
                .help("Make depth maps from a folder, or add maps you already have")
            }
        }
    }

    private func toggle(_ id: DepthLibrary.Item.ID, extend: Bool) {
        if extend {
            if selection.contains(id) { selection.remove(id) } else { selection.insert(id) }
        } else {
            selection = selection == [id] ? [] : [id]
        }
    }

    private func use(_ ids: Set<DepthLibrary.Item.ID>) {
        let sources: [ImageImporter.Source] = library.items.filter { ids.contains($0.id) }.compactMap { item in
            library.pngData(item).map { .data($0, name: item.file) }
        }
        guard !sources.isEmpty else { return }
        controller.addReferences(sources, forceDepth: true)
        controller.showToast(.init(message: sources.count == 1 ? "Added as a Depth reference" : "Added \(sources.count) Depth references", entryID: nil))
        // Done here: close the library and go back to the main window, where the new reference is.
        // Holding ⌥ keeps the library open for adding several.
        guard !NSEvent.modifierFlags.contains(.option) else { return }
        openWindow(id: "main")
        dismissWindow(id: "depthLibrary")
    }

    private func pickSource() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.prompt = "Make Depth Maps"
        panel.message = "Choose a folder of photos. Depth maps are made on this Mac; nothing is uploaded."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        library.makeMaps(from: url, recursive: recursive)
    }
}

/// Progress of a folder run: count, current photo, Stop.
private struct RunBanner: View {
    let run: DepthLibrary.Run
    @State private var library = DepthLibrary.shared

    var body: some View {
        HStack(spacing: 14) {
            if let image = run.currentImage, !run.isFinished {
                Image(decorative: image, scale: 1)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: 44, height: 44)
                    .clipShape(.rect(cornerRadius: 8))
            } else {
                Image(systemName: run.isFinished ? "checkmark.circle.fill" : "square.3.layers.3d.down.right")
                    .font(.title2)
                    .foregroundStyle(run.isFinished ? .green : .secondary)
                    .frame(width: 44, height: 44)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(run.isFinished ? "Done: \(run.made) new" : "Making depth maps… \(run.done) of \(run.total)")
                    .font(.callout.weight(.semibold))
                    .monospacedDigit()
                ProgressView(value: Double(run.done), total: Double(max(run.total, 1)))
                Text([run.current, run.skipped > 0 ? "\(run.skipped) already done" : nil, run.failed > 0 ? "\(run.failed) couldn't be read" : nil]
                    .compactMap { $0 }.joined(separator: " · "))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Button(run.isFinished ? "Close" : "Stop") {
                if run.isFinished { library.dismissRun() } else { library.stop() }
            }
            .buttonStyle(.glass)
        }
        .padding(14)
        .glassEffect(.regular, in: .rect(cornerRadius: 18))
        .padding([.horizontal, .top], 18)
    }
}

/// One map; hovering shows the source photo when it's still there.
private struct DepthTile: View {
    let item: DepthLibrary.Item
    let isSelected: Bool
    @State private var library = DepthLibrary.shared
    @State private var map: CGImage?
    @State private var source: CGImage?
    @State private var isHovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ZStack {
                Rectangle().fill(.black)
                if let shown = (isHovering ? source : nil) ?? map {
                    Image(decorative: shown, scale: 1)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .transition(.opacity)
                }
            }
            .frame(height: 190)
            .clipShape(.rect(cornerRadius: 12))
            .overlay {
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(isSelected ? Color.accentColor : Color.secondary.opacity(0.2), lineWidth: isSelected ? 3 : 0.5)
            }
            .overlay(alignment: .bottomTrailing) {
                if isHovering && source != nil {
                    Text("Source")
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .glassEffect(.regular, in: .capsule)
                        .padding(6)
                }
            }
            Text(item.sourceName ?? item.file)
                .font(.caption)
                .lineLimit(1)
                .truncationMode(.middle)
                .foregroundStyle(isSelected ? .primary : .secondary)
        }
        .contentShape(.rect)
        .onHover { inside in
            if inside && source == nil { source = library.sourceThumbnail(item) }
            withAnimation(.easeInOut(duration: 0.15)) { isHovering = inside }
        }
        .task(id: item.file) { map = library.thumbnail(item) }
        .help((item.sourcePath.map { "From \($0). " } ?? "") + "Double-click to use as a pose reference (⌥-double-click keeps the library open).")
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
