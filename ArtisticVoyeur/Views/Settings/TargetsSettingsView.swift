import SwiftUI

/// Add, edit, reorder and remove generator targets.
struct TargetsSettingsView: View {
    @Environment(TargetStore.self) private var store
    @State private var selection: GeneratorTarget.ID?
    @State private var confirmingDelete = false
    @State private var confirmingRestore = false

    var body: some View {
        @Bindable var store = store

        HStack(spacing: 0) {
            VStack(spacing: 0) {
                List(selection: $selection) {
                    // Alphabetical, like everywhere else.
                    ForEach(store.sortedTargets) { target in
                        if let i = store.index(of: target.id) {
                            HStack {
                                Toggle(target.name, isOn: $store.targets[i].isEnabled)
                                    .labelsHidden()
                                    .toggleStyle(.checkbox)
                                Text(target.name)
                                    .lineLimit(1)
                            }
                            .tag(target.id)
                        }
                    }
                }
                .listStyle(.sidebar)

                Divider()

                HStack(spacing: 2) {
                    Button {
                        selection = store.addTarget().id
                    } label: {
                        Image(systemName: "plus").frame(width: 22, height: 20)
                    }
                    .help("Add a target")

                    Button {
                        confirmingDelete = true
                    } label: {
                        Image(systemName: "minus").frame(width: 22, height: 20)
                    }
                    .disabled(selection == nil)
                    .help("Remove the selected target")

                    Spacer()

                    Button("Restore Defaults…") { confirmingRestore = true }
                        .font(.callout)
                }
                .buttonStyle(.borderless)
                .padding(8)
            }
            .frame(width: 230)

            Divider()

            if let index = store.index(of: selection) {
                TargetEditor(target: $store.targets[index])
                    .id(store.targets[index].id)
            } else {
                ContentUnavailableView(
                    "Select a Target",
                    systemImage: "scope",
                    description: Text("Targets are the image generators prompts are written for. Each has style rules the AI follows.")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .clipShape(.rect(cornerRadius: 12))
        .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(.separator, lineWidth: 0.5) }
        .padding(20)
        .onAppear { if selection == nil { selection = store.targets.first?.id } }
        .confirmationDialog(
            "Remove \(store.targets.first { $0.id == selection }?.name ?? "this target")?",
            isPresented: $confirmingDelete
        ) {
            Button("Remove", role: .destructive) {
                guard let id = selection else { return }
                let index = store.index(of: id) ?? 0
                store.remove(id: id)
                selection = store.targets.indices.contains(index) ? store.targets[index].id : store.targets.last?.id
            }
        } message: {
            Text("Its style rules will be deleted.")
        }
        .confirmationDialog("Restore the default targets?", isPresented: $confirmingRestore) {
            Button("Restore Defaults", role: .destructive) {
                store.restoreDefaults()
                selection = store.targets.first?.id
            }
        } message: {
            Text("Your custom targets and edited style rules will be replaced by the built-in ones. What was learned about the built-in targets stays.")
        }
    }
}

private struct TargetEditor: View {
    @Binding var target: GeneratorTarget

    var body: some View {
        Form {
            Section {
                TextField("Name", text: $target.name)
                Toggle("Include in analysis", isOn: $target.isEnabled)
                Toggle("Also write a negative prompt", isOn: $target.usesNegativePrompt)
                Toggle("Allow photographer and style names", isOn: $target.allowsStyleNames)
                    .help("Photographer and style mods start with \"in the style of …\" for this target, plus the described look. Off: the look is only described.")
                Toggle("Video generator", isOn: $target.isVideo)
                    .help("Video targets describe motion over time and appear in a card's Animate This.")
                LabeledContent("Length limit") {
                    HStack(spacing: 6) {
                        TextField("Words", value: Binding(
                            get: { target.effectiveWordLimit },
                            set: { target.wordLimit = $0 ?? 0 }
                        ), format: .number, prompt: Text("None"))
                        .frame(width: 70)
                        .multilineTextAlignment(.trailing)
                        Text("words").foregroundStyle(.secondary)
                    }
                }
                .help("Cards warn when a prompt runs longer and offer Shorten. Leave empty for no limit.")
            }

            Section {
                TextEditor(text: $target.styleRules)
                    .font(.body)
                    .scrollContentBackground(.hidden)
                    .frame(minHeight: 220)
            } header: {
                Text("Style rules")
            } footer: {
                Text("Describe how prompts for this generator should be written: structure, length, syntax and parameters. The AI follows these rules exactly.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            Section {
                if target.lessons.isEmpty {
                    Text("Nothing yet. Compare & Improve suggests a lesson when its rounds show what works.")
                        .foregroundStyle(.secondary)
                }
                ForEach($target.lessons) { $lesson in
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Toggle("Use this lesson", isOn: $lesson.isOn)
                            .labelsHidden()
                            .toggleStyle(.checkbox)
                        TextField("Lesson", text: $lesson.text, axis: .vertical)
                            .labelsHidden()
                            .textFieldStyle(.plain)
                            .foregroundStyle(lesson.isOn ? .primary : .secondary)
                        Button("Delete Lesson", systemImage: "trash") {
                            target.lessons.removeAll { $0.id == lesson.id }
                        }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                        .help("Delete this lesson")
                    }
                }
            } header: {
                Text("Learned from results")
            } footer: {
                Text("Short rules you saved in Compare & Improve. They're sent with Analyze and Compare & Improve for this generator. Edit them, switch them off or delete them here.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}
