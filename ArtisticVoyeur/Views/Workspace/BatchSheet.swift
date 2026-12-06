import SwiftUI

/// Analyze a whole folder of images; each one is saved to History. Export the prompts as Markdown or CSV.
struct BatchSheet: View {
    @Environment(AnalysisController.self) private var controller
    @Environment(TargetStore.self) private var targets
    @Environment(SettingsStore.self) private var settings
    @Environment(HistoryStore.self) private var history
    @Environment(\.dismiss) private var dismiss
    @State private var runner = BatchRunner.shared
    @State private var choosing = false

    private var enabledTargets: [String] { targets.targets.filter(\.isEnabled).map(\.name) }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Analyze a Folder").font(.title2.weight(.semibold))
                    Text(enabledTargets.isEmpty ? "Turn on at least one target first."
                         : "Prompts for \(ListFormatter.localizedString(byJoining: enabledTargets)). Each image is saved to History.")
                        .font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    choosing = true
                } label: {
                    Label(runner.folder?.lastPathComponent ?? "Choose Folder…", systemImage: "folder")
                }
                .buttonStyle(.glass)
                .disabled(runner.isRunning)
            }

            if runner.items.isEmpty {
                ContentUnavailableView(runner.folder == nil ? "Pick a folder of images" : "No images in this folder",
                                       systemImage: "photo.stack",
                                       description: Text("JPEG, PNG, HEIC and other images are analyzed one at a time, using your current targets and settings."))
                    .frame(height: 260)
            } else {
                ProgressView(value: Double(runner.finishedCount), total: Double(max(runner.items.count, 1))) {
                    Text("\(runner.doneCount) of \(runner.items.count) done" + (runner.failedCount > 0 ? " · \(runner.failedCount) failed" : ""))
                        .font(.callout)
                }
                List(runner.items) { item in
                    HStack(spacing: 10) {
                        statusIcon(item.status).frame(width: 18)
                        Text(item.name).lineLimit(1).truncationMode(.middle)
                        Spacer()
                        if case .failed(let reason) = item.status {
                            Text(reason).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                        if case .done(let id) = item.status {
                            Button("Open") {
                                Task { await controller.open(id) }
                                dismiss()
                            }
                            .buttonStyle(.borderless)
                            .disabled(runner.isRunning)
                        }
                    }
                }
                .listStyle(.inset)
                .alternatingRowBackgrounds()
                .frame(height: 280)
                .clipShape(.rect(cornerRadius: 10))
            }

            HStack {
                Menu {
                    Button("Markdown (.md)") { runner.export(.markdown) }
                    Button("Spreadsheet (.csv)") { runner.export(.csv) }
                } label: {
                    Label("Export Prompts", systemImage: "square.and.arrow.up")
                }
                .fixedSize()
                .disabled(runner.doneCount == 0 || runner.isRunning)
                Spacer()
                Button("Close") { dismiss() }.keyboardShortcut(.cancelAction)
                if runner.isRunning {
                    Button("Stop") { runner.stop() }
                        .buttonStyle(.glass)
                } else {
                    Button(runner.failedCount > 0 && runner.doneCount + runner.failedCount == runner.items.count ? "Retry Failed" : "Start") {
                        runner.start(targets: targets.targets, settings: settings, history: history)
                    }
                    .buttonStyle(.glassProminent)
                    .keyboardShortcut(.defaultAction)
                    .disabled(runner.items.isEmpty || enabledTargets.isEmpty || runner.finishedCount == runner.items.count && runner.failedCount == 0)
                }
            }
        }
        .padding(24)
        .frame(width: 620)
        .fileImporter(isPresented: $choosing, allowedContentTypes: [.folder]) { result in
            if case .success(let url) = result { runner.choose(url) }
        }
    }

    @ViewBuilder private func statusIcon(_ status: BatchRunner.Status) -> some View {
        switch status {
        case .waiting: Image(systemName: "circle").foregroundStyle(.tertiary)
        case .working: ProgressView().controlSize(.small)
        case .done: Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
        case .failed: Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
        }
    }
}
