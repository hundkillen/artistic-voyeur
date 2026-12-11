import SwiftUI

/// "Help me make a mod": describe an idea, the AI drafts the mod, you tweak and save it.
struct ModDraftSheet: View {
    var onAdd: ((QuickMod) -> Void)? = nil

    @Environment(ModStore.self) private var store
    @Environment(SettingsStore.self) private var settings
    @Environment(AnalysisController.self) private var controller
    @Environment(\.dismiss) private var dismiss

    @State private var idea = ""
    @State private var draft: QuickMod?
    @State private var isDrafting = false
    @State private var errorText: String?
    @AppStorage("fastModDrafts") private var fastDrafts = true

    /// Who drafts: Grok first when there's a Grok key.
    private var drafter: String {
        guard KeychainService.hasKey(for: .xAI) else { return settings.activeProvider.displayName }
        return fastDrafts ? "Grok (grok-4.3, fast)" : "Grok"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Label("Help me make a mod", systemImage: "sparkles")
                    .font(.title2.weight(.semibold))
                Text("Describe the effect in your own words. \(drafter) drafts the name, icon and rules, and you can tweak them before saving.")
                    .foregroundStyle(.secondary)
            }

            HStack(alignment: .top, spacing: 10) {
                TextField("Idea", text: $idea, prompt: Text("e.g. make it look like a 90s disposable camera photo"), axis: .vertical)
                    .textFieldStyle(.roundedBorder)
                    .lineLimit(2...4)
                    .onSubmit(generate)
                Button {
                    generate()
                } label: {
                    Label(draft == nil ? "Draft" : "Redraft", systemImage: "sparkles")
                }
                .buttonStyle(.glassProminent)
                .controlSize(.large)
                .disabled(isDrafting || idea.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }

            if isDrafting {
                HStack(spacing: 10) {
                    ProgressView().controlSize(.small)
                    Text("Drafting your mod…").foregroundStyle(.secondary)
                }
            }

            if let errorText {
                Label(errorText, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
            }

            if draft != nil {
                ScrollView {
                    ModEditorForm(mod: Binding(get: { draft! }, set: { draft = $0 }), showsTabs: false)
                        .padding(.vertical, 4)
                }
            } else {
                Spacer(minLength: 0)
            }

            HStack {
                if KeychainService.hasKey(for: .xAI) {
                    Toggle("Fast drafts", isOn: $fastDrafts)
                        .toggleStyle(.checkbox)
                        .help("Draft with Grok's fastest setting (grok-4.3, no reasoning). Off: Grok's model and speed from Settings.")
                }
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Add Mod") {
                    guard var mod = draft else { return }
                    mod.name = store.uniqueName(mod.name.trimmingCharacters(in: .whitespaces).isEmpty ? "New Mod" : mod.name)
                    store.add(mod)
                    onAdd?(mod)
                    dismiss()
                }
                .buttonStyle(.glassProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(draft == nil || isDrafting)
            }
        }
        .padding(24)
        .frame(width: 620, height: draft == nil ? 300 : 680)
        .animation(.smooth, value: draft == nil)
    }

    private func generate() {
        let text = idea.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isDrafting else { return }
        isDrafting = true
        errorText = nil
        Task {
            defer { isDrafting = false }
            do {
                draft = try await controller.draftMod(idea: text, settings: settings)
            } catch {
                let presented = PresentedError(error)
                errorText = [presented.title, presented.suggestion].compactMap { $0 }.joined(separator: ". ")
            }
        }
    }
}
