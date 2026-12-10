import SwiftUI

/// Adds a photographer or a style. Researched online now (one web-search call, price shown first), or
/// written by hand. Either way it becomes a mod in the Photographers or Styles tab; its text can be edited.
struct ProfileAddSheet: View {
    var kind: StyleProfile.Kind = .photographer
    @Environment(AnalysisController.self) private var controller
    @Environment(ModStore.self) private var store
    @Environment(SettingsStore.self) private var settings
    @Environment(\.dismiss) private var dismiss

    @State private var chosenKind: StyleProfile.Kind = .photographer
    @State private var name = ""
    @State private var writeOwn = false
    @State private var text = ""
    @FocusState private var nameFocused: Bool

    private var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var exists: Bool {
        store.mods.contains { $0.profile?.kind == chosenKind && $0.profile?.subject.caseInsensitiveCompare(trimmedName) == .orderedSame }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 4) {
                Label("Add a Photographer or Style", systemImage: "camera.aperture")
                    .font(.title2.weight(.semibold))
                Text("It becomes a mod that changes only light, color, film and lens, grain and mood. The subject, pose and camera angle stay. The name is never sent to the image generator, only the description.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Picker("Kind", selection: $chosenKind) {
                ForEach(StyleProfile.Kind.allCases) { Label($0.title, systemImage: $0.symbol).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()

            TextField("Name", text: $name, prompt: Text(chosenKind == .photographer ? "e.g. Peter Lindbergh" : "e.g. Disposable camera"))
                .textFieldStyle(.roundedBorder)
                .font(.title3)
                .focused($nameFocused)
            if exists {
                Label("You already have \(trimmedName). Open it in Manage Mods to edit or research it again.", systemImage: "info.circle")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            Picker("Description", selection: $writeOwn) {
                Text("Research online").tag(false)
                Text("Write my own").tag(true)
            }
            .pickerStyle(.radioGroup)
            .labelsHidden()

            if writeOwn {
                TextEditor(text: $text)
                    .font(.body)
                    .scrollContentBackground(.hidden)
                    .padding(8)
                    .frame(minHeight: 140)
                    .background(.background.opacity(0.5), in: .rect(cornerRadius: 10))
                    .overlay(alignment: .topLeading) {
                        if text.isEmpty {
                            Text("Describe the look as instructions, e.g. “Render it as grainy black-and-white 35 mm film with soft window light…”")
                                .foregroundStyle(.tertiary)
                                .padding(13)
                                .allowsHitTesting(false)
                        }
                    }
            } else {
                Label("One AI call with web search, \(ProfileResearch.shared.estimate(settings: settings)). Only technique and aesthetics are kept, with the sources. Saved on this Mac and reused without going online; you can edit it afterwards.",
                      systemImage: "globe")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 0)
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button(writeOwn ? "Add" : "Add and Research", action: add)
                    .buttonStyle(.glassProminent)
                    .keyboardShortcut(.defaultAction)
                    .disabled(trimmedName.isEmpty || exists || (writeOwn && text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty))
            }
        }
        .padding(24)
        .frame(width: 560, height: writeOwn ? 560 : 440)
        .animation(.smooth, value: writeOwn)
        .onAppear {
            chosenKind = kind
            nameFocused = true
        }
    }

    private func add() {
        let mod = store.addProfile(chosenKind, name: trimmedName, rules: writeOwn ? text.trimmingCharacters(in: .whitespacesAndNewlines) : "")
        if !writeOwn {
            ProfileResearch.shared.run(mod, store: store, controller: controller, settings: settings)
        } else {
            controller.showToast(.init(message: "\(mod.name) added to \(chosenKind.tabName)", entryID: nil))
        }
        dismiss()
    }
}

/// In the mod editor for photographer and style mods: where the text came from, and Research Again.
struct ProfileInfoSection: View {
    @Binding var mod: QuickMod
    @Environment(AnalysisController.self) private var controller
    @Environment(ModStore.self) private var store
    @Environment(SettingsStore.self) private var settings
    @State private var confirming = false

    var body: some View {
        if let profile = mod.profile {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Label("\(profile.kind.title): \(profile.subject)", systemImage: profile.kind.symbol)
                        .font(.headline)
                    Spacer()
                    if ProfileResearch.shared.isWorking(mod.id) {
                        ProgressView().controlSize(.small)
                        Text("Researching…").font(.callout).foregroundStyle(.secondary)
                    } else {
                        Button(profile.researchedAt == nil && mod.needsResearch ? "Research Online…" : "Research Again…") { confirming = true }
                            .buttonStyle(.glass)
                            .controlSize(.small)
                            .disabled(store.index(of: mod.id) == nil)
                            .help(store.index(of: mod.id) == nil ? "Add the mod first" : "Look it up online again; replaces the text below")
                    }
                }
                Text(status(profile))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if let note = profile.note {
                    Label(note, systemImage: "exclamationmark.bubble")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if !profile.sources.isEmpty {
                    DisclosureGroup("Sources (\(profile.sources.count))") {
                        VStack(alignment: .leading, spacing: 3) {
                            ForEach(profile.sources, id: \.self) { source in
                                if let url = URL(string: source) {
                                    Link(url.host() ?? source, destination: url)
                                        .font(.caption)
                                        .help(source)
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .font(.caption)
                }
                Text("The rules below are the profile text. Edit them if the research missed something. Sentences about young people are always left out, and the name is never sent to the image generator.")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(12)
            .background(.background.opacity(0.4), in: .rect(cornerRadius: 12))
            .alert("Research \(profile.subject) again?", isPresented: $confirming) {
                Button("Research") { ProfileResearch.shared.run(mod, store: store, controller: controller, settings: settings) }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("One AI call with web search (\(ProfileResearch.shared.estimate(settings: settings))). It replaces the current text; ⌘Z won't bring it back, so copy it first if you want to keep it.")
            }
        }
    }

    private func status(_ profile: StyleProfile) -> String {
        if let date = profile.researchedAt {
            return "Researched \(date.formatted(date: .abbreviated, time: .omitted)) · saved on this Mac, used offline."
        }
        return mod.needsResearch ? "Not researched yet: it's looked up online the first time you use it." : "Written by you."
    }
}
