import SwiftUI

/// Image on the left, targets and the Analyze button on the right, prompts below.
struct LoadedWorkspaceView: View {
    /// nil for a session that started from text.
    let image: LoadedImage?
    @Environment(AnalysisController.self) private var controller
    /// Side by side when there's room, stacked in narrow windows.
    @State private var isWide = true

    var body: some View {
        @Bindable var controller = controller
        let showsCard = image != nil && controller.workspaceTab == .card

        ScrollView {
            VStack(alignment: .leading, spacing: 32) {
                if image != nil {
                    Picker("View", selection: $controller.workspaceTab) {
                        Label("Prompts", systemImage: "text.alignleft").tag(AnalysisController.WorkspaceTab.prompts)
                        Label("Character Card", systemImage: "person.crop.rectangle").tag(AnalysisController.WorkspaceTab.card)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 320)
                    .frame(maxWidth: .infinity)
                }

                if isWide {
                    HStack(alignment: .top, spacing: 36) {
                        source
                            .frame(width: showsCard ? 340 : 400)
                        Group {
                            if showsCard { CharacterCardView() } else { AnalyzePanel() }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                } else {
                    VStack(alignment: .leading, spacing: 28) {
                        source
                            .frame(maxWidth: 520, alignment: .leading)
                        if showsCard { CharacterCardView() } else { AnalyzePanel() }
                    }
                }

                if !showsCard {
                    ResultsSection()
                }
            }
            .padding(32)
            .frame(maxWidth: 1400)
            .frame(maxWidth: .infinity)
        }
        .scrollEdgeEffectStyle(.soft, for: .top)
        .onGeometryChange(for: Bool.self) { $0.size.width >= 880 } action: { isWide = $0 }
    }

    @ViewBuilder
    private var source: some View {
        if let image {
            ImagePreview(image: image)
        } else if let text = controller.sourceText {
            TextSourceCard(text: text)
        } else {
            CastingBoardCard()
        }
    }
}

/// The left-hand card of a casting board (references only).
private struct CastingBoardCard: View {
    @Environment(AnalysisController.self) private var controller

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Casting board", systemImage: "square.on.square")
                .font(.headline)
                .foregroundStyle(.secondary)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 90), spacing: 8)], spacing: 8) {
                ForEach(Array(controller.references.enumerated()), id: \.element.id) { index, reference in
                    if let image = controller.referenceImages[reference.id] {
                        Image(nsImage: image.preview)
                            .resizable()
                            .scaledToFill()
                            .frame(height: 90)
                            .clipShape(.rect(cornerRadius: 10))
                            .overlay(alignment: .topLeading) {
                                Text(ReferencePayload.letter(index)).font(.caption.bold())
                                    .padding(5).glassEffect(.regular, in: .circle).padding(4)
                            }
                    }
                }
            }
            Text("No main image: the result is built only from what the references contribute.")
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
        .padding(20)
        .background(.regularMaterial, in: .rect(cornerRadius: 22))
    }
}

/// The left-hand card of a text session: the prompt it started from.
private struct TextSourceCard: View {
    let text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Started from text", systemImage: "text.quote")
                .font(.headline)
                .foregroundStyle(.secondary)
            ScrollView {
                Text(text)
                    .font(.title3)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: 360)
            HStack {
                Text("\(text.split(whereSeparator: \.isWhitespace).count) words")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                Spacer()
                CopyButton(label: "Copy", text: text)
            }
        }
        .padding(20)
        .background(.regularMaterial, in: .rect(cornerRadius: 22))
        .overlay { RoundedRectangle(cornerRadius: 22).strokeBorder(.separator.opacity(0.6), lineWidth: 0.5) }
    }
}

private struct ImagePreview: View {
    let image: LoadedImage
    @Environment(AnalysisController.self) private var controller
    @Environment(TargetStore.self) private var targets
    @Environment(SettingsStore.self) private var settings

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Image(nsImage: image.preview)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(maxWidth: .infinity, maxHeight: 440, alignment: .leading)
                .clipShape(.rect(cornerRadius: 18))
                .shadow(color: .black.opacity(0.18), radius: 18, y: 8)

            HStack(spacing: 6) {
                Text(image.sourceName ?? "Pasted image")
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text("·")
                Text(verbatim: "\(image.pixelWidth) × \(image.pixelHeight)")
                    .monospacedDigit()
                Text("·")
                Text(image.aspectRatio.description)
            }
            .font(.callout)
            .foregroundStyle(.secondary)

            PaletteStrip(image: image)

            if controller.workspaceTab == .prompts {
                Button {
                    controller.openCharacterCard(targets: targets.targets, settings: settings)
                } label: {
                    Label("Character Card", systemImage: "person.crop.rectangle")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glass)
                .controlSize(.large)
                .padding(.top, 4)
                .help("Build a roleplay character card from this image")
            }
        }
    }
}

/// Targets, the Analyze button and its status.
private struct AnalyzePanel: View {
    @Environment(AnalysisController.self) private var controller
    @Environment(TargetStore.self) private var targets
    @Environment(SettingsStore.self) private var settings
    @State private var showingPrompt = false

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Write prompts for")
                    .font(.title2.weight(.semibold))
                Text("Choose the image generators you use. Each gets a prompt in its own style.")
                    .foregroundStyle(.secondary)
            }

            TargetChipsView()

            if controller.sourceText == nil {
                ReferencesStrip()
            }

            analyzeControl

            if let error = controller.error, controller.errorSource == .main {
                ErrorBanner(error: error) { provider in
                    controller.retry(with: provider, settings: settings)
                } onDismiss: {
                    controller.error = nil
                }
            }
        }
    }

    private var progressDetail: String {
        let declined = controller.declinedDuringRun
        if !declined.isEmpty, let current = controller.analyzingWith {
            let names = ListFormatter.localizedString(byJoining: declined.map(\.displayName))
            return "\(names) declined, so trying \(current.displayName) instead."
        }
        return "Writing \(controller.pendingTargetNames.count) prompts. This can take up to a minute."
    }

    private var buttonTitle: String {
        let adapted = controller.results.contains { $0.targetName != "Original" }
        if controller.image == nil, controller.sourceText == nil {
            return controller.results.isEmpty ? "Combine References" : "Combine Again"
        }
        if controller.image == nil { return adapted ? "Adapt Again" : "Adapt to Targets" }
        return controller.results.isEmpty ? "Analyze Image" : "Analyze Again"
    }

    @ViewBuilder
    private var analyzeControl: some View {
        let enabledCount = targets.enabledTargets.count

        VStack(alignment: .leading, spacing: 10) {
            if let provider = controller.analyzingWith {
                HStack(spacing: 14) {
                    ProgressView()
                        .controlSize(.small)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(controller.image == nil
                             ? "Writing prompts with \(provider.displayName)…"
                             : "Studying the image with \(provider.displayName)…")
                            .font(.headline)
                        Text(progressDetail)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 12)
                    Button("Stop") { controller.cancelAnalysis() }
                        .buttonStyle(.glass)
                        .help("Stop analyzing (⌘.)")
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 14)
                .glassEffect(.regular, in: .rect(cornerRadius: 18))
            } else {
                Button {
                    if controller.image == nil, let text = controller.sourceText {
                        controller.adaptText(text, expand: false, targets: targets.targets, settings: settings)
                    } else {
                        controller.analyze(targets: targets.targets, settings: settings)
                    }
                } label: {
                    Label(buttonTitle, systemImage: "sparkles")
                        .font(.title3.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 4)
                }
                .buttonStyle(.glassProminent)
                .controlSize(.extraLarge)
                .disabled(enabledCount == 0 || controller.isBusy)
                .help("Analyze the image (⌘↩)")
            }

            HStack(spacing: 8) {
                Label(settings.activeProvider.displayName, systemImage: settings.activeProvider.symbol)
                    .lineLimit(1)
                    .fixedSize()
                    .foregroundStyle(.secondary)
                Picker("Speed", selection: Binding(
                    get: { settings.speed(for: settings.activeProvider) },
                    set: { settings.setSpeed($0, for: settings.activeProvider) }
                )) {
                    ForEach(ResponseSpeed.allCases) { speed in
                        Text(speed.title).tag(speed).help(speed.hint(for: settings.activeProvider))
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .controlSize(.small)
                .help(ResponseSpeed.allCases.map { "\($0.title): \($0.hint(for: settings.activeProvider))" }.joined(separator: "\n")
                      + "\nNow using \(settings.effectiveModel(for: settings.activeProvider)).")
            }
            .font(.callout)

            HStack(spacing: 4) {
                Spacer()
                if controller.image != nil {
                    Button {
                        showingPrompt = true
                    } label: {
                        Label("View Prompt", systemImage: "text.quote")
                    }
                    .buttonStyle(.link)
                    .help("See the exact instructions sent with your image")
                }
                SettingsLink {
                    Label("Settings…", systemImage: "gearshape")
                }
                .buttonStyle(.link)
                .help("Settings (⌘,)")
                    .padding(.leading, 8)
            }
            .sheet(isPresented: $showingPrompt) {
                PromptPreviewSheet()
            }
            .font(.callout)
            .foregroundStyle(.secondary)
        }
    }
}

/// The image's dominant colours (measured on this Mac). Click a swatch to copy its hex; "Use in Prompts" works
/// the palette into every prompt.
private struct PaletteStrip: View {
    let image: LoadedImage
    @Environment(AnalysisController.self) private var controller
    @Environment(TargetStore.self) private var targets
    @Environment(SettingsStore.self) private var settings
    @State private var colors: [PaletteColor] = []
    @State private var copiedHex: String?

    var body: some View {
        HStack(spacing: 10) {
            GeometryReader { geo in
                let total = max(colors.map(\.share).reduce(0, +), 0.0001)
                HStack(spacing: 0) {
                    ForEach(colors) { color in
                        Button {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(color.hex, forType: .string)
                            copiedHex = color.hex
                        } label: {
                            Rectangle()
                                .fill(color.color)
                                .overlay {
                                    if copiedHex == color.hex {
                                        Image(systemName: "checkmark").font(.caption.bold())
                                            .foregroundStyle(.white).shadow(radius: 2)
                                    }
                                }
                        }
                        .buttonStyle(.plain)
                        .frame(width: geo.size.width * color.share / total)
                        .help("\(color.name.capitalized) · \(color.hex) · \(Int((color.share * 100).rounded()))% (click to copy)")
                    }
                }
            }
            .frame(height: 22)
            .clipShape(.capsule)
            .overlay { Capsule().strokeBorder(.separator, lineWidth: 0.5) }

            if !controller.results.isEmpty {
                Button("Use in Prompts") {
                    controller.applyPalette(colors, targets: targets.targets, settings: settings)
                }
                .buttonStyle(.glass)
                .controlSize(.small)
                .disabled(controller.isBusy || colors.isEmpty)
                .help("Describe these measured colours precisely in every prompt (keeps the old versions)")
            }
        }
        .opacity(colors.isEmpty ? 0 : 1)
        .task(id: image.id) {
            let preview = image.preview
            colors = ColorPalette.extract(from: preview)
        }
        .onChange(of: copiedHex) {
            Task { try? await Task.sleep(for: .seconds(1.2)); copiedHex = nil }
        }
    }
}
