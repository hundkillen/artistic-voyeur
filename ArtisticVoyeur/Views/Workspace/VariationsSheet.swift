import SwiftUI

/// 3–5 alternative takes on a prompt, subtle or wild. Pick one to use it (as a new version) or copy it.
struct VariationsSheet: View {
    let cardID: PromptResult.ID
    @Environment(AnalysisController.self) private var controller
    @Environment(TargetStore.self) private var targets
    @Environment(SettingsStore.self) private var settings
    @Environment(\.dismiss) private var dismiss
    @AppStorage("variationCount") private var count = 3
    @AppStorage("variationWild") private var wild = false
    @State private var variations: [AnalysisController.Variation] = []
    @State private var isWorking = false
    @State private var errorText: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Variations").font(.title2.weight(.semibold))
                Text("New takes on this prompt. Nothing changes until you pick one, and the current prompt stays in the timeline.")
                    .font(.callout).foregroundStyle(.secondary)
            }

            HStack(spacing: 12) {
                Picker("Style", selection: $wild) {
                    Text("Subtle").tag(false)
                    Text("Wild").tag(true)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                Picker("How many", selection: $count) {
                    ForEach(3...5, id: \.self) { Text("\($0)").tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                Spacer()
                Button {
                    run()
                } label: {
                    if isWorking { ProgressView().controlSize(.small) }
                    else { Label(variations.isEmpty ? "Make Variations" : "Make New Ones", systemImage: "die.face.5") }
                }
                .buttonStyle(.glassProminent)
                .disabled(isWorking)
                .keyboardShortcut(.defaultAction)
            }

            if let errorText {
                Label(errorText, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange).font(.callout)
            }

            ScrollView {
                VStack(spacing: 10) {
                    if variations.isEmpty && !isWorking {
                        ContentUnavailableView("No variations yet", systemImage: "square.on.square.dashed",
                                               description: Text(wild ? "Wild keeps the subject and reimagines the rest." : "Subtle keeps the scene and tweaks a few details."))
                            .frame(height: 220)
                    }
                    ForEach(Array(variations.enumerated()), id: \.element.id) { index, variation in
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text("\(index + 1). \(variation.title)").font(.headline)
                                Spacer()
                                CopyButton(label: "Copy", text: variation.prompt)
                                Button("Use This") {
                                    controller.useVariation(variation, on: cardID, wild: wild)
                                    dismiss()
                                }
                                .buttonStyle(.glassProminent)
                                .controlSize(.small)
                            }
                            Text(variation.prompt)
                                .font(.callout)
                                .lineSpacing(2)
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(14)
                        .background(.regularMaterial, in: .rect(cornerRadius: 14))
                    }
                }
            }
            .frame(minHeight: 260, maxHeight: 460)

            HStack {
                Spacer()
                Button("Close") { dismiss() }.keyboardShortcut(.cancelAction)
            }
        }
        .padding(24)
        .frame(width: 640)
    }

    private func run() {
        isWorking = true
        errorText = nil
        Task {
            defer { isWorking = false }
            do {
                let list = try await controller.variations(of: cardID, count: count, wild: wild, targets: targets.targets, settings: settings)
                withAnimation(.snappy) { variations = list }
            } catch {
                let p = PresentedError(error)
                errorText = [p.title, p.suggestion].compactMap { $0 }.joined(separator: ". ")
            }
        }
    }
}
