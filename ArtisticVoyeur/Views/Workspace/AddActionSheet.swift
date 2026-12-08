import SwiftUI

/// "Add Action…": the subject does something more, on top of what they already do (nothing is replaced).
struct AddActionSheet: View {
    let cardID: PromptResult.ID
    @Environment(AnalysisController.self) private var controller
    @Environment(TargetStore.self) private var targets
    @Environment(SettingsStore.self) private var settings
    @Environment(\.dismiss) private var dismiss
    @State private var action = ""
    @FocusState private var focused: Bool

    private var card: PromptResult? { controller.results.first { $0.id == cardID } }
    private var isVideo: Bool {
        card.map { AnalysisController.target(for: $0, in: targets.targets).isVideo } ?? false
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Label("Add Action", systemImage: "figure.walk.motion")
                    .font(.title2.weight(.semibold))
                Text(isVideo
                     ? "The subject does this as well, in time with what's already happening. Nothing they already do is replaced."
                     : "The subject does this as well, in the same moment. Nothing they already do or hold is replaced.")
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 8) {
                Image(systemName: "plus.circle.fill").foregroundStyle(.tint)
                TextField("Action", text: $action, prompt: Text("e.g. talking on the phone"), axis: .vertical)
                    .textFieldStyle(.plain)
                    .lineLimit(1...3)
                    .focused($focused)
                    .onSubmit(add)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .glassEffect(.regular, in: .rect(cornerRadius: 14))

            Text("If it can't all happen at once (say both hands are busy), you'll get a few ways to combine them to pick from.")
                .font(.callout)
                .foregroundStyle(.secondary)

            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Add Action", systemImage: "sparkles", action: add)
                    .buttonStyle(.glassProminent)
                    .keyboardShortcut(.defaultAction)
                    .disabled(action.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || controller.isBusy)
            }
        }
        .padding(24)
        .frame(width: 480)
        .onAppear { focused = true }
    }

    private func add() {
        let text = action.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !controller.isBusy else { return }
        controller.addAction(text, to: cardID, targets: targets.targets, settings: settings)
        dismiss()
    }
}
