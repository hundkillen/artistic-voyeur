import SwiftUI

/// The Video tab: pick a still prompt, add actions (on top of what the subject already does), choose motion,
/// camera and length, and Make Video Prompt writes one for each video generator. Video mods and the video
/// prompts sit below.
struct VideoTabView<Source: View>: View {
    @ViewBuilder var source: () -> Source
    @Environment(AnalysisController.self) private var controller
    @Environment(TargetStore.self) private var targets
    @Environment(SettingsStore.self) private var settings
    @AppStorage("animateMotion") private var motion = VideoMotion.natural.rawValue
    @AppStorage("animateCamera") private var camera = VideoCameraMove.auto.rawValue
    @AppStorage("animateSeconds") private var seconds = 8
    @AppStorage("animateSound") private var sound = true
    @FocusState private var focusedAction: Int?
    @State private var isWide = true

    private var stills: [PromptResult] { controller.cards(.image, in: targets.targets) }
    private var sourceCard: PromptResult? {
        stills.first { $0.id == controller.videoSourceID } ?? stills.first
    }
    private var hasVideoCards: Bool { !controller.cards(.video, in: targets.targets).isEmpty }

    var body: some View {
        Group {
            if isWide {
                HStack(alignment: .top, spacing: 36) {
                    source().frame(width: 260)
                    composer.frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                VStack(alignment: .leading, spacing: 28) {
                    source().frame(maxWidth: 520, alignment: .leading)
                    composer
                }
            }
        }
        .onGeometryChange(for: Bool.self) { $0.size.width >= 820 } action: { isWide = $0 }

        if hasVideoCards {
            QuickModsBar(scope: .video)
        }
        ResultsSection(kind: .video, emptyHint: "Pick a prompt above, add any actions, then Make Video Prompt.",
                       showsModActions: hasVideoCards)
    }

    // MARK: Composer

    private var composer: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Make a video prompt")
                    .font(.title2.weight(.semibold))
                Text("Starts from one of your prompts. Actions are added on top of what the subject already does; nothing is replaced.")
                    .foregroundStyle(.secondary)
            }

            if stills.isEmpty {
                noStills
            } else {
                sourcePicker
                actionsEditor
                optionsRow
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("Video generators")
                    .font(.headline)
                TargetChipsView(video: true)
            }

            makeControl

            if let error = controller.error, controller.errorSource == .main {
                ErrorBanner(error: error) { provider in
                    controller.retry(with: provider, settings: settings)
                } onDismiss: {
                    controller.error = nil
                }
            }
        }
    }

    private var noStills: some View {
        HStack(spacing: 12) {
            Image(systemName: "text.bubble")
                .font(.title2)
                .foregroundStyle(.tertiary)
            VStack(alignment: .leading, spacing: 6) {
                Text("No prompts to start from yet")
                    .font(.headline)
                Text("Analyze the image in the Analysis tab first, or make a video prompt straight from a clip.")
                    .foregroundStyle(.secondary)
                Button("Go to Analysis") { controller.workspaceTab = .analysis }
                    .buttonStyle(.glass)
                    .controlSize(.small)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.regularMaterial.opacity(0.6), in: .rect(cornerRadius: 18))
    }

    private var sourcePicker: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Text("From")
                    .font(.headline)
                Picker("From", selection: Binding(
                    get: { sourceCard?.id },
                    set: { controller.videoSourceID = $0 }
                )) {
                    ForEach(stills) { card in
                        Text(card.targetName).tag(Optional(card.id))
                    }
                }
                .labelsHidden()
                .fixedSize()
                Spacer(minLength: 0)
            }
            if let card = sourceCard {
                Text(card.prompt)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
                    .textSelection(.enabled)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.background.opacity(0.45), in: .rect(cornerRadius: 12))
                    .help(card.prompt)
            }
        }
    }

    private var actionsEditor: some View {
        @Bindable var controller = controller
        return VStack(alignment: .leading, spacing: 8) {
            Text("Actions")
                .font(.headline)
            GlassEffectContainer(spacing: 8) {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(controller.videoActions.indices, id: \.self) { index in
                        HStack(spacing: 8) {
                            Image(systemName: "plus.circle.fill")
                                .foregroundStyle(.tint)
                            TextField("Action", text: $controller.videoActions[index],
                                      prompt: Text(index == 0 ? "e.g. talks on the phone (optional)" : "another action"))
                                .textFieldStyle(.plain)
                                .focused($focusedAction, equals: index)
                                .onSubmit { addAction() }
                            if controller.videoActions.count > 1 {
                                Button {
                                    removeAction(at: index)
                                } label: {
                                    Image(systemName: "minus.circle.fill")
                                        .foregroundStyle(.secondary)
                                }
                                .buttonStyle(.plain)
                                .help("Remove this action")
                                .accessibilityLabel("Remove action")
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)
                        .glassEffect(.regular, in: .rect(cornerRadius: 14))
                    }
                }
            }
            HStack {
                Button {
                    addAction()
                } label: {
                    Label("Add Another Action", systemImage: "plus")
                }
                .buttonStyle(.glass)
                .controlSize(.small)
                Spacer()
                Text("Leave empty to just bring the prompt to life.")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
        }
    }

    private var optionsRow: some View {
        FlowLayout(spacing: 12) {
            labeled("Motion") {
                Picker("Motion", selection: $motion) {
                    ForEach(VideoMotion.allCases) { Text($0.title).tag($0.rawValue).help($0.instruction) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
            }
            labeled("Camera") {
                Picker("Camera", selection: $camera) {
                    ForEach(VideoCameraMove.allCases) { Text($0.title).tag($0.rawValue) }
                }
                .labelsHidden()
                .fixedSize()
            }
            labeled("Length") {
                Picker("Length", selection: $seconds) {
                    ForEach([5, 8, 10, 15], id: \.self) { Text("\($0) s").tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
            }
            Toggle("Sound", isOn: $sound)
                .toggleStyle(.switch)
                .controlSize(.small)
                .help("Describe fitting sound (ambience, effects or music)")
        }
        .font(.callout)
    }

    private func labeled(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        HStack(spacing: 6) {
            Text(title).foregroundStyle(.secondary)
            content()
        }
    }

    @ViewBuilder
    private var makeControl: some View {
        let working = controller.isBusy && controller.job == .working("Writing video prompts")
        HStack(spacing: 10) {
            if working {
                HStack(spacing: 14) {
                    ProgressView().controlSize(.small)
                    Text(controller.busyDescription)
                        .font(.headline)
                    Spacer(minLength: 12)
                    Button("Stop") { controller.cancelAnalysis() }
                        .buttonStyle(.glass)
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 14)
                .glassEffect(.regular, in: .rect(cornerRadius: 18))
            } else {
                Button(action: make) {
                    Label(hasVideoCards ? "Make Video Prompt Again" : "Make Video Prompt", systemImage: "film")
                        .font(.title3.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 4)
                }
                .buttonStyle(.glassProminent)
                .controlSize(.extraLarge)
                .disabled(sourceCard == nil || targets.videoTargets.isEmpty || controller.isBusy)
                .help(targets.videoTargets.isEmpty
                      ? "Add a video target in Settings → Targets first"
                      : "Write video prompts for the selected video generators (all of them if none is selected)")
            }
            Button {
                controller.styleSeed = StyleSeed(forVideo: true)
            } label: {
                Label("From a Clip…", systemImage: "film.stack")
                    .padding(.vertical, 4)
            }
            .buttonStyle(.glass)
            .controlSize(.extraLarge)
            .disabled(controller.isBusy)
            .help("Make a video prompt from frames of a video clip (made on this Mac)")
        }
    }

    // MARK: Actions

    private func addAction() {
        guard !(controller.videoActions.last ?? "").trimmingCharacters(in: .whitespaces).isEmpty else {
            focusedAction = controller.videoActions.count - 1
            return
        }
        controller.videoActions.append("")
        focusedAction = controller.videoActions.count - 1
    }

    private func removeAction(at index: Int) {
        guard controller.videoActions.indices.contains(index) else { return }
        focusedAction = nil
        controller.videoActions.remove(at: index)
        if controller.videoActions.isEmpty { controller.videoActions = [""] }
    }

    private func make() {
        guard let card = sourceCard else { return }
        controller.makeVideo(
            from: card.id, actions: controller.videoActions,
            motion: (VideoMotion(rawValue: motion) ?? .natural).instruction,
            camera: (VideoCameraMove(rawValue: camera) ?? .auto).instruction,
            seconds: seconds, sound: sound, targets: targets.targets, settings: settings
        )
    }
}

/// How much moves in a video prompt.
enum VideoMotion: String, CaseIterable, Identifiable {
    case still, natural, dynamic
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
    var instruction: String {
        switch self {
        case .still: "almost a living photo: subtle movement only (breathing, hair or fabric in the air, light flicker)"
        case .natural: "natural, unhurried movement that fits the scene"
        case .dynamic: "energetic, clearly visible action and movement"
        }
    }
}

/// The camera move in a video prompt.
enum VideoCameraMove: String, CaseIterable, Identifiable {
    case auto, locked, pushIn, pullOut, orbit, pan, tracking, handheld, crane
    var id: String { rawValue }
    var title: String {
        switch self {
        case .auto: "Let the AI choose"
        case .locked: "Locked off (static)"
        case .pushIn: "Slow push in"
        case .pullOut: "Slow pull out"
        case .orbit: "Orbit around subject"
        case .pan: "Slow pan"
        case .tracking: "Tracking shot"
        case .handheld: "Handheld"
        case .crane: "Crane up"
        }
    }
    var instruction: String {
        self == .auto ? "choose one simple camera move that suits the shot" : title.lowercased()
    }
}
