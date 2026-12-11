import SwiftUI

/// Saved characters: create (from the current image, a character card, or by hand), edit, delete, insert.
struct CharactersSheet: View {
    /// Cards to insert into; nil = all cards.
    var cardIDs: Set<PromptResult.ID>? = nil
    /// Prefilled new character (e.g. from the Character Card tab).
    var prefill: AnalysisController.CharacterDraft? = nil

    @Environment(CharacterStore.self) private var store
    @Environment(AnalysisController.self) private var controller
    @Environment(TargetStore.self) private var targets
    @Environment(SettingsStore.self) private var settings
    @Environment(\.dismiss) private var dismiss
    @State private var selection: SavedCharacter.ID?
    @State private var isDescribing = false
    @State private var errorText: String?
    @State private var confirmDelete = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                sidebar
                    .frame(width: 230)
                Divider()
                detail
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            Divider()
            HStack {
                if let errorText {
                    Label(errorText, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange).font(.callout).lineLimit(2)
                }
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
                if let character = selected, !controller.results.isEmpty {
                    Button {
                        controller.insertCharacter(character, into: cardIDs, targets: targets.targets, settings: settings)
                        dismiss()
                    } label: {
                        Label(cardIDs == nil ? "Insert into All Prompts" : "Insert into This Prompt", systemImage: "person.crop.square.badge.plus")
                    }
                    .buttonStyle(.glassProminent)
                    .disabled(character.appearance.trimmingCharacters(in: .whitespaces).isEmpty || controller.isBusy)
                    .keyboardShortcut(.defaultAction)
                }
            }
            .padding(16)
        }
        .frame(width: 820, height: 640)
        .onAppear {
            if let prefill {
                let new = SavedCharacter(name: prefill.name.isEmpty ? "New Character" : prefill.name,
                                         appearance: prefill.appearance, outfit: prefill.outfit)
                store.add(new, thumbnail: controller.image?.preview)
                selection = new.id
                // Fill in the full look from the image, keeping the card's name and traits.
                if controller.image != nil { describeFromImage(into: new.id) }
            } else {
                selection = store.characters.first?.id
            }
        }
        .confirmationDialog("Delete \(selected?.name ?? "character")?", isPresented: $confirmDelete) {
            Button("Delete", role: .destructive) {
                if let id = selection { store.delete(id) }
                selection = store.characters.first?.id
            }
        } message: {
            Text("Prompts that already use this character keep their text.")
        }
    }

    private var selected: SavedCharacter? { store.characters.first { $0.id == selection } }

    private var sidebar: some View {
        VStack(spacing: 0) {
            List(selection: $selection) {
                ForEach(store.characters) { character in
                    HStack(spacing: 10) {
                        CharacterAvatar(character: character, size: 34)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(character.name).lineLimit(1)
                            Text(character.appearance).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                    .tag(character.id)
                }
            }
            .listStyle(.sidebar)
            .overlay {
                if store.characters.isEmpty {
                    ContentUnavailableView("No characters", systemImage: "person.crop.square",
                                           description: Text("Save a look once, then put it into any prompt."))
                }
            }
            Divider()
            HStack {
                Menu {
                    Button("From Current Image") { describeFromImage() }
                        .disabled(controller.image == nil)
                    Button("Blank") {
                        let new = SavedCharacter(name: "New Character", appearance: "")
                        store.add(new)
                        selection = new.id
                    }
                } label: {
                    if isDescribing { ProgressView().controlSize(.small) } else { Image(systemName: "plus") }
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .disabled(isDescribing)
                .help("New character")
                Button {
                    confirmDelete = true
                } label: {
                    Image(systemName: "minus")
                }
                .buttonStyle(.borderless)
                .disabled(selection == nil)
                .help("Delete character")
                Spacer()
            }
            .padding(8)
        }
    }

    @ViewBuilder private var detail: some View {
        if let character = selected {
            CharacterEditor(character: character, external: character) { store.update($0) }
                .id(character.id)
        } else {
            ContentUnavailableView {
                Label("Character Lock", systemImage: "person.crop.square.badge.plus")
            } description: {
                Text("Keep the same person across prompts: save their look from an image (adults only), then insert it into any prompt. Only looks are saved, never who someone is.")
            } actions: {
                Button("New from Current Image") { describeFromImage() }
                    .buttonStyle(.glassProminent)
                    .disabled(controller.image == nil || isDescribing)
            }
        }
    }

    private func describeFromImage(into existing: SavedCharacter.ID? = nil) {
        isDescribing = true
        errorText = nil
        Task {
            defer { isDescribing = false }
            do {
                let draft = try await controller.describeCharacter(settings: settings)
                if let existing, var character = store.characters.first(where: { $0.id == existing }) {
                    let traits = character.appearance.trimmingCharacters(in: .whitespaces)
                    character.appearance = traits.isEmpty ? draft.appearance : draft.appearance + ", " + traits
                    character.outfit = draft.outfit
                    store.update(character)
                    return
                }
                var new = SavedCharacter(name: draft.name.isEmpty ? "New Character" : draft.name,
                                         appearance: draft.appearance, outfit: draft.outfit)
                // Start the Face Code from the same image, measured on this Mac (no extra call).
                if let data = controller.image?.archive, let image = FaceMeasure.cgImage(from: data),
                   let measured = try? await FaceMeasure.measure(image, base: FaceCode()) {
                    new.face = measured.face
                }
                store.add(new, thumbnail: controller.image?.preview)
                withAnimation { selection = new.id }
            } catch {
                let p = PresentedError(error)
                errorText = [p.title, p.suggestion].compactMap { $0 }.joined(separator: ". ")
            }
        }
    }
}

/// Edits one character; saves as you type.
private struct CharacterEditor: View {
    @State var character: SavedCharacter
    /// The stored copy, so changes made elsewhere (e.g. "describe from image") show up here.
    let external: SavedCharacter
    var onChange: (SavedCharacter) -> Void

    var body: some View {
        Form {
            Section {
                HStack(spacing: 14) {
                    CharacterAvatar(character: character, size: 56)
                    TextField("Name", text: $character.name)
                        .textFieldStyle(.roundedBorder)
                        .font(.title3)
                }
            }
            Section {
                TextEditor(text: $character.appearance)
                    .font(.callout)
                    .frame(minHeight: 110)
                    .scrollContentBackground(.hidden)
            } header: {
                Text("Appearance")
            } footer: {
                Text("Lasting looks: age range (adult), build, face, eyes, skin, hair, marks. No clothes or pose.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section {
                Toggle("Use signature outfit", isOn: $character.keepOutfit)
                if character.keepOutfit {
                    TextField("Outfit", text: $character.outfit, axis: .vertical)
                        .lineLimit(2...5)
                }
            } footer: {
                Text("Off: the character wears whatever the prompt already describes.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            FaceCodeSections(face: Binding(get: { character.face ?? FaceCode() },
                                           set: { character.face = $0.isEmpty ? nil : $0 }))
            SeedSection(seed: $character.seed)
        }
        .formStyle(.grouped)
        .onChange(of: character) { if character != external { onChange(character) } }
        .onChange(of: external) { if external != character { character = external } }
    }
}

struct CharacterAvatar: View {
    let character: SavedCharacter
    var size: CGFloat
    @Environment(CharacterStore.self) private var store

    var body: some View {
        Group {
            if let image = store.thumbnail(character) {
                Image(nsImage: image).resizable().scaledToFill()
            } else {
                ZStack {
                    Rectangle().fill(.quaternary)
                    Text(String(character.name.prefix(1)).uppercased())
                        .font(.system(size: size * 0.42, weight: .semibold, design: .rounded))
                        .foregroundStyle(.secondary)
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(.rect(cornerRadius: size * 0.28))
    }
}
