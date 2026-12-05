import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// The Character Card tab: traits, hints, 3 options per field, export as a Character Card V2 PNG.
struct CharacterCardView: View {
    @Environment(AnalysisController.self) private var controller
    @Environment(TraitStore.self) private var traits
    @Environment(SettingsStore.self) private var settings

    @State private var newCustomTrait = ""
    @State private var newLibraryTrait = ""
    @State private var addingLibraryTrait = false
    @State private var renamingTrait: String?
    @State private var renameText = ""
    @State private var exportDocument: CardPNGDocument?
    @State private var showingSaveCharacter = false
    @State private var exportError: String?
    @State private var showingPrompt = false

    var body: some View {
        @Bindable var controller = controller

        VStack(alignment: .leading, spacing: 22) {
            if let label = controller.cardJobLabel {
                HStack(spacing: 12) {
                    ProgressView().controlSize(.small)
                    Text(label).font(.headline)
                    if let provider = controller.workingWith {
                        Text("with \(provider.displayName)").foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Stop") { controller.cancelAnalysis() }
                        .buttonStyle(.glass)
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 12)
                .glassEffect(.regular, in: .rect(cornerRadius: 18))
            } else if controller.isAnalyzing {
                Label("Analyzing the image first…", systemImage: "sparkles")
                    .foregroundStyle(.secondary)
            }

            if let error = controller.error, controller.errorSource == .card {
                ErrorBanner(error: error) { provider in
                    controller.retry(with: provider, settings: settings)
                } onDismiss: {
                    controller.error = nil
                }
            }

            includeTraitsSection
            customTraitsSection
            hintsAndGenerate

            if controller.card.hasGenerated {
                ForEach(CardField.allCases) { field in
                    CardFieldSection(field: field)
                }
                tagsAndDialogue
                exportBar
            }
        }
        .sheet(isPresented: $showingSaveCharacter) {
            CharactersSheet(prefill: .init(
                name: controller.card.text(.name),
                appearance: (controller.card.includedTraits + controller.card.customTraits).joined(separator: ", "),
                outfit: ""
            ))
        }
        .fileExporter(
            isPresented: Binding(get: { exportDocument != nil }, set: { if !$0 { exportDocument = nil } }),
            document: exportDocument,
            contentType: .png,
            defaultFilename: exportFileName
        ) { result in
            if case .failure(let error) = result { exportError = error.localizedDescription }
        }
        .sheet(isPresented: $showingPrompt) { CardPromptSheet() }
        .alert("Couldn't export the card", isPresented: Binding(get: { exportError != nil }, set: { if !$0 { exportError = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(exportError ?? "")
        }
    }

    // MARK: Include Traits

    private var includeTraitsSection: some View {
        CardSection(title: "Include Traits", subtitle: "Select for the bio") {
            HStack(spacing: 8) {
                Button {
                    controller.scanTraits(library: traits.traits, settings: settings)
                } label: {
                    Label("Scan Image", systemImage: "viewfinder")
                }
                .buttonStyle(.glassProminent)
                .disabled(controller.isBusy || traits.traits.isEmpty)
                .help("Tick the traits that clearly apply to the image")
                Button("Select All") { controller.card.includedTraits = traits.traits }
                Button("Deselect All") { controller.card.includedTraits = [] }
                    .disabled(controller.card.includedTraits.isEmpty)
            }
            .buttonStyle(.glass)
        } content: {
            GlassEffectContainer(spacing: 8) {
                FlowLayout(spacing: 8) {
                    ForEach(traits.traits, id: \.self) { trait in
                        if renamingTrait == trait {
                            TextField("Trait", text: $renameText)
                                .textFieldStyle(.roundedBorder)
                                .frame(width: 160)
                                .onSubmit { commitRename() }
                                .onExitCommand { renamingTrait = nil }
                        } else {
                            TraitChip(title: trait, isOn: controller.card.includedTraits.contains(trait)) {
                                toggle(trait)
                            }
                            .contextMenu {
                                Button("Rename…") { renamingTrait = trait; renameText = trait }
                                Button("Delete", role: .destructive) {
                                    traits.remove(trait)
                                    controller.card.includedTraits.removeAll { $0 == trait }
                                }
                            }
                        }
                    }

                    if addingLibraryTrait {
                        TextField("New trait", text: $newLibraryTrait, prompt: Text("New trait"))
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 160)
                            .onSubmit {
                                if let added = traits.add(newLibraryTrait), !controller.card.includedTraits.contains(added) {
                                    controller.card.includedTraits.append(added)
                                }
                                newLibraryTrait = ""
                                addingLibraryTrait = false
                            }
                            .onExitCommand { addingLibraryTrait = false }
                    } else {
                        Button {
                            addingLibraryTrait = true
                        } label: {
                            Image(systemName: "plus")
                                .font(.callout.weight(.semibold))
                                .frame(width: 30, height: 30)
                        }
                        .buttonStyle(.plain)
                        .glassEffect(.regular.interactive(), in: .circle)
                        .help("Add a trait to your library")
                    }
                }
            }
        }
    }

    private func toggle(_ trait: String) {
        if let i = controller.card.includedTraits.firstIndex(of: trait) {
            controller.card.includedTraits.remove(at: i)
        } else {
            controller.card.includedTraits.append(trait)
        }
    }

    private func commitRename() {
        guard let old = renamingTrait else { return }
        let new = renameText.trimmingCharacters(in: .whitespacesAndNewlines)
        traits.rename(old, to: new)
        if !new.isEmpty, let i = controller.card.includedTraits.firstIndex(of: old) { controller.card.includedTraits[i] = new }
        renamingTrait = nil
    }

    // MARK: Custom Traits

    private var customTraitsSection: some View {
        CardSection(title: "Custom Traits", subtitle: "Consistent: always woven into the appearance") {
            Button {
                controller.extractCustomTraits(settings: settings)
            } label: {
                Label("Extract from Image", systemImage: "wand.and.sparkles")
            }
            .buttonStyle(.glassProminent)
            .disabled(controller.isBusy)
        } content: {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    TextField("Add trait", text: $newCustomTrait, prompt: Text("Add trait…  e.g. “slicked-back platinum blond hair”"))
                        .textFieldStyle(.roundedBorder)
                        .onSubmit(addCustom)
                    Button("Add", action: addCustom)
                        .buttonStyle(.glass)
                        .disabled(newCustomTrait.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                if !controller.card.customTraits.isEmpty {
                    FlowLayout(spacing: 8) {
                        ForEach(controller.card.customTraits, id: \.self) { trait in
                            HStack(spacing: 6) {
                                Text(trait)
                                Button {
                                    controller.card.customTraits.removeAll { $0 == trait }
                                } label: {
                                    Image(systemName: "xmark").font(.caption2.weight(.bold))
                                }
                                .buttonStyle(.plain)
                                .foregroundStyle(.secondary)
                                .help("Remove")
                            }
                            .font(.callout)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(Color.accentColor.opacity(0.15), in: .capsule)
                        }
                    }
                }
            }
        }
    }

    private func addCustom() {
        let trimmed = newCustomTrait.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !controller.card.customTraits.contains(trimmed) else { return }
        controller.card.customTraits.append(trimmed)
        newCustomTrait = ""
    }

    // MARK: Hints + Generate

    private var hintsAndGenerate: some View {
        @Bindable var controller = controller
        return VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top, spacing: 16) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Name hint (optional)").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                    TextField("Name hint", text: $controller.card.nameHint, prompt: Text("e.g. Elena, beach girl…"))
                        .textFieldStyle(.roundedBorder)
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text("Scenario hint (optional)").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                    TextField("Scenario hint", text: $controller.card.scenarioHint, prompt: Text("e.g. beach at sunset, nightclub…"))
                        .textFieldStyle(.roundedBorder)
                }
            }

            HStack(spacing: 14) {
                LanguagePickerMenu(selection: Binding(get: { settings.cardLanguage }, set: { settings.cardLanguage = $0 }))
                    .help("The card is written directly in this language, in the same request")
                Toggle("Translate tags too", isOn: Binding(get: { settings.translateTags }, set: { settings.translateTags = $0 }))
                    .toggleStyle(.checkbox)
                    .help("Off: tags stay in English, which helps search on Chub and SillyTavern")
                Spacer()
                if controller.cardBeforeTranslation != nil {
                    Button("Undo Translation") { withAnimation(.snappy) { controller.undoCardTranslation() } }
                        .buttonStyle(.link)
                }
                if controller.card.hasGenerated {
                    TranslateMenu(title: "Translate card to…") { language in
                        controller.translateCard(to: language, settings: settings)
                    }
                    .disabled(controller.isBusy)
                }
            }
            .font(.callout)

            Button {
                controller.generateCard(settings: settings)
            } label: {
                Label(controller.card.hasGenerated ? "Generate Again" : "Generate", systemImage: "sparkles")
                    .font(.title3.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 4)
            }
            .buttonStyle(.glassProminent)
            .controlSize(.extraLarge)
            .disabled(controller.isBusy || controller.image == nil)
            .help("Write 3 options each for name, bio, scenario, personality and first message")

            HStack {
                Spacer()
                Button {
                    showingPrompt = true
                } label: {
                    Label("View Prompt", systemImage: "text.quote")
                }
                .buttonStyle(.link)
                .help("See and edit the instructions sent to the AI")
            }
            .font(.callout)
        }
        .padding(18)
        .background(.regularMaterial, in: .rect(cornerRadius: 22))
    }

    // MARK: Tags, dialogue, export

    private var tagsAndDialogue: some View {
        @Bindable var controller = controller
        return CardSection(title: "Tags & Example Dialogue", subtitle: nil) {
            EmptyView()
        } content: {
            VStack(alignment: .leading, spacing: 12) {
                TextField("Tags", text: Binding(
                    get: { controller.card.tags.joined(separator: ", ") },
                    set: { controller.card.tags = $0.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty } }
                ), prompt: Text("comma-separated tags"))
                .textFieldStyle(.roundedBorder)
                Text("Example dialogue (optional)").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                TextEditor(text: $controller.card.exampleDialogue)
                    .font(.callout)
                    .scrollContentBackground(.hidden)
                    .padding(8)
                    .frame(minHeight: 100)
                    .background(.background.opacity(0.55), in: .rect(cornerRadius: 10))
            }
        }
    }

    private var exportBar: some View {
        @Bindable var controller = controller
        return HStack(spacing: 14) {
            TextField("Creator", text: $controller.card.creator, prompt: Text("Creator name"))
                .textFieldStyle(.roundedBorder)
                .frame(maxWidth: 200)
            Toggle("Crop to portrait (2:3)", isOn: $controller.card.cropToPortrait)
                .toggleStyle(.checkbox)
            Spacer()
            Button {
                showingSaveCharacter = true
            } label: {
                Label("Save as Character", systemImage: "person.crop.square.badge.plus")
            }
            .buttonStyle(.glass)
            .controlSize(.large)
            .disabled(controller.card.text(.name).isEmpty)
            .help("Keep this look to insert into any prompt (Character Lock)")
            Button {
                do {
                    exportDocument = CardPNGDocument(data: try controller.cardPNG())
                } catch {
                    exportError = error.localizedDescription
                }
            } label: {
                Label("Export PNG…", systemImage: "square.and.arrow.up")
                    .font(.headline)
            }
            .buttonStyle(.glassProminent)
            .controlSize(.large)
            .disabled(controller.card.text(.name).isEmpty || controller.image == nil)
            .help("Save as a Character Card V2 PNG for SillyTavern, Chub and similar apps")
        }
        .padding(16)
        .glassEffect(.regular, in: .rect(cornerRadius: 22))
    }

    private var exportFileName: String {
        let name = controller.card.text(.name)
        return (name.isEmpty ? "character" : name) + ".png"
    }
}

/// A titled glass-free section with optional trailing buttons.
private struct CardSection<Actions: View, Content: View>: View {
    let title: String
    let subtitle: String?
    @ViewBuilder var actions: () -> Actions
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.title3.weight(.semibold))
                    if let subtitle { Text(subtitle).font(.callout).foregroundStyle(.secondary) }
                }
                Spacer()
                actions()
            }
            content()
        }
        .padding(18)
        .background(.regularMaterial, in: .rect(cornerRadius: 22))
        .overlay { RoundedRectangle(cornerRadius: 22).strokeBorder(.separator.opacity(0.6), lineWidth: 0.5) }
    }
}

/// A toggleable trait chip.
private struct TraitChip: View {
    let title: String
    let isOn: Bool
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
                    .contentTransition(.symbolEffect(.replace))
                Text(title)
            }
            .font(.callout.weight(.medium))
            .foregroundStyle(isOn ? Color.white : Color.primary)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .glassEffect(isOn ? .regular.tint(.accentColor).interactive() : .regular.interactive(), in: .capsule)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// One field: 3 selectable option cards, the editable chosen text, and Regenerate.
private struct CardFieldSection: View {
    let field: CardField
    @Environment(AnalysisController.self) private var controller
    @Environment(SettingsStore.self) private var settings

    var body: some View {
        let state = controller.card[field]
        CardSection(title: field.title, subtitle: field.subtitle) {
            HStack(spacing: 8) {
                TranslateMenu(title: "Translate \(field.title.lowercased()) to…", iconOnly: true) { language in
                    controller.translateCard(to: language, field: field, settings: settings)
                }
                .menuStyle(.button)
                .buttonStyle(.glass)
                .disabled(controller.isBusy || controller.card.text(field).isEmpty)
                Button {
                    controller.regenerate(field, settings: settings)
                } label: {
                    Label("Regenerate", systemImage: "arrow.clockwise")
                }
                .buttonStyle(.glass)
                .disabled(controller.isBusy)
            }
        } content: {
            VStack(alignment: .leading, spacing: 12) {
                if state.options.count > 1 {
                    HStack(alignment: .top, spacing: 10) {
                        ForEach(Array(state.options.enumerated()), id: \.offset) { index, option in
                            Button {
                                withAnimation(.snappy) { controller.card.select(index, for: field) }
                            } label: {
                                Text(option)
                                    .font(field == .name ? .headline : .caption)
                                    .lineLimit(field == .name ? 1 : 5)
                                    .multilineTextAlignment(.leading)
                                    .frame(maxWidth: .infinity, alignment: .topLeading)
                                    .padding(12)
                                    .contentShape(.rect(cornerRadius: 16))
                            }
                            .buttonStyle(.plain)
                            .glassEffect(
                                state.selected == index ? .regular.tint(Color.accentColor.opacity(0.35)).interactive() : .regular.interactive(),
                                in: .rect(cornerRadius: 16)
                            )
                            .overlay {
                                if state.selected == index {
                                    RoundedRectangle(cornerRadius: 16).strokeBorder(Color.accentColor, lineWidth: 1.5)
                                }
                            }
                            .accessibilityAddTraits(state.selected == index ? .isSelected : [])
                        }
                    }
                }

                TextField(field.title, text: Binding(
                    get: { controller.card[field].text },
                    set: { controller.card[field].text = $0 }
                ), axis: .vertical)
                .textFieldStyle(.plain)
                .font(field == .name ? .title3.weight(.semibold) : .body)
                .lineLimit(field == .name ? 1...1 : 3...20)
                .padding(12)
                .background(.background.opacity(0.55), in: .rect(cornerRadius: 12))
            }
        }
    }
}

/// The exported card PNG, for the save panel.
struct CardPNGDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.png] }
    var data: Data

    init(data: Data) { self.data = data }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}
