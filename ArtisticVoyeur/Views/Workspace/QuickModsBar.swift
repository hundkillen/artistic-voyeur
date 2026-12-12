import AppKit
import SwiftUI

/// Mod tabs and glass chips. One click on a chip rewrites all prompts of the bar's kind with that mod.
struct QuickModsBar: View {
    /// Image prompts (Mods tab) or video prompts (Video tab).
    var scope: AnalysisController.CardKind = .image
    /// How tall the chip area may grow before it scrolls.
    var maxListHeight: CGFloat = 260
    @Environment(AnalysisController.self) private var controller
    @Environment(ModStore.self) private var mods
    @Environment(TargetStore.self) private var targets
    @Environment(SettingsStore.self) private var settings
    @Environment(\.openSettings) private var openSettings
    @AppStorage(SettingsTab.storageKey) private var settingsTab: SettingsTab = .providers
    @State private var showingDraft = false
    @State private var showingCamera = false
    @State private var showingProfile = false
    private var research: ProfileResearch { ProfileResearch.shared }
    @State private var query = ""
    /// Chips or a gallery of larger tiles (thumbnails), remembered separately for the Mods and Video tabs.
    @AppStorage("modGalleryImage") private var galleryImage = false
    @AppStorage("modGalleryVideo") private var galleryVideo = false

    private var isGallery: Binding<Bool> { scope == .video ? $galleryVideo : $galleryImage }

    var body: some View {
        let visible = mods.visibleMods(query: query, for: scope)
        let pinned = mods.pinnedMods(query: query, for: scope)
        // Nothing found, or the star filter hides everything but the pinned mods.
        let filtersHideAll = visible.isEmpty && (mods.isFiltering || !query.isEmpty)
            && (pinned.isEmpty || mods.tabMods(query: query, for: scope).contains { !mods.isPinned($0.id) })
        let tabIsEmpty = visible.isEmpty && mods.tabMods(for: scope).isEmpty

        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 10) {
                Label("Quick Mods", systemImage: "wand.and.stars")
                    .font(.headline)
                ModSetMenu()
                Text(statusText)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 8)
                if controller.applyingMod != nil {
                    Button("Stop") { controller.cancelAnalysis() }
                        .buttonStyle(.glass)
                        .controlSize(.small)
                }
                Button {
                    showingCamera = true
                } label: {
                    Label("Camera…", systemImage: "camera.viewfinder")
                }
                .buttonStyle(.glass)
                .controlSize(.small)
                .disabled(controller.isBusy)
                .help("Change the camera angle of every prompt")
                .sheet(isPresented: $showingCamera) { CameraSheet() }
                Toggle(isOn: Binding(get: { mods.stackMode }, set: { mods.stackMode = $0 })) {
                    Label("Stack", systemImage: "square.stack.3d.up")
                }
                .toggleStyle(.button)
                .buttonStyle(.glass)
                .controlSize(.small)
                .help("Stack mode: clicking mods queues them to apply together, in order (or ⌘-click any mod)")
                TextField("Search mods", text: $query, prompt: Text("Search mods"))
                    .textFieldStyle(.roundedBorder)
                    .controlSize(.small)
                    .frame(width: 160)
                ModFilterMenus()
                Picker("View", selection: isGallery) {
                    Image(systemName: "capsule").tag(false).help("Chips")
                    Image(systemName: "square.grid.2x2").tag(true).help("Gallery: larger tiles with thumbnails")
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .controlSize(.small)
                .fixedSize()
                .help("Show mods as chips or as a gallery")
                .accessibilityLabel("Mod view")
            }

            ModTabBar()

            if !mods.stack.isEmpty {
                ModStackTray(scope: scope)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }

            ScrollView(.vertical) {
                GlassEffectContainer(spacing: 8) {
                  VStack(alignment: .leading, spacing: 0) {
                    // Pinned mods stay first, in every tab and with any sort order.
                    if !pinned.isEmpty {
                        if isGallery.wrappedValue {
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 120, maximum: 150), spacing: 10)], spacing: 10) {
                                ForEach(pinned) { mod in PinnedSlot(mod: mod, tile: true) { chip(mod, tile: true) } }
                            }
                        } else {
                            FlowLayout(spacing: 8) {
                                ForEach(pinned) { mod in PinnedSlot(mod: mod, tile: false) { chip(mod, tile: false) } }
                            }
                            .padding(.vertical, 2)
                        }
                        Divider().padding(.vertical, 8)
                    }
                    if isGallery.wrappedValue, !visible.isEmpty {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 120, maximum: 150), spacing: 10)], spacing: 10) {
                            ForEach(visible) { mod in chip(mod, tile: true) }
                        }
                        .padding(.bottom, 6)
                    }
                    FlowLayout(spacing: 8) {
                        if !isGallery.wrappedValue {
                            ForEach(visible) { mod in chip(mod, tile: false) }
                        }

                        if filtersHideAll {
                            HStack(spacing: 10) {
                                Text("No mods match")
                                    .foregroundStyle(.secondary)
                                Button("Clear Filters") {
                                    query = ""
                                    mods.minRating = 0
                                }
                                .buttonStyle(.glass)
                                .controlSize(.small)
                            }
                            .padding(.vertical, 4)
                        } else if let tab = mods.selectedTab, tabIsEmpty {
                            EmptyTabHint(tabName: tab.name)
                        } else if let set = mods.selectedSet, mods.selectedTab == nil, tabIsEmpty {
                            Text("“\(set.name)” is empty. Make a mod below and it joins this set, or add existing mods: choose All Mods, then right-click a mod → Sets.")
                                .foregroundStyle(.secondary)
                                .padding(.vertical, 4)
                        }

                    Button {
                        showingDraft = true
                    } label: {
                        Label("Help me make a mod", systemImage: "sparkles")
                            .font(.body.weight(.medium))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                    }
                    .buttonStyle(.plain)
                    .glassEffect(.regular.interactive(), in: .capsule)

                    Button {
                        controller.styleSeed = StyleSeed()
                    } label: {
                        Label("Style from Images", systemImage: "photo.stack")
                            .font(.body.weight(.medium))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                    }
                    .buttonStyle(.plain)
                    .glassEffect(.regular.interactive(), in: .capsule)
                    .help("Make a mod from the shared look of 3 to 20 images: from web pages, files or History")

                    Button {
                        showingProfile = true
                    } label: {
                        Label("Photographer or Style", systemImage: "camera.aperture")
                            .font(.body.weight(.medium))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                    }
                    .buttonStyle(.plain)
                    .glassEffect(.regular.interactive(), in: .capsule)
                    .help("Add a photographer's or style's look: researched online the first time, then saved and editable")

                    Button {
                        edit(nil)
                    } label: {
                        Label("Manage Mods…", systemImage: "slider.horizontal.3")
                            .font(.body.weight(.medium))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                    }
                    .buttonStyle(.plain)
                    .glassEffect(.regular.interactive(), in: .capsule)
                    }
                    .padding(.vertical, 2)
                  }
                }
            }
            // Wraps freely; past a few rows it scrolls instead of growing forever.
            .frame(maxHeight: isGallery.wrappedValue ? max(maxListHeight, 520) : maxListHeight)
            .fixedSize(horizontal: false, vertical: true)
            .scrollBounceBehavior(.basedOnSize)
        }
        .padding(16)
        .background(.regularMaterial.opacity(0.6), in: .rect(cornerRadius: 22))
        .sheet(isPresented: $showingProfile) { ProfileAddSheet() }
        .alert(
            research.pending.map { "Research \($0.profile?.subject ?? $0.name) online?" } ?? "",
            isPresented: Binding(get: { research.pending != nil }, set: { if !$0 { research.pending = nil } }),
            presenting: research.pending
        ) { mod in
            Button("Research") { research.run(mod, store: mods, controller: controller, settings: settings) }
            Button("Cancel", role: .cancel) { research.pending = nil }
        } message: { mod in
            Text("\(mod.needsResearch ? "This is the first time \(mod.name) is used." : "This replaces the current text of \(mod.name).") One AI call with web search looks up the \(mod.profile?.kind == .photographer ? "photographer's" : "style's") light, color, film and lens (\(research.estimate(settings: settings))). The result is saved on this Mac, used without going online next time, and you can edit it.")
        }
        .sheet(isPresented: $showingDraft) {
            ModDraftSheet { added in
                if let tab = mods.selectedTabID { mods.add(added.id, to: tab) }
                // Drafted from the Video tab: a video mod.
                if scope == .video, let i = mods.index(of: added.id), mods.mods[i].kind == .image { mods.mods[i].kind = .video }
            }
        }
    }

    private func chip(_ mod: QuickMod, tile: Bool) -> some View {
        ModChip(mod: mod, tile: tile) {
            // ⌘-click or Stack mode queues the mod instead of applying it.
            if mods.stackMode || NSEvent.modifierFlags.contains(.command) {
                withAnimation(.snappy) { mods.toggleInStack(mod.id) }
            } else if mod.needsResearch {
                guard !research.isWorking(mod.id) else { return }
                let ids = scopeIDs
                research.ask(mod) { researched in
                    mods.recordUse(researched.id)
                    controller.apply(researched, to: ids, targets: targets.targets, settings: settings)
                }
            } else {
                mods.recordUse(mod.id)
                controller.apply(mod, to: scopeIDs, targets: targets.targets, settings: settings)
            }
        } onEdit: {
            edit(mod.id)
        } onChoice: { choice in
            mods.recordUse(mod.id)
            controller.apply(mod.with(choice: choice), to: scopeIDs, targets: targets.targets, settings: settings)
        } onChoices: { choices in
            mods.recordUse(mod.id)
            controller.apply(mod.with(choices: choices), to: scopeIDs, targets: targets.targets, settings: settings)
        }
        .disabled(controller.isBusy)
    }

    /// The cards a mod click rewrites: the image prompts (Mods tab) or the video prompts (Video tab).
    private var scopeIDs: Set<PromptResult.ID> { controller.cardIDs(scope, in: targets.targets) }

    private var statusText: String {
        if let researching = mods.mods.first(where: { research.isWorking($0.id) }) {
            return "Researching \(researching.name) online…"
        }
        if let applying = controller.applyingMod {
            let who = controller.workingWith.map { " with \($0.displayName)" } ?? ""
            return "Applying \(applying.name)\(who)…"
        }
        if mods.stackMode { return "Stack mode: click mods to queue them, then Apply Stack." }
        return scope == .video
            ? "Click a mod to rewrite every video prompt. ⌘-click to stack several."
            : "Click a mod to rewrite every image prompt. ⌘-click to stack several."
    }

    private func edit(_ id: QuickMod.ID?) {
        mods.pendingSelection = id
        settingsTab = .mods
        openSettings()
    }
}

/// "All", the user's tabs and "+". Tabs accept dropped mods and can be dragged to reorder.
struct ModTabBar: View {
    @Environment(ModStore.self) private var mods
    @State private var renamingID: ModTab.ID?
    @State private var draftName = ""
    @State private var confirmingDelete: ModTab?
    @FocusState private var nameFocused: Bool

    var body: some View {
        @Bindable var mods = mods

        ScrollView(.horizontal, showsIndicators: false) {
            GlassEffectContainer(spacing: 6) {
                HStack(spacing: 6) {
                    TabPill(title: "All", count: mods.modsInSelectedSet.count, isSelected: mods.selectedTabID == nil) {
                        mods.selectedTabID = nil
                    }
                    .help("Every mod")

                    ForEach(mods.visibleTabs) { tab in
                        if renamingID == tab.id {
                            TextField("Tab name", text: $draftName)
                                .textFieldStyle(.plain)
                                .font(.callout.weight(.semibold))
                                .frame(width: max(80, CGFloat(draftName.count) * 8 + 24))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .glassEffect(.regular.tint(Color.accentColor.opacity(0.25)), in: .capsule)
                                .focused($nameFocused)
                                .onSubmit { commitRename() }
                                .onExitCommand { renamingID = nil }
                        } else {
                            DroppableTab(tab: tab) {
                                mods.selectedTabID = tab.id
                            }
                            .contextMenu {
                                Button("Rename…") { startRename(tab) }
                                Divider()
                                Button("Delete Tab…", role: .destructive) { confirmingDelete = tab }
                            }
                            .simultaneousGesture(TapGesture(count: 2).onEnded { startRename(tab) })
                        }
                    }

                    Button {
                        let tab = mods.addTab()
                        mods.selectedTabID = tab.id
                        startRename(tab)
                    } label: {
                        Image(systemName: "plus")
                            .font(.callout.weight(.semibold))
                            .frame(width: 28, height: 28)
                    }
                    .buttonStyle(.plain)
                    .glassEffect(.regular.interactive(), in: .circle)
                    .help("New tab")
                    // Dropping a tab on "+" moves it to the end.
                    .dropDestination(for: String.self) { items, _ in
                        guard let payload = items.first, payload.hasPrefix("tab:"),
                              let id = UUID(uuidString: String(payload.dropFirst(4))) else { return false }
                        withAnimation(.snappy) { mods.moveTabToEnd(id) }
                        return true
                    }
                }
                .padding(.vertical, 2)
            }
        }
        .scrollClipDisabled()
        .onChange(of: nameFocused) { _, focused in
            if !focused, renamingID != nil { commitRename() }
        }
        .confirmationDialog(
            "Delete the tab “\(confirmingDelete?.name ?? "")”?",
            isPresented: Binding(get: { confirmingDelete != nil }, set: { if !$0 { confirmingDelete = nil } })
        ) {
            Button("Delete Tab", role: .destructive) {
                if let tab = confirmingDelete { withAnimation(.snappy) { mods.deleteTab(tab.id) } }
                confirmingDelete = nil
            }
        } message: {
            Text("Only the tab is deleted. Its mods stay in All.")
        }
    }

    private func startRename(_ tab: ModTab) {
        draftName = tab.name
        renamingID = tab.id
        DispatchQueue.main.async { nameFocused = true }
    }

    private func commitRename() {
        guard let id = renamingID else { return }
        mods.renameTab(id, to: draftName)
        renamingID = nil
    }
}

/// A user tab: selectable, draggable (to reorder) and a drop target for mods.
private struct DroppableTab: View {
    let tab: ModTab
    var select: () -> Void
    @Environment(ModStore.self) private var mods
    @State private var isTargeted = false

    var body: some View {
        TabPill(
            title: tab.name, count: mods.count(in: tab),
            isSelected: mods.selectedTabID == tab.id, isDropTarget: isTargeted, action: select
        )
        .draggable("tab:\(tab.id.uuidString)") {
            Text(tab.name)
                .font(.callout.weight(.semibold))
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(.regularMaterial, in: .capsule)
        }
        .dropDestination(for: String.self) { items, _ in
            guard let payload = items.first else { return false }
            return withAnimation(.snappy) { mods.handleDrop(payload, onto: tab.id) }
        } isTargeted: { isTargeted = $0 }
        .help("Drag mods here to add them to \(tab.name)")
    }
}

/// One tab as a glass capsule.
private struct TabPill: View {
    let title: String
    let count: Int
    let isSelected: Bool
    var isDropTarget = false
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Text(title)
                Text("\(count)")
                    .monospacedDigit()
                    .foregroundStyle(isSelected ? Color.white.opacity(0.8) : Color.secondary)
            }
            .font(.callout.weight(.semibold))
            .foregroundStyle(isSelected ? Color.white : Color.primary)
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .glassEffect(
            isSelected || isDropTarget ? .regular.tint(Color.accentColor.opacity(isDropTarget ? 0.55 : 1)).interactive() : .regular.interactive(),
            in: .capsule
        )
        .overlay {
            if isDropTarget {
                Capsule().strokeBorder(Color.accentColor, lineWidth: 2)
            }
        }
        .scaleEffect(isDropTarget ? 1.08 : 1)
        .animation(.spring(duration: 0.25), value: isDropTarget)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// Shown in an empty tab.
private struct EmptyTabHint: View {
    let tabName: String

    var body: some View {
        Label("Drag mods here from All, or right-click a mod → Add to Tab", systemImage: "arrow.down.to.line")
            .font(.callout)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .overlay {
                Capsule().strokeBorder(.secondary.opacity(0.4), style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
            }
            .accessibilityLabel("\(tabName) is empty. Drag mods here.")
    }
}

/// A pinned mod's place in the bar: drop another pinned mod on it to change the order.
private struct PinnedSlot<Content: View>: View {
    let mod: QuickMod
    let tile: Bool
    @ViewBuilder var content: Content
    @Environment(ModStore.self) private var mods
    @State private var isTargeted = false

    var body: some View {
        content
            .overlay {
                if isTargeted {
                    (tile ? AnyShape(.rect(cornerRadius: 18)) : AnyShape(.capsule)).stroke(Color.accentColor, lineWidth: 2)
                }
            }
            .dropDestination(for: String.self) { items, _ in
                guard let payload = items.first, payload.hasPrefix("mod:"),
                      let id = UUID(uuidString: String(payload.dropFirst(4))) else { return false }
                return withAnimation(.snappy) { mods.movePin(id, to: mod.id) }
            } isTargeted: { isTargeted = $0 }
    }
}

/// One mod as a glass chip tinted with its color. Drag it onto a tab to sort it.
struct ModChip: View {
    let mod: QuickMod
    var action: () -> Void
    var onEdit: () -> Void
    /// For "Always ask" mods: the picked variant (nil = let the AI choose).
    var onChoice: ((String?) -> Void)?
    /// For multi-pick mods: the ticked variants ([] = let the AI choose).
    var onChoices: (([String]) -> Void)?
    @Environment(ModStore.self) private var mods

    init(mod: QuickMod, tile: Bool = false, action: @escaping () -> Void, onEdit: @escaping () -> Void,
         onChoice: ((String?) -> Void)? = nil, onChoices: (([String]) -> Void)? = nil) {
        self.mod = mod
        self.tile = tile
        self.action = action
        self.onEdit = onEdit
        self.onChoice = onChoice
        self.onChoices = onChoices
    }

    /// Gallery tile (picture on top, name below) instead of a chip.
    let tile: Bool

    @State private var isRenaming = false
    @State private var showingChoices = false
    @State private var renameText = ""

    /// Photographer and style mods: being researched, failed, or not researched yet.
    private enum ResearchState { case working, failed, pending }

    private var researchState: ResearchState? {
        guard mod.profile != nil else { return nil }
        if ProfileResearch.shared.isWorking(mod.id) { return .working }
        guard mod.needsResearch else { return nil }
        return ProfileResearch.shared.hasFailed(mod.id) ? .failed : .pending
    }

    /// The mod's icon, or a spinner or warning while its profile isn't ready.
    @ViewBuilder
    private func stateIcon(size: CGFloat?) -> some View {
        switch researchState {
        case .working:
            ProgressView().controlSize(size == nil ? .small : .regular)
                .accessibilityLabel("Researching")
        case .failed:
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
                .accessibilityLabel("Not researched")
        default:
            ModIcon(mod: mod).foregroundStyle(mod.color)
        }
    }

    private var researchLabel: String? {
        switch researchState {
        case .working: "Researching…"
        case .failed: "Not researched"
        case .pending: "Not researched yet"
        case nil: nil
        }
    }

    private var stateHelp: String? {
        switch researchState {
        case .working: "Researching \(mod.name) online… It can be used when it's done."
        case .failed: "Not researched: the research didn't work. Click to try again."
        case .pending: "Not researched yet: it's looked up online (once) the first time you use it."
        case nil: nil
        }
    }

    var body: some View {
        withBehavior(AnyView(Button {
            let queues = mods.stackMode || NSEvent.modifierFlags.contains(.command)
            if onChoice != nil, mod.asksFirst, !queues { showingChoices = true } else { action() }
        } label: {
            if tile { tileLabel } else { chipLabel }
        }
        .buttonStyle(.plain)
        .disabled(researchState == .working)
        .opacity(researchState == .working ? 0.6 : 1)
        .glassEffect(.regular.tint(mod.color.opacity(0.22)).interactive(),
                     in: tile ? AnyShape(.rect(cornerRadius: 18)) : AnyShape(.capsule))))
    }

    private var tileLabel: some View {
        VStack(spacing: 6) {
            ZStack(alignment: .topTrailing) {
                Group {
                    if researchState == .working || researchState == .failed {
                        stateIcon(size: 34)
                            .font(.system(size: 34))
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(mod.color.opacity(0.14))
                    } else if let thumbnail = ModThumbnails.shared.image(for: mod.id) {
                        Image(nsImage: thumbnail)
                            .resizable()
                            .scaledToFill()
                    } else {
                        ModIcon(mod: mod)
                            .font(.system(size: 34))
                            .foregroundStyle(mod.color)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(mod.color.opacity(0.14))
                    }
                }
                .aspectRatio(1, contentMode: .fit)
                .frame(maxWidth: .infinity)
                .clipShape(.rect(cornerRadius: 12))

                if let position = mods.stack.firstIndex(of: mod.id) {
                    Text("\(position + 1)")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.white)
                        .frame(width: 22, height: 22)
                        .background(Color.accentColor, in: .circle)
                        .padding(5)
                }
            }
            Text(mod.name)
                .font(.callout.weight(.medium))
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
            if let label = researchLabel {
                Text(label)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(researchState == .failed ? Color.orange : Color.secondary)
            }
            markers
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
        }
        .padding(8)
        .contentShape(.rect(cornerRadius: 18))
    }

    /// Variants, strength, speed and rating, as small marks.
    private var markers: some View {
        HStack(spacing: 6) {
            if mods.isPinned(mod.id) {
                Image(systemName: "pin.fill").accessibilityLabel("Pinned")
            }
            if mod.hasOptions {
                Image(systemName: mod.allowsMultiple ? "chevron.down.2" : "chevron.down")
                    .accessibilityLabel(mod.allowsMultiple ? "Pick several variants" : "Has variants")
            }
            if !mod.strengthMark.isEmpty {
                Text(mod.strengthMark).foregroundStyle(mod.color)
                    .accessibilityLabel("Strength \(QuickMod.strengthName(mod.strength))")
            }
            if let speed = mod.speed {
                Image(systemName: speed.symbol).accessibilityLabel("Speed \(speed.title)")
            }
            if mod.rating > 0 {
                HStack(spacing: 1) {
                    Image(systemName: "star.fill").imageScale(.small)
                    Text("\(mod.rating)")
                }
                .accessibilityLabel("\(mod.rating) stars")
            }
        }
        .frame(minHeight: 12)
    }

    private var chipLabel: some View {
            HStack(spacing: 6) {
                if mods.isPinned(mod.id) {
                    Image(systemName: "pin.fill")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .accessibilityLabel("Pinned")
                }
                stateIcon(size: nil)
                Text(mod.name)
                if let label = researchLabel {
                    if researchState == .pending {
                        Image(systemName: "globe")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .accessibilityLabel(label)
                    } else {
                        Text(label)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(researchState == .failed ? Color.orange : Color.secondary)
                    }
                }
                if mod.hasOptions {
                    Image(systemName: mod.allowsMultiple ? "chevron.down.2" : "chevron.down")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .help(mod.allowsMultiple
                              ? "Pick several variants" + (mod.lastChoices.isEmpty ? "" : " · last: " + mod.lastChoices.joined(separator: " + "))
                              : mod.lastChoice.map { "Variants · last: \($0)" } ?? "Has variants to choose from")
                        .accessibilityLabel(mod.allowsMultiple ? "Pick several variants" : "Has variants")
                }
                if !mod.strengthMark.isEmpty {
                    Text(mod.strengthMark)
                        .font(.caption.weight(.bold))
                        .foregroundStyle(mod.color)
                        .accessibilityLabel("Strength \(QuickMod.strengthName(mod.strength))")
                }
                if let speed = mod.speed {
                    Image(systemName: speed.symbol)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .help("Runs at \(speed.title)")
                        .accessibilityLabel("Speed \(speed.title)")
                }
                if let position = mods.stack.firstIndex(of: mod.id) {
                    Text("\(position + 1)")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.white)
                        .frame(width: 18, height: 18)
                        .background(Color.accentColor, in: .circle)
                }
                if mod.rating > 0 {
                    // Subtle rating: a tiny star and the count.
                    HStack(spacing: 1) {
                        Image(systemName: "star.fill").imageScale(.small)
                        Text("\(mod.rating)")
                    }
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("\(mod.rating) stars")
                }
            }
            .font(.body.weight(.medium))
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .contentShape(.capsule)
    }

    /// Drag, choices popover, rename and the context menu: the same for chips and tiles.
    private func withBehavior(_ content: AnyView) -> some View {
        content
        .draggable("mod:\(mod.id.uuidString)") {
            Label { Text(mod.name) } icon: { ModIcon(mod: mod) }
                .font(.body.weight(.medium))
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(mod.color.opacity(0.3), in: .capsule)
        }
        .help(stateHelp ?? (mod.summary.isEmpty ? "Apply \(mod.name) to every prompt" : mod.summary))
        .popover(isPresented: $showingChoices, arrowEdge: .bottom) {
            ModChoicePicker(
                title: "Which \(mod.name)?",
                options: mod.options,
                allowsCustom: mod.allowCustomOption,
                lastChoice: mod.lastChoice,
                onPick: { choice in
                    showingChoices = false
                    if let choice { mods.setLastChoice(choice, for: mod.id) }
                    onChoice?(choice)
                },
                onCancel: { showingChoices = false },
                multiple: mod.allowsMultiple,
                preselected: mod.lastChoices,
                onPickMany: onChoices.map { pick in
                    { choices in
                        showingChoices = false
                        if !choices.isEmpty { mods.setLastChoices(choices, for: mod.id) }
                        pick(choices)
                    }
                }
            )
        }
        .alert("Rename mod", isPresented: $isRenaming) {
            TextField("Name", text: $renameText)
            Button("Rename") { mods.rename(mod.id, to: renameText) }
            Button("Cancel", role: .cancel) {}
        }
        .contextMenu {
            if mod.profile != nil {
                if researchState == .working {
                    Text("Researching \(mod.name)…")
                } else {
                    Button(mod.needsResearch ? "Research Online…" : "Research Again…", systemImage: "globe") {
                        ProfileResearch.shared.ask(mod)
                    }
                }
                Divider()
            }
            Button("Apply to All Prompts", action: action)
            Button(mods.stack.contains(mod.id) ? "Remove from Stack" : "Add to Stack") {
                withAnimation(.snappy) { mods.toggleInStack(mod.id) }
            }
            Button(mods.isPinned(mod.id) ? "Unpin" : "Pin to Top", systemImage: mods.isPinned(mod.id) ? "pin.slash" : "pin") {
                withAnimation(.snappy) { mods.togglePin(mod.id) }
            }
            Divider()
            StrengthMenu(modID: mod.id, strength: mod.strength)
            ModSpeedMenu(modID: mod.id, speed: mod.speed)
            RatingMenu(modID: mod.id, rating: mod.rating)
            Menu("Sets") {
                if mods.sets.isEmpty {
                    Text("No sets yet: make one in the set menu")
                }
                ForEach(mods.sets) { set in
                    Toggle(set.name, isOn: Binding(
                        get: { mods.contains(mod.id, inSet: set.id) },
                        set: { _ in withAnimation(.snappy) { mods.toggle(mod.id, inSet: set.id) } }
                    ))
                }
            }
            Menu("Add to Tab") {
                if mods.tabs.isEmpty {
                    Text("No tabs yet")
                }
                ForEach(mods.tabs) { tab in
                    Toggle(tab.name, isOn: Binding(
                        get: { mods.contains(mod.id, in: tab.id) },
                        set: { _ in mods.toggle(mod.id, in: tab.id) }
                    ))
                }
            }
            if let tab = mods.selectedTab, mods.contains(mod.id, in: tab.id) {
                Button("Remove from \(tab.name)") {
                    withAnimation(.snappy) { mods.remove(mod.id, from: tab.id) }
                }
            }
            Divider()
            Button("Paste Thumbnail") { ModThumbnails.shared.paste(for: mod.id) }
                .disabled(!ModThumbnails.clipboardHasImage)
            if ModThumbnails.shared.has(mod.id) {
                Button("Remove Thumbnail") { ModThumbnails.shared.remove(mod.id) }
            }
            Divider()
            Button("Rename…") { renameText = mod.name; isRenaming = true }
            Button("Edit Mod…", action: onEdit)
        }
    }
}

/// "Rating ▸" submenu: one to five stars, or clear.
struct RatingMenu: View {
    let modID: QuickMod.ID
    let rating: Int
    @Environment(ModStore.self) private var mods

    var body: some View {
        Menu("Rating") {
            ForEach(1...5, id: \.self) { stars in
                Toggle(String(repeating: "★", count: stars), isOn: Binding(
                    get: { rating == stars },
                    set: { _ in mods.setRating(stars, for: modID) }
                ))
            }
            Divider()
            Button("Clear Rating") { mods.setRating(0, for: modID) }
                .disabled(rating == 0)
        }
    }
}

/// Compact glass menus: star filter and sort order.
struct ModFilterMenus: View {
    @Environment(ModStore.self) private var mods

    var body: some View {
        @Bindable var mods = mods

        GlassEffectContainer(spacing: 6) {
            HStack(spacing: 6) {
                Menu {
                    Picker("Rating", selection: $mods.minRating) {
                        ForEach(RatingFilter.options, id: \.value) { option in
                            Text(option.title).tag(option.value)
                        }
                    }
                    .pickerStyle(.inline)
                } label: {
                    Label(RatingFilter.shortTitle(mods.minRating), systemImage: mods.isFiltering ? "star.fill" : "star")
                        .font(.callout.weight(.medium))
                }
                .menuStyle(.button)
                .buttonStyle(.glass)
                .controlSize(.small)
                .fixedSize()
                .help("Filter mods by rating")

                Menu {
                    Picker("Sort", selection: $mods.sort) {
                        ForEach(ModSort.allCases) { sort in
                            Text(sort.title).tag(sort)
                        }
                    }
                    .pickerStyle(.inline)
                } label: {
                    Label("Sort", systemImage: "arrow.up.arrow.down")
                        .font(.callout.weight(.medium))
                        .labelStyle(.iconOnly)
                }
                .menuStyle(.button)
                .buttonStyle(.glass)
                .controlSize(.small)
                .fixedSize()
                .help("Sort mods: \(mods.sort.title)")
            }
        }
    }
}

/// The queued mods, in order: drag to reorder, ✕ to remove, Suggest Order, Save as Mod, Apply Stack.
struct ModStackTray: View {
    var scope: AnalysisController.CardKind = .image
    @Environment(AnalysisController.self) private var controller
    @Environment(ModStore.self) private var mods
    @Environment(TargetStore.self) private var targets
    @Environment(SettingsStore.self) private var settings
    @State private var isSuggesting = false
    @State private var reason: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "square.stack.3d.up").foregroundStyle(.secondary)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(Array(mods.stackedMods.enumerated()), id: \.element.id) { index, mod in
                            if index > 0 {
                                Image(systemName: "arrow.right").font(.caption).foregroundStyle(.tertiary)
                            }
                            StackChip(mod: mod, position: index + 1)
                        }
                    }
                    .padding(.vertical, 2)
                }
                Spacer(minLength: 8)
                Button {
                    suggest()
                } label: {
                    if isSuggesting { ProgressView().controlSize(.mini) } else { Label("Suggest Order", systemImage: "sparkles") }
                }
                .disabled(mods.stack.count < 2 || isSuggesting)
                .help("Let the AI pick the best order (and say why)")
                Button {
                    if mods.saveStackAsMod() != nil {
                        controller.showToast(.init(message: "Stack saved as a mod", entryID: nil))
                    }
                } label: {
                    Label("Save as Mod", systemImage: "square.and.arrow.down")
                }
                .disabled(mods.stack.count < 2)
                .help("Save this combination as one reusable mod (a recipe)")
                Button("Clear") { withAnimation(.snappy) { mods.stack = []; reason = nil } }
                Button {
                    let stack = mods.stackedMods
                    // A photographer or style that hasn't been researched yet is researched first.
                    if let first = stack.first(where: \.needsResearch) {
                        ProfileResearch.shared.ask(first)
                        return
                    }
                    for mod in stack { mods.recordUse(mod.id) }
                    controller.applyStackAsking(stack, to: controller.cardIDs(scope, in: targets.targets), targets: targets.targets, settings: settings)
                } label: {
                    Label("Apply Stack", systemImage: "wand.and.stars")
                }
                .buttonStyle(.glassProminent)
                .disabled(controller.isBusy)
                .keyboardShortcut(.return, modifiers: [.command, .shift])
                .help("Apply all queued mods in this order, in one go (⇧⌘↩)")
            }
            .buttonStyle(.glass)
            .controlSize(.small)

            if let reason, !reason.isEmpty {
                Label(reason, systemImage: "lightbulb").font(.caption).foregroundStyle(.secondary)
            } else {
                Text("Later mods win when they clash. Drag to reorder.").font(.caption).foregroundStyle(.tertiary)
            }
        }
        .padding(12)
        .glassEffect(.regular, in: .rect(cornerRadius: 18))
    }

    private func suggest() {
        isSuggesting = true
        reason = nil
        Task {
            defer { isSuggesting = false }
            do {
                let (ordered, why) = try await controller.suggestOrder(for: mods.stackedMods, settings: settings)
                withAnimation(.snappy) { mods.stack = ordered.map(\.id) }
                reason = why
            } catch {
                reason = PresentedError(error).title
            }
        }
    }
}

/// One mod in the stack: draggable to reorder, ✕ to remove.
private struct StackChip: View {
    let mod: QuickMod
    let position: Int
    @Environment(ModStore.self) private var mods
    @State private var isTargeted = false

    var body: some View {
        HStack(spacing: 5) {
            Text("\(position)").font(.caption2.weight(.bold)).foregroundStyle(.secondary)
            ModIcon(mod: mod).foregroundStyle(mod.color)
            Text(mod.name).font(.callout.weight(.medium))
            Button {
                withAnimation(.snappy) { mods.toggleInStack(mod.id) }
            } label: {
                Image(systemName: "xmark").font(.caption2.weight(.bold))
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .glassEffect(.regular.tint(isTargeted ? Color.accentColor.opacity(0.4) : mod.color.opacity(0.18)).interactive(), in: .capsule)
        .draggable("stack:\(mod.id.uuidString)")
        .dropDestination(for: String.self) { items, _ in
            guard let payload = items.first, payload.hasPrefix("stack:"),
                  let id = UUID(uuidString: String(payload.dropFirst(6))) else { return false }
            withAnimation(.snappy) { mods.moveInStack(id, before: mod.id) }
            return true
        } isTargeted: { isTargeted = $0 }
    }
}

/// "Speed ▸" submenu: the mod's own speed, or Default (the picker under Analyze).
struct ModSpeedMenu: View {
    let modID: QuickMod.ID
    let speed: ResponseSpeed?
    @Environment(ModStore.self) private var mods

    var body: some View {
        Picker("Speed", selection: Binding(get: { speed }, set: { mods.setSpeed($0, for: modID) })) {
            Text("Default").tag(ResponseSpeed?.none)
            Divider()
            ForEach(ResponseSpeed.allCases) { Text($0.title).tag(ResponseSpeed?.some($0)) }
        }
        .pickerStyle(.menu)
    }
}

/// "Strength ▸" submenu: how hard a mod is applied, 1 to 5.
struct StrengthMenu: View {
    let modID: QuickMod.ID
    let strength: Int
    @Environment(ModStore.self) private var mods

    var body: some View {
        Picker("Strength", selection: Binding(get: { strength }, set: { mods.setStrength($0, for: modID) })) {
            ForEach(1...5, id: \.self) { value in
                Text("\(value) · \(QuickMod.strengthName(value))").tag(value)
            }
        }
        .pickerStyle(.menu)
    }
}
