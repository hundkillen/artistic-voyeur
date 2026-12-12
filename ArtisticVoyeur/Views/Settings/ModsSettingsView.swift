import SwiftUI

/// Create, edit, duplicate, reorder and delete quick mods.
struct ModsSettingsView: View {
    @Environment(ModStore.self) private var store
    @State private var selection: QuickMod.ID?
    @State private var search = ""
    @State private var filterTab: ModTab.ID?
    @State private var confirmingDelete = false
    @State private var confirmingRestore = false
    @State private var showingDraft = false
    @State private var renaming: QuickMod.ID?
    @State private var renameText = ""

    var body: some View {
        @Bindable var store = store

        HStack(spacing: 0) {
            VStack(spacing: 0) {
                VStack(spacing: 6) {
                    Picker("Tab", selection: $filterTab) {
                        Text("All Mods").tag(ModTab.ID?.none)
                        if !store.tabs.isEmpty { Divider() }
                        ForEach(store.tabs) { tab in
                            Text(tab.name).tag(Optional(tab.id))
                        }
                    }
                    .labelsHidden()
                    HStack(spacing: 6) {
                        TextField("Search mods", text: $search, prompt: Text("Search"))
                            .textFieldStyle(.roundedBorder)
                        ModFilterMenus()
                    }
                }
                .padding(8)

                List(selection: $selection) {
                    ForEach(store.arrange(store.search(search, in: filterTab, limitedToSet: false))) { mod in
                        HStack(spacing: 8) {
                            ModIcon(mod: mod)
                                .foregroundStyle(mod.color)
                                .frame(width: 20)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(mod.name).lineLimit(1)
                                let tabNames = store.tabNames(for: mod.id)
                                if !tabNames.isEmpty {
                                    Text(tabNames.joined(separator: ", "))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                            }
                            Spacer(minLength: 4)
                            if store.isPinned(mod.id) {
                                Image(systemName: "pin.fill")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .accessibilityLabel("Pinned")
                            }
                            StarRating(rating: mod.rating, size: 9) { store.setRating($0, for: mod.id) }
                        }
                        .tag(mod.id)
                        .contextMenu {
                            Button(store.isPinned(mod.id) ? "Unpin" : "Pin to Top") { store.togglePin(mod.id) }
                            Button("Rename…") { renameText = mod.name; renaming = mod.id }
                            Button("Duplicate") { selection = store.duplicate(mod).id }
                            Button("Delete…", role: .destructive) {
                                selection = mod.id
                                confirmingDelete = true
                            }
                        }
                    }
                    .onMove(perform: search.isEmpty && filterTab == nil && store.sort == .manual && !store.isFiltering
                             ? { store.move(from: $0, to: $1) } : nil)
                }
                .listStyle(.sidebar)
                // Like Finder and Photos: 1–5 rate the selected mod, 0 clears.
                .onKeyPress(characters: CharacterSet(charactersIn: "012345")) { press in
                    guard let id = selection, let digit = Int(press.characters) else { return .ignored }
                    store.setRating(digit, for: id)
                    return .handled
                }
                .overlay {
                    if store.arrange(store.search(search, in: filterTab, limitedToSet: false)).isEmpty, !store.mods.isEmpty {
                        VStack(spacing: 8) {
                            Text("No mods match").foregroundStyle(.secondary)
                            Button("Clear Filters") {
                                search = ""
                                filterTab = nil
                                store.minRating = 0
                            }
                            .buttonStyle(.glass)
                            .controlSize(.small)
                        }
                    }
                }

                Divider()

                HStack(spacing: 2) {
                    Button {
                        selection = store.add(toTab: filterTab).id
                    } label: {
                        Image(systemName: "plus").frame(width: 22, height: 20)
                    }
                    .help("Add a mod")

                    Button {
                        confirmingDelete = true
                    } label: {
                        Image(systemName: "minus").frame(width: 22, height: 20)
                    }
                    .disabled(selection == nil)
                    .help("Delete the selected mod")

                    Button {
                        if let mod = store.mods.first(where: { $0.id == selection }) {
                            selection = store.duplicate(mod).id
                        }
                    } label: {
                        Image(systemName: "plus.square.on.square").frame(width: 22, height: 20)
                    }
                    .disabled(selection == nil)
                    .help("Duplicate the selected mod")

                    Spacer()

                    Menu {
                        Button("Import Mods…") {
                            if let id = ModImport.importWithPanel(into: store) { selection = id }
                        }
                        Button("Restore Starter Mods…") { confirmingRestore = true }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                    .menuIndicator(.hidden)
                    .fixedSize()
                }
                .buttonStyle(.borderless)
                .padding(8)

                Button {
                    showingDraft = true
                } label: {
                    Label("Help me make a mod", systemImage: "sparkles")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent)
                .padding([.horizontal, .bottom], 8)
            }
            .frame(width: 240)

            Divider()

            if let index = store.index(of: selection) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        ModEditorForm(mod: $store.mods[index])
                        TryModView(mod: store.mods[index])
                    }
                    .padding(20)
                }
                .id(store.mods[index].id)
            } else {
                ContentUnavailableView(
                    "Select a Mod",
                    systemImage: "wand.and.stars",
                    description: Text("Mods are presets that rewrite your prompts by their rules, like Black & White or Golden Hour.")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .clipShape(.rect(cornerRadius: 12))
        .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(.separator, lineWidth: 0.5) }
        .padding(20)
        .onAppear(perform: consumePendingSelection)
        .onChange(of: store.pendingSelection) { consumePendingSelection() }
        .confirmationDialog(
            "Delete \(store.mods.first { $0.id == selection }?.name ?? "this mod")?",
            isPresented: $confirmingDelete
        ) {
            Button("Delete", role: .destructive) {
                guard let id = selection else { return }
                let index = store.index(of: id) ?? 0
                store.remove(id: id)
                selection = store.mods.indices.contains(index) ? store.mods[index].id : store.mods.last?.id
            }
        } message: {
            Text("Prompts that already used it keep their text.")
        }
        .confirmationDialog("Restore the starter mods?", isPresented: $confirmingRestore) {
            Button("Restore Starter Mods") { store.restoreStarterMods() }
        } message: {
            Text("Missing starter mods are added back and edited ones are reset. Your own mods stay.")
        }
        .alert("Rename mod", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Name", text: $renameText)
            Button("Rename") { if let id = renaming { store.rename(id, to: renameText) }; renaming = nil }
            Button("Cancel", role: .cancel) { renaming = nil }
        }
        .sheet(isPresented: $showingDraft) {
            ModDraftSheet { added in
                if let filterTab { store.add(added.id, to: filterTab) }
                selection = added.id
            }
        }
    }

    private func consumePendingSelection() {
        if let pending = store.pendingSelection {
            selection = pending
            store.pendingSelection = nil
        } else if selection == nil {
            selection = store.mods.first?.id
        }
    }
}

/// The fields of a mod. Used in Settings and in the AI draft sheet.
struct ModEditorForm: View {
    @Binding var mod: QuickMod
    /// Tabs can only be edited for mods already in the library.
    var showsTabs = true
    @Environment(ModStore.self) private var store

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 14) {
                ModThumbnailWell(mod: mod)
                VStack(alignment: .leading, spacing: 6) {
                    TextField("Name", text: $mod.name, prompt: Text("Mod name"))
                        .font(.title3.weight(.semibold))
                        .textFieldStyle(.roundedBorder)
                        .help("Click to rename the mod")
                    TextField("Short description", text: $mod.summary, prompt: Text("Short description (shown on hover)"))
                        .textFieldStyle(.roundedBorder)
                    HStack(spacing: 8) {
                        StarRating(rating: mod.rating, size: 15) { mod.rating = $0 }
                        if showsTabs {
                            let isPinned = store.isPinned(mod.id)
                            Button { store.togglePin(mod.id) } label: {
                                Label(isPinned ? "Unpin" : "Pin to Top", systemImage: isPinned ? "pin.slash" : "pin")
                            }
                            .buttonStyle(.glass)
                            .controlSize(.small)
                            .help("Pinned mods are always first in Quick Mods, in every tab")
                        }
                        if mod.useCount > 0 {
                            Text("Used \(mod.useCount)×")
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                        }
                    }
                }
            }

            ProfileInfoSection(mod: $mod)

            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 12, verticalSpacing: 12) {
                GridRow {
                    Text("Icon").foregroundStyle(.secondary)
                    HStack {
                        TextField("Icon", text: $mod.icon, prompt: Text("SF Symbol name or emoji"))
                            .textFieldStyle(.roundedBorder)
                            .frame(maxWidth: 220)
                        Menu("Choose") {
                            ForEach(QuickMod.symbolChoices, id: \.self) { symbol in
                                Button { mod.icon = symbol } label: { Label(symbol, systemImage: symbol) }
                            }
                        }
                        .fixedSize()
                    }
                }
                GridRow {
                    Text("Use for").foregroundStyle(.secondary)
                    Picker("Use for", selection: $mod.kind) {
                        ForEach(ModKind.allCases) { kind in
                            Label(kind.title, systemImage: kind.symbol).tag(kind)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .fixedSize()
                    .help("Images: shown in the Mods tab. Video: shown in the Video tab. Both: in both.")
                }
                GridRow {
                    Text("Changes").foregroundStyle(.secondary)
                    ModAspectsField(mod: $mod)
                }
                GridRow {
                    Text("Pose").foregroundStyle(.secondary)
                    Toggle("May change pose and action", isOn: $mod.changesPose)
                        .help("On: the mod can replace the subject's pose, action and body orientation as its rules say. Off: rewrites keep the pose as it is.")
                }
                GridRow {
                    Text("Color").foregroundStyle(.secondary)
                    HStack(spacing: 8) {
                        ForEach(QuickMod.colorChoices, id: \.name) { choice in
                            Button {
                                mod.colorName = choice.name
                            } label: {
                                Circle()
                                    .fill(choice.color.gradient)
                                    .frame(width: 20, height: 20)
                                    .overlay {
                                        if mod.colorName == choice.name {
                                            Circle().strokeBorder(.primary, lineWidth: 2).padding(-4)
                                        }
                                    }
                            }
                            .buttonStyle(.plain)
                            .help(choice.name.capitalized)
                            .accessibilityLabel(choice.name.capitalized)
                            .accessibilityAddTraits(mod.colorName == choice.name ? .isSelected : [])
                        }
                    }
                }
                if showsTabs, !store.sets.isEmpty {
                    GridRow {
                        Text("Sets").foregroundStyle(.secondary)
                        FlowLayout(spacing: 6) {
                            ForEach(store.sets) { set in
                                let isIn = store.contains(mod.id, inSet: set.id)
                                Button {
                                    store.toggle(mod.id, inSet: set.id)
                                } label: {
                                    Label(set.name, systemImage: isIn ? "checkmark" : "plus")
                                        .font(.callout.weight(.medium))
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 4)
                                        .foregroundStyle(isIn ? Color.white : Color.primary)
                                }
                                .buttonStyle(.plain)
                                .glassEffect(isIn ? .regular.tint(.accentColor).interactive() : .regular.interactive(), in: .capsule)
                                .accessibilityAddTraits(isIn ? .isSelected : [])
                            }
                        }
                    }
                }
                if showsTabs {
                    GridRow {
                        Text("Tabs").foregroundStyle(.secondary)
                        if store.tabs.isEmpty {
                            Text("No tabs yet. Add one with + above the Quick Mods.")
                                .font(.callout)
                                .foregroundStyle(.tertiary)
                        } else {
                            FlowLayout(spacing: 6) {
                                ForEach(store.tabs) { tab in
                                    let isIn = store.contains(mod.id, in: tab.id)
                                    Button {
                                        store.toggle(mod.id, in: tab.id)
                                    } label: {
                                        Label(tab.name, systemImage: isIn ? "checkmark" : "plus")
                                            .font(.callout.weight(.medium))
                                            .padding(.horizontal, 10)
                                            .padding(.vertical, 4)
                                            .foregroundStyle(isIn ? Color.white : Color.primary)
                                    }
                                    .buttonStyle(.plain)
                                    .glassEffect(isIn ? .regular.tint(.accentColor).interactive() : .regular.interactive(), in: .capsule)
                                    .accessibilityAddTraits(isIn ? .isSelected : [])
                                }
                            }
                        }
                    }
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Rules")
                    .font(.headline)
                Text("Plain-language instructions for how this mod changes a prompt. The AI weaves them in and removes anything that conflicts.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                TextEditor(text: $mod.rules)
                    .font(.body)
                    .scrollContentBackground(.hidden)
                    .padding(8)
                    .frame(minHeight: 150)
                    .background(.background, in: .rect(cornerRadius: 10))
                    .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(.separator, lineWidth: 0.5) }
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Strength")
                    .font(.headline)
                Picker("Strength", selection: $mod.strength) {
                    ForEach(1...5, id: \.self) { Text(QuickMod.strengthName($0)).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                Text("How hard the rules are applied. Also in the mod's right-click menu.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Speed")
                    .font(.headline)
                Picker("Speed", selection: $mod.speed) {
                    Text("Default").tag(ResponseSpeed?.none)
                    ForEach(ResponseSpeed.allCases) { Text($0.title).tag(ResponseSpeed?.some($0)) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                Text(mod.speed.map { $0.hint(for: .xAI) + " Overrides the speed under Analyze for this mod." }
                     ?? "Follows the speed picked under Analyze. Pick one to always run this mod at that speed.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            ModChoicesEditor(mod: $mod)

            ModAskAIBar(mod: $mod)
        }
    }
}

/// "Try on current prompt": previews a mod on one of the current prompts without changing it.
struct TryModView: View {
    let mod: QuickMod
    @Environment(AnalysisController.self) private var controller
    @Environment(TargetStore.self) private var targets
    @Environment(SettingsStore.self) private var settings
    @State private var cardID: PromptResult.ID?
    @State private var preview: PromptResult?
    @State private var errorText: String?
    @State private var isRunning = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Try on current prompt")
                .font(.headline)

            if controller.results.isEmpty {
                Text("Analyze an image first, then you can preview this mod on one of its prompts here.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } else {
                HStack {
                    Picker("Prompt", selection: $cardID) {
                        ForEach(controller.results) { result in
                            Text(result.targetName).tag(Optional(result.id))
                        }
                    }
                    .frame(maxWidth: 260)
                    Button {
                        run()
                    } label: {
                        Label("Try It", systemImage: "play.fill")
                    }
                    .buttonStyle(.glass)
                    .disabled(isRunning || mod.rules.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    if isRunning { ProgressView().controlSize(.small) }
                }

                if let errorText {
                    Label(errorText, systemImage: "exclamationmark.triangle.fill")
                        .font(.callout)
                        .foregroundStyle(.orange)
                }

                if let preview, let before = controller.results.first(where: { $0.id == cardID }) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Before").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        PromptText(text: before.prompt).frame(maxHeight: 120)
                        Text("After").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        PromptText(text: preview.prompt).frame(maxHeight: 160)
                        Text("Preview only. Nothing was changed.")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                    }
                }
            }
        }
        .onAppear { if cardID == nil { cardID = controller.results.first?.id } }
        .onChange(of: cardID) { preview = nil }
    }

    private func run() {
        guard let card = controller.results.first(where: { $0.id == cardID }) else { return }
        isRunning = true
        errorText = nil
        preview = nil
        Task {
            defer { isRunning = false }
            do {
                preview = try await controller.preview(mod, on: card, targets: targets.targets, settings: settings)
            } catch {
                let presented = PresentedError(error)
                errorText = [presented.title, presented.suggestion].compactMap { $0 }.joined(separator: ". ")
            }
        }
    }
}

/// Clickable 1–5 stars. Clicking the current rating clears it.
struct StarRating: View {
    let rating: Int
    var size: CGFloat = 12
    var onChange: (Int) -> Void

    var body: some View {
        HStack(spacing: size * 0.25) {
            ForEach(1...5, id: \.self) { star in
                Button {
                    onChange(star == rating ? 0 : star)
                } label: {
                    Image(systemName: star <= rating ? "star.fill" : "star")
                        .font(.system(size: size))
                        .foregroundStyle(star <= rating ? Color.yellow : Color.secondary.opacity(0.5))
                }
                .buttonStyle(.plain)
                .help(star == rating ? "Clear rating" : "\(star) star\(star == 1 ? "" : "s")")
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(rating == 0 ? "Not rated" : "\(rating) of 5 stars")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: onChange(min(rating + 1, 5))
            case .decrement: onChange(max(rating - 1, 0))
            @unknown default: break
            }
        }
    }
}

/// The "Choices" part of the mod editor: variants to pick from, an own field, and when to ask.
private struct ModChoicesEditor: View {
    @Binding var mod: QuickMod
    @State private var expanded = false
    @State private var newOption = ""

    var body: some View {
        DisclosureGroup(isExpanded: $expanded) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Variants you pick from when the mod runs, e.g. cartoon styles or film stocks.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                ForEach(Array(mod.options.enumerated()), id: \.offset) { index, _ in
                    HStack(spacing: 8) {
                        TextField("Option", text: Binding(
                            get: { mod.options.indices.contains(index) ? mod.options[index] : "" },
                            set: { if mod.options.indices.contains(index) { mod.options[index] = $0 } }
                        ))
                        .textFieldStyle(.roundedBorder)
                        Button {
                            mod.options.remove(at: index)
                        } label: {
                            Image(systemName: "minus.circle.fill")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .help("Remove this option")
                        .accessibilityLabel("Remove \(mod.options.indices.contains(index) ? mod.options[index] : "option")")
                    }
                }

                HStack(spacing: 8) {
                    TextField("New option", text: $newOption, prompt: Text("Add an option"))
                        .textFieldStyle(.roundedBorder)
                        .onSubmit(addOption)
                    Button("Add", action: addOption)
                        .buttonStyle(.glass)
                        .disabled(newOption.trimmingCharacters(in: .whitespaces).isEmpty)
                }

                Toggle("Own field (type a variant that isn't listed)", isOn: $mod.allowCustomOption)
                Toggle("Allow picking several (tick variants and apply them together)", isOn: $mod.allowsMultiple)
                    // Picking several needs the picker to show, so it asks every time.
                    .onChange(of: mod.allowsMultiple) { _, on in if on { mod.askMode = .always } }

                VStack(alignment: .leading, spacing: 6) {
                    Picker("Ask", selection: $mod.askMode) {
                        ForEach(ModAskMode.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    Text(askNote)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.top, 8)
        } label: {
            HStack(spacing: 6) {
                Text("Choices").font(.headline)
                if mod.hasOptions {
                    Text("\(mod.options.count)")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1)
                        .background(.quaternary, in: .capsule)
                }
            }
        }
        .onAppear { expanded = mod.hasOptions }
    }

    private var askNote: String {
        switch mod.askMode {
        case .always: "Asks which variant every time you click the mod."
        case .auto: "The AI asks only when the answer really changes the result and can't be guessed."
        case .never: "Never asks; the AI picks the variant that fits each prompt."
        }
    }

    private func addOption() {
        let text = newOption.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !mod.options.contains(text) else { return }
        mod.options.append(text)
        newOption = ""
    }
}

/// The mod's icon, or its thumbnail: paste (from the menu), drop or choose a picture.
/// Pictures stay on this Mac.
struct ModThumbnailWell: View {
    let mod: QuickMod
    @State private var thumbnails = ModThumbnails.shared
    @State private var isTargeted = false
    @State private var isChoosing = false
    @State private var failed = false

    private var hasThumbnail: Bool { thumbnails.has(mod.id) }

    var body: some View {
        VStack(spacing: 6) {
            ZStack {
                if hasThumbnail {
                    ModIcon(mod: mod, size: 64)
                } else {
                    ModIcon(mod: mod)
                        .font(.system(size: 28))
                        .foregroundStyle(mod.color)
                        .frame(width: 64, height: 64)
                        .glassEffect(.regular.tint(mod.color.opacity(0.25)), in: .circle)
                }
            }
            .overlay {
                Circle()
                    .strokeBorder(isTargeted ? Color.accentColor : .clear, lineWidth: 2.5)
                    .padding(-3)
            }
            .contentShape(.circle)
            .onDrop(of: ImageImporter.dropTypes, isTargeted: $isTargeted) { providers in
                let id = mod.id
                Task {
                    guard let source = await ImageImporter.source(from: providers) else { failed = true; return }
                    failed = !set(source, for: id)
                }
                return true
            }
            .contextMenu { menuItems }
            .help("Drop or paste a picture to use as this mod's thumbnail")
            .accessibilityLabel(hasThumbnail ? "Thumbnail" : "Icon")

            Menu {
                menuItems
            } label: {
                Text(hasThumbnail ? "Thumbnail" : "Add Picture")
                    .font(.caption)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .foregroundStyle(failed ? Color.orange : Color.secondary)
            .help(failed ? "That couldn't be read as an image" : "Use a picture instead of the icon")
        }
        .fileImporter(isPresented: $isChoosing, allowedContentTypes: [.image]) { result in
            if case .success(let url) = result { failed = !set(.file(url), for: mod.id) }
        }
    }

    @ViewBuilder
    private var menuItems: some View {
        Button("Paste Picture") { failed = !thumbnails.paste(for: mod.id) }
            .disabled(!ModThumbnails.clipboardHasImage)
        Button("Choose Picture…") { isChoosing = true }
        if hasThumbnail {
            Divider()
            Button("Remove Picture", role: .destructive) { thumbnails.remove(mod.id) }
        }
    }

    private func set(_ source: ImageImporter.Source, for id: UUID) -> Bool {
        switch source {
        case .data(let data, _):
            return thumbnails.set(data, for: id)
        case .file(let url):
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            guard let image = NSImage(contentsOf: url) else { return false }
            return thumbnails.set(image, for: id)
        }
    }
}

/// "Changes only": the aspects a mod may change (everything else in a prompt is locked), picked with the
/// same chips as when a mod is made. None = the mod isn't limited (hand-written and older mods).
struct ModAspectsField: View {
    @Binding var mod: QuickMod
    @State private var isPicking = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Text(mod.aspects.isEmpty ? "Anything (not limited)" : mod.aspects.joined(separator: ", "))
                    .lineLimit(2)
                    .foregroundStyle(mod.aspects.isEmpty ? .secondary : .primary)
                Button(mod.aspects.isEmpty ? "Limit…" : "Edit…") { isPicking = true }
                    .buttonStyle(.glass)
                    .controlSize(.small)
                    .popover(isPresented: $isPicking, arrowEdge: .bottom) {
                        picker
                    }
            }
            Text(mod.aspects.isEmpty
                 ? "Limit the mod to some aspects to lock everything else (pose, camera angle, subject…)."
                 : "Only these change. Everything else in a prompt stays exactly as it is.")
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
    }

    private var picker: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("This mod changes only")
                .font(.headline)
            AspectChips(selection: Binding(
                get: { Set(mod.aspects) },
                set: { newValue in
                    mod.aspects = AspectChips.ordered(newValue)
                    mod.changesPose = PromptBuilder.touchesPose(mod.aspects)
                }
            ))
            HStack {
                Button("Not Limited") {
                    mod.aspects = []
                    isPicking = false
                }
                .disabled(mod.aspects.isEmpty)
                Spacer()
                Button("Done") { isPicking = false }
                    .buttonStyle(.glassProminent)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(18)
        .frame(width: 560)
    }
}
