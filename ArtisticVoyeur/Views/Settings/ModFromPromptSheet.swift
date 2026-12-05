import SwiftUI

/// "Make Mod from This Prompt": capture a prompt's look as a reusable mod, then tweak and save it.
struct ModFromPromptSheet: View {
    let prompt: String
    @Environment(AnalysisController.self) private var controller
    @Environment(ModStore.self) private var store
    @Environment(SettingsStore.self) private var settings
    @Environment(\.dismiss) private var dismiss

    @State private var aspects: Set<String> = ["Style/Medium", "Lighting", "Color grade", "Mood", "Camera & lens"]
    @State private var draft: QuickMod?
    @State private var isDrafting = false
    @State private var errorText: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Label("Make a mod from this prompt", systemImage: "wand.and.stars")
                    .font(.title2.weight(.semibold))
                Text("Pick what to capture. The subject is left out, so the mod gives any image this look.")
                    .foregroundStyle(.secondary)
            }

            Text(prompt)
                .font(.callout)
                .lineLimit(4)
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 10))

            FlowLayout(spacing: 6) {
                ForEach(PromptBuilder.capturableAspects, id: \.self) { aspect in
                    let isOn = aspects.contains(aspect)
                    Button {
                        if isOn { aspects.remove(aspect) } else { aspects.insert(aspect) }
                    } label: {
                        Label(aspect, systemImage: isOn ? "checkmark.circle.fill" : "circle")
                            .font(.callout.weight(.medium))
                            .foregroundStyle(isOn ? Color.white : Color.primary)
                            .padding(.horizontal, 10).padding(.vertical, 5)
                    }
                    .buttonStyle(.plain)
                    .glassEffect(isOn ? .regular.tint(.accentColor).interactive() : .regular.interactive(), in: .capsule)
                }
            }

            HStack {
                Button {
                    generate()
                } label: {
                    Label(draft == nil ? "Draft Mod" : "Draft Again", systemImage: "sparkles")
                }
                .buttonStyle(.glassProminent)
                .disabled(isDrafting || aspects.isEmpty)
                if isDrafting { ProgressView().controlSize(.small) }
                if let errorText {
                    Label(errorText, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange).font(.callout)
                }
            }

            if draft != nil {
                ScrollView {
                    ModEditorForm(mod: Binding(get: { draft! }, set: { draft = $0 }), showsTabs: false)
                }
            } else {
                Spacer(minLength: 0)
            }

            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Add Mod") {
                    guard var mod = draft else { return }
                    mod.name = store.uniqueName(mod.name.trimmingCharacters(in: .whitespaces).isEmpty ? "New Mod" : mod.name)
                    store.add(mod, toTab: store.selectedTabID)
                    controller.showToast(.init(message: "Mod “\(mod.name)” saved", entryID: nil))
                    dismiss()
                }
                .buttonStyle(.glassProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(draft == nil || isDrafting)
            }
        }
        .padding(24)
        .frame(width: 640, height: draft == nil ? 420 : 720)
        .animation(.smooth, value: draft == nil)
    }

    private func generate() {
        isDrafting = true
        errorText = nil
        let chosen = PromptBuilder.capturableAspects.filter { aspects.contains($0) }
        Task {
            defer { isDrafting = false }
            do {
                draft = try await controller.draftMod(fromPrompt: prompt, aspects: chosen, settings: settings)
            } catch {
                let presented = PresentedError(error)
                errorText = [presented.title, presented.suggestion].compactMap { $0 }.joined(separator: ". ")
            }
        }
    }
}
