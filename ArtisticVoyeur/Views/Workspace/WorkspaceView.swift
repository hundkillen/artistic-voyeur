import SwiftUI

/// The main area: a drop zone when empty, the image and its prompts once loaded.
struct WorkspaceView: View {
    @Environment(AnalysisController.self) private var controller
    @Environment(SettingsStore.self) private var settings
    @State private var isDropTargeted = false

    var body: some View {
        @Bindable var controller = controller

        ZStack {
            if controller.hasWork, !controller.isComposingText {
                LoadedWorkspaceView(image: controller.image)
                    .transition(.opacity)
            } else {
                VStack(spacing: 16) {
                    Picker("Start with", selection: $controller.startMode) {
                        Label("Image", systemImage: "photo").tag(AnalysisController.StartMode.image)
                        Label("Text", systemImage: "text.quote").tag(AnalysisController.StartMode.text)
                        Label("References", systemImage: "square.on.square").tag(AnalysisController.StartMode.references)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 380)
                    .help("Start from an image, or from a prompt you type (⌘N / ⌥⌘N)")

                    switch controller.startMode {
                    case .image:
                        DropZoneView(isTargeted: isDropTargeted)
                        EmptyStateControls()
                    case .text:
                        TextStartView()
                    case .references:
                        ReferenceStartView()
                        EmptyStateControls()
                    }
                }
                .padding(32)
                .transition(.opacity.combined(with: .scale(scale: 0.98)))
            }

            if controller.isLoadingImage {
                ProgressView()
                    .controlSize(.large)
                    .padding(24)
                    .glassEffect(.regular, in: .rect(cornerRadius: 20))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { Backdrop(image: controller.image) }
        .animation(.smooth(duration: 0.35), value: controller.image?.id)
        .animation(.smooth(duration: 0.3), value: controller.hasWork && !controller.isComposingText)
        .animation(.smooth(duration: 0.25), value: controller.startMode)
        .fileImporter(isPresented: $controller.isReferenceImporterPresented, allowedContentTypes: [.image], allowsMultipleSelection: true) { result in
            if case .success(let urls) = result { controller.addReferences(urls.map { .file($0) }) }
        }
        .onDrop(of: ImageImporter.dropTypes, isTargeted: $isDropTargeted) { providers in
            controller.handleDrop(providers)
        }
        .overlay {
            // Replacing an already-loaded image by dropping a new one.
            if isDropTargeted, controller.image != nil {
                RoundedRectangle(cornerRadius: 24)
                    .strokeBorder(Color.accentColor, lineWidth: 3)
                    .background(Color.accentColor.opacity(0.08), in: .rect(cornerRadius: 24))
                    .overlay {
                        Label("Drop to replace the image", systemImage: "photo.badge.arrow.down")
                            .font(.title3.weight(.semibold))
                            .padding(.horizontal, 20)
                            .padding(.vertical, 12)
                            .glassEffect(.regular, in: .capsule)
                    }
                    .padding(12)
                    .allowsHitTesting(false)
            }
        }
        .toolbar { toolbarContent }
        .inspector(isPresented: $controller.isTimelineShown) {
            InspectorContainer()
                .inspectorColumnWidth(min: 300, ideal: 360, max: 480)
        }
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        if controller.hasWork, !controller.isComposingText {
            ToolbarItem(placement: .principal) {
                WorkspaceTabPicker()
            }
        }

        ToolbarItemGroup(placement: .primaryAction) {
            Button {
                controller.isImporterPresented = true
            } label: {
                Label("Open Image", systemImage: "photo.badge.plus")
            }
            .help("Open an image (⌘O)")
            .disabled(controller.isBusy)

            Button {
                controller.pasteFromClipboard()
            } label: {
                Label("Paste Image", systemImage: "doc.on.clipboard")
            }
            .help("Paste an image from the clipboard (⌘V)")
            .disabled(controller.isBusy)
        }

        ToolbarItem(placement: .primaryAction) {
            SettingsLink {
                Label("Settings", systemImage: "gearshape")
            }
            .help("Settings (⌘,)")
        }

        ToolbarItem(placement: .primaryAction) {
            Button {
                if controller.isTimelineShown && controller.inspectorMode == .chat {
                    controller.isTimelineShown = false
                } else {
                    controller.showChat()
                }
            } label: {
                Label("Chat with \(settings.displayAssistantName)", systemImage: "bubble.left.and.text.bubble.right")
            }
            .disabled(controller.results.isEmpty)
            .help("Chat with \(settings.displayAssistantName) to change the prompts (⇧⌘A)")
        }

        ToolbarItem(placement: .primaryAction) {
            Button {
                if controller.isTimelineShown && controller.inspectorMode == .timeline {
                    controller.isTimelineShown = false
                } else {
                    controller.showTimeline(for: nil)
                }
            } label: {
                Label("History Timeline", systemImage: "clock.arrow.circlepath")
            }
            .disabled(controller.results.isEmpty)
            .help("History Timeline: every change to the prompts (⌥⌘T)")
        }

        ToolbarItem(placement: .navigation) {
            NewSessionMenu()
                .disabled(controller.isBusy)
        }

        ToolbarItem(placement: .navigation) {
            SurpriseMenu()
        }

        // A folder batch keeps running when its window is closed: show its progress here.
        if BatchRunner.shared.isRunning {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    controller.isBatchPresented = true
                } label: {
                    let runner = BatchRunner.shared
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.small)
                        Text("Folder \(runner.finishedCount)/\(runner.finishedCount + runner.pendingCount + (runner.items.contains { $0.status == .working } ? 1 : 0))")
                            .monospacedDigit()
                    }
                }
                .help("A folder is being analyzed. Click to see it or stop it.")
            }
        }
    }
}

/// A soft background for the glass to sit on: a gentle gradient, or a blurred
/// wash of the loaded image so the window takes on its colors.
private struct Backdrop: View {
    var image: LoadedImage?
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ZStack {
            Rectangle().fill(.background)
            if let image {
                Image(nsImage: image.preview)
                    .resizable()
                    .scaledToFill()
                    .blur(radius: 90, opaque: true)
                    .opacity(colorScheme == .dark ? 0.35 : 0.28)
                    .transition(.opacity)
            } else {
                AmbientGradient()
                    .transition(.opacity)
            }
        }
        .clipped()
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}

/// Targets, Tasteful and a disabled Analyze button, usable before an image is added.
private struct EmptyStateControls: View {
    var body: some View {
        HStack(alignment: .center, spacing: 28) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Write prompts for")
                    .font(.headline)
                TargetChipsView()
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            VStack(spacing: 6) {
                Button {} label: {
                    Label("Analyze Image", systemImage: "sparkles")
                        .font(.headline)
                        .padding(.horizontal, 6)
                }
                .buttonStyle(.glassProminent)
                .controlSize(.extraLarge)
                .disabled(true)
                Text("Add an image first")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(22)
        .glassEffect(.regular, in: .rect(cornerRadius: 28))
    }
}

/// Start from a typed prompt: a big glass editor, the target chips and Tasteful, then
/// "Create Prompt" (no AI call) or "Adapt to Targets" (rewrites it for each checked target).
private struct TextStartView: View {
    @Environment(AnalysisController.self) private var controller
    @Environment(TargetStore.self) private var targets
    @Environment(SettingsStore.self) private var settings
    @AppStorage("expandShortIdeas") private var expand = true
    @State private var text = ""
    @FocusState private var focused: Bool

    private var trimmed: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var isShort: Bool { trimmed.split(whereSeparator: \.isWhitespace).count < 12 }

    var body: some View {
        VStack(spacing: 16) {
            // Scrolls only when references need more room than the window has; otherwise the editor fills it.
            GeometryReader { area in
                ScrollView {
                    VStack(spacing: 16) {
                        ZStack(alignment: .topLeading) {
                            if text.isEmpty {
                                Text("Paste or write a prompt… or just an idea, like “woman by a window at dusk”.")
                                    .font(.title3)
                                    .foregroundStyle(.tertiary)
                                    .padding(.horizontal, 22)
                                    .padding(.vertical, 20)
                                    .allowsHitTesting(false)
                            }
                            TextEditor(text: $text)
                                .font(.title3)
                                .scrollContentBackground(.hidden)
                                .padding(16)
                                .focused($focused)
                        }
                        .frame(maxWidth: .infinity, minHeight: 110, maxHeight: .infinity)
                        .glassEffect(.regular, in: .rect(cornerRadius: 32))
                        .onAppear { focused = true }

                        ReferencesStrip(compactWhenEmpty: true)
                    }
                    .frame(minHeight: area.size.height)
                }
                .scrollBounceBehavior(.basedOnSize)
            }

            HStack(alignment: .center, spacing: 28) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Write prompts for")
                        .font(.headline)
                    TargetChipsView()
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                VStack(alignment: .trailing, spacing: 10) {
                    Toggle("Expand short ideas", isOn: $expand)
                        .toggleStyle(.checkbox)
                        .help("Flesh a short idea out into a detailed prompt (lighting, lens, composition, mood) before adapting")
                    GlassEffectContainer(spacing: 10) {
                        HStack(spacing: 10) {
                            Button("Create Prompt") { controller.startFromText(text) }
                                .buttonStyle(.glass)
                                .controlSize(.large)
                                .help("Use your text exactly as typed as a prompt card, then add mods, Tom, rating… No AI call. Bring references in with Apply to Prompts.")
                            Button {
                                controller.adaptText(text, expand: expand && isShort, targets: targets.targets, settings: settings)
                            } label: {
                                Label("Adapt to Targets", systemImage: "sparkles")
                                    .font(.headline)
                            }
                            .buttonStyle(.glassProminent)
                            .controlSize(.large)
                            .keyboardShortcut(.return, modifiers: .command)
                            .help("Rewrite it for each checked generator, with what your references are tagged for (⌘↩)")
                            .disabled(targets.enabledTargets.isEmpty)
                        }
                    }
                    .disabled(trimmed.isEmpty || controller.isBusy)
                }
            }
            .padding(22)
            .glassEffect(.regular, in: .rect(cornerRadius: 28))

            if let error = controller.error, controller.errorSource == .main {
                ErrorBanner(error: error) { provider in
                    controller.retry(with: provider, settings: settings)
                } onDismiss: {
                    controller.error = nil
                }
            }
        }
    }
}

/// Start a casting board: references only, no main image.
private struct ReferenceStartView: View {
    @Environment(AnalysisController.self) private var controller
    @State private var isTargeted = false

    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: "square.on.square")
                .font(.system(size: 44, weight: .light))
                .foregroundStyle(isTargeted ? Color.accentColor : .secondary)
                .frame(width: 100, height: 100)
                .glassEffect(.regular, in: .circle)
            Text("Build from references")
                .font(.largeTitle.weight(.semibold))
            Text("Drop several images and pick what each one gives: pose from one, hair from another, the outfit from a third. Only those parts are sent.")
                .font(.title3)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 520)
            GlassEffectContainer(spacing: 12) {
                HStack(spacing: 12) {
                    Button {
                        controller.isReferenceImporterPresented = true
                    } label: {
                        Label("Choose Images…", systemImage: "photo.on.rectangle")
                    }
                    .buttonStyle(.glassProminent)
                    Button {
                        controller.pasteReference()
                    } label: {
                        Label("Paste", systemImage: "doc.on.clipboard")
                    }
                    .buttonStyle(.glass)
                }
                .controlSize(.extraLarge)
            }
            if controller.isAddingReferences { ProgressView("Finding poses and faces on your Mac…").controlSize(.small) }
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .glassEffect(.regular.tint(isTargeted ? Color.accentColor.opacity(0.18) : nil), in: .rect(cornerRadius: 36))
        .onDrop(of: ImageImporter.dropTypes, isTargeted: $isTargeted) { providers in
            controller.addReferencesFromDrop(providers)
        }
    }
}

/// "New" with a menu: image analysis, text prompt or references.
struct NewSessionMenu: View {
    @Environment(AnalysisController.self) private var controller

    var body: some View {
        Menu {
            Button("New Image Analysis") { controller.newSession(.image) }
            Button("Create Prompt (from Text)") { controller.newSession(.text) }
            Button("New from References") { controller.newSession(.references) }
            Divider()
            Button("Analyze Folder…") { controller.isBatchPresented = true }
        } label: {
            Label("New", systemImage: "square.and.pencil")
        } primaryAction: {
            controller.newSession(controller.startMode)
        }
        .help("New (⌘N). Your current work is already saved in History.")
    }
}

/// "Surprise Me": new prompts in your taste, learned from your 1–10 ratings.
struct SurpriseMenu: View {
    @Environment(AnalysisController.self) private var controller
    @Environment(TargetStore.self) private var targets
    @Environment(ModStore.self) private var mods
    @Environment(SettingsStore.self) private var settings

    var body: some View {
        Menu {
            ForEach(1...3, id: \.self) { count in
                Button(count == 1 ? "1 Prompt" : "\(count) Prompts") { run(count) }
            }
            Divider()
            Text("Learned from \(controller.ratedPrompts().count) rated prompts")
        } label: {
            if controller.isSurprising {
                Label("Surprising…", systemImage: "hourglass")
            } else {
                Label("Surprise Me", systemImage: "dice")
            }
        } primaryAction: {
            run(1)
        }
        .disabled(controller.isBusy)
        .help("Surprise Me: new prompts in your taste, learned from your ratings")
    }

    private func run(_ count: Int) {
        controller.surprise(count: count, targets: targets.targets, mods: mods.mods, settings: settings)
    }
}
