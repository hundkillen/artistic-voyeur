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
    @State private var confirmingBig = false

    /// Rough cost of one analysis with the active provider: your average so far, else a typical image
    /// analysis (about 4,000 tokens in and 1,500 out).
    private var costPerImage: Double? {
        let kind = settings.activeProvider
        let total = UsageLog.shared.totals(prefix: "", provider: kind)
        if total.calls >= 3 {
            return settings.cost(of: total, provider: kind) / Double(total.calls)
        }
        var typical = UsageLog.Day(date: "", provider: kind.rawValue)
        typical.inputTokens = 4000
        typical.outputTokens = 1500
        let cost = settings.cost(of: typical, provider: kind)
        return cost > 0 ? cost : nil
    }

    private var startLabel: String {
        let n = runner.pendingCount
        var label = "Analyze \(n) Image\(n == 1 ? "" : "s")"
        if let each = costPerImage {
            label += " · about " + (each * Double(n)).formatted(.currency(code: "USD").precision(.fractionLength(2)))
        }
        return label
    }

    private func start() {
        runner.start(targets: targets.targets, settings: settings, history: history)
    }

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
                    Label(runner.folder == nil ? "Choose Folder…" : "Choose Another Folder…", systemImage: "folder")
                }
                .buttonStyle(.glass)
                .disabled(runner.isRunning)
                if runner.folder != nil {
                    Button {
                        withAnimation { runner.clear() }
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .buttonStyle(.glass)
                    .disabled(runner.isRunning)
                    .help("Clear this folder from the list (analyses already saved stay in History)")
                }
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
                HStack {
                    Text(runner.items.count > 10 && runner.pendingCount == 0 && runner.doneCount == 0
                         ? "Big folder: tick the images you want analyzed."
                         : "\(runner.pendingCount) of \(runner.items.count) images will be analyzed")
                        .font(.callout).foregroundStyle(.secondary)
                    Spacer()
                    Button("Select All") { runner.setAllIncluded(true) }
                    Button("Select None") { runner.setAllIncluded(false) }
                }
                .buttonStyle(.borderless)
                .disabled(runner.isRunning)
                List(runner.items) { item in
                    HStack(spacing: 10) {
                        if item.status == .waiting {
                            Toggle("", isOn: Binding(get: { item.included }, set: { runner.setIncluded($0, for: item.id) }))
                                .labelsHidden()
                                .toggleStyle(.checkbox)
                                .disabled(runner.isRunning)
                        } else {
                            statusIcon(item.status).frame(width: 18)
                        }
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
                Button(runner.isRunning ? "Hide (keeps running)" : "Close") { dismiss() }.keyboardShortcut(.cancelAction)
                if runner.isRunning {
                    Button(role: .destructive) {
                        runner.stop()
                    } label: {
                        Label("Stop", systemImage: "stop.fill")
                    }
                    .buttonStyle(.glassProminent)
                    .tint(.red)
                } else {
                    Button(runner.pendingCount > 0 ? startLabel : "Start") {
                        if runner.pendingCount > 10 { confirmingBig = true } else { start() }
                    }
                    .buttonStyle(.glassProminent)
                    .keyboardShortcut(.defaultAction)
                    .disabled(runner.pendingCount == 0 || enabledTargets.isEmpty)
                }
            }
        }
        .padding(24)
        .frame(width: 620)
        .confirmationDialog("Analyze \(runner.pendingCount) images?", isPresented: $confirmingBig) {
            Button("Analyze \(runner.pendingCount) Images") { start() }
        } message: {
            Text("That's \(runner.pendingCount) separate AI calls\(costPerImage.map { ", about " + ($0 * Double(runner.pendingCount)).formatted(.currency(code: "USD").precision(.fractionLength(2))) } ?? ""). You can stop at any time.")
        }
        // Closing before starting forgets the list; a running batch keeps going (see the toolbar).
        .onDisappear {
            if !runner.isRunning && runner.doneCount == 0 { runner.clear() }
        }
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
