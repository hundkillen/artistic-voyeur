import SwiftUI

/// The main window's four tabs (picked in the toolbar, ⌘1–⌘4). Each shows the same session:
/// Analysis (image, targets, Analyze, prompts), Mods (compact image, a big Quick Mods area, prompts),
/// Video (video prompts) and Character Card.
struct LoadedWorkspaceView: View {
    /// nil for a session that started from text.
    let image: LoadedImage?
    @Environment(AnalysisController.self) private var controller
    /// Side by side when there's room, stacked in narrow windows.
    @State private var isWide = true

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 32) {
                switch controller.workspaceTab {
                case .analysis: analysisTab
                case .mods: modsTab
                case .video: VideoTabView(source: { compactSource })
                case .card: cardTab
                }
            }
            .padding(32)
            .frame(maxWidth: 1400)
            .frame(maxWidth: .infinity)
            .animation(.smooth(duration: 0.25), value: controller.workspaceTab)
        }
        .scrollEdgeEffectStyle(.soft, for: .top)
        .onGeometryChange(for: Bool.self) { $0.size.width >= 880 } action: { isWide = $0 }
    }

    @ViewBuilder
    private var analysisTab: some View {
        sideBySide(sourceWidth: 400) { source(compact: false) } panel: { AnalyzePanel() }
        ResultsSection(kind: .image)
    }

    @ViewBuilder
    private var modsTab: some View {
        sideBySide(sourceWidth: 260) { compactSource } panel: { QuickModsBar(scope: .image, maxListHeight: 420) }
        ResultsSection(kind: .image, emptyHint: "Analyze the image in the Analysis tab (⌘1) to get prompts to mod.")
    }

    @ViewBuilder
    private var cardTab: some View {
        if image != nil {
            sideBySide(sourceWidth: 340) { source(compact: false) } panel: { CharacterCardView() }
        } else {
            ContentUnavailableView {
                Label("Character Cards need an image", systemImage: "person.crop.rectangle")
            } description: {
                Text("Open or drop an image to build a roleplay character card from it.")
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 40)
        }
    }

    private var compactSource: some View { source(compact: true) }

    @ViewBuilder
    private func sideBySide<Source: View, Panel: View>(sourceWidth: CGFloat, @ViewBuilder source: () -> Source,
                                                     @ViewBuilder panel: () -> Panel) -> some View {
        if isWide {
            HStack(alignment: .top, spacing: 36) {
                source().frame(width: sourceWidth)
                panel().frame(maxWidth: .infinity, alignment: .leading)
            }
        } else {
            VStack(alignment: .leading, spacing: 28) {
                source().frame(maxWidth: 520, alignment: .leading)
                panel()
            }
        }
    }

    @ViewBuilder
    private func source(compact: Bool) -> some View {
        if let image {
            ImagePreview(image: image, compact: compact)
        } else if let text = controller.sourceText {
            TextSourceCard(text: text, compact: compact)
        } else {
            CastingBoardCard()
        }
    }
}

/// The toolbar's tab picker (centered, glass, ⌘1–⌘4 in the View menu).
struct WorkspaceTabPicker: View {
    @Environment(AnalysisController.self) private var controller

    var body: some View {
        @Bindable var controller = controller
        Picker("Tab", selection: $controller.workspaceTab) {
            ForEach(AnalysisController.WorkspaceTab.allCases) { tab in
                Label(tab.title, systemImage: tab.symbol).tag(tab)
            }
        }
        .pickerStyle(.segmented)
        .labelStyle(.titleAndIcon)
        .labelsHidden()
        .fixedSize()
        .help("Analysis ⌘1 · Mods ⌘2 · Video ⌘3 · Character Card ⌘4")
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
    var compact = false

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
            .frame(maxHeight: compact ? 200 : 360)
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
    /// Mods and Video tabs: just the picture and its name.
    var compact = false
    @Environment(AnalysisController.self) private var controller
    @Environment(TargetStore.self) private var targets
    @Environment(SettingsStore.self) private var settings

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Image(nsImage: image.preview)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .overlay { FocusRegionOverlay() }
                .clipShape(.rect(cornerRadius: 18))
                .frame(maxWidth: .infinity, maxHeight: compact ? 320 : 440, alignment: .leading)
                .shadow(color: .black.opacity(0.18), radius: 18, y: 8)

            if compact {
                Text(image.sourceName ?? "Pasted image")
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } else {
                details
            }
        }
    }

    @ViewBuilder
    private var details: some View {
        FocusRegionControls()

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

        if let camera = image.camera {
            CameraInfoChip(camera: camera)
        }

        if controller.effectiveMainDepthMode != .off {
            HStack(spacing: 10) {
                if let map = controller.mainDepthMap {
                    DepthThumbnail(image: map, name: ((image.sourceName ?? "Image") as NSString).deletingPathExtension + " depth") {
                        withAnimation(.snappy) { controller.useMainDepthMapAsPose() }
                    }
                } else if controller.isMakingDepthMap {
                    ProgressView().controlSize(.small)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(controller.isMakingDepthMap ? "Making depth map…" : "Depth map")
                        .font(.callout.weight(.medium))
                    Text(controller.mainDepthMode == .onlyMap ? "Only the map is sent; the photo stays here" : "Sent with the photo for an exact pose")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if let map = controller.mainDepthMap {
                    Spacer(minLength: 0)
                    Button {
                        DepthLibraryActions.save(ReferenceVision.pngData(map), sourceName: image.sourceName ?? "Image", controller: controller)
                    } label: {
                        Label("Save", systemImage: "square.and.arrow.down")
                    }
                    .buttonStyle(.glass)
                    .controlSize(.small)
                    .help("Save this depth map to the Depth Library")
                }
            }
            .transition(.opacity)
        }

        PaletteStrip(image: image)

        if controller.workspaceTab == .analysis {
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
        let enabledCount = targets.enabledTargets.filter { !$0.isVideo }.count

        VStack(alignment: .leading, spacing: 10) {
            if let provider = controller.analyzingWith {
                HStack(spacing: 14) {
                    ProgressView()
                        .controlSize(.small)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(controller.isWaitingForDepth
                             ? "Making depth map…"
                             : controller.image == nil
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

            if controller.image != nil {
                MainDepthPicker()
                LockCharacterPicker()
            }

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

/// Draw a box on the image to focus the analysis there. Dims everything outside the box.
private struct FocusRegionOverlay: View {
    @Environment(AnalysisController.self) private var controller
    @State private var dragStart: CGPoint?
    @State private var dragRect: CGRect?

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let shown = dragRect ?? controller.focusRegion
            ZStack(alignment: .topLeading) {
                if let shown {
                    let rect = CGRect(x: shown.minX * size.width, y: shown.minY * size.height,
                                      width: shown.width * size.width, height: shown.height * size.height)
                    Rectangle()
                        .fill(.black.opacity(0.45))
                        .reverseMask { Rectangle().frame(width: rect.width, height: rect.height).offset(x: rect.minX, y: rect.minY)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading) }
                    RoundedRectangle(cornerRadius: 4)
                        .strokeBorder(.white, style: StrokeStyle(lineWidth: 2, dash: controller.isDrawingFocus ? [6, 4] : []))
                        .shadow(color: .black.opacity(0.4), radius: 3)
                        .frame(width: rect.width, height: rect.height)
                        .offset(x: rect.minX, y: rect.minY)
                }
                if controller.isDrawingFocus && shown == nil {
                    Label("Drag a box over the area to focus on", systemImage: "viewfinder")
                        .font(.callout.weight(.medium))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .glassEffect(.regular, in: .capsule)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .frame(width: size.width, height: size.height)
            .contentShape(.rect)
            .allowsHitTesting(controller.isDrawingFocus)
            .gesture(
                DragGesture(minimumDistance: 4)
                    .onChanged { value in
                        let start = dragStart ?? value.startLocation
                        dragStart = start
                        dragRect = Self.normalized(from: start, to: value.location, in: size)
                    }
                    .onEnded { value in
                        let rect = Self.normalized(from: dragStart ?? value.startLocation, to: value.location, in: size)
                        dragStart = nil
                        dragRect = nil
                        if rect.width > 0.03, rect.height > 0.03 {
                            controller.focusRegion = rect
                            controller.isDrawingFocus = false
                        }
                    }
            )
            .onHover { inside in
                guard controller.isDrawingFocus else { return }
                if inside { NSCursor.crosshair.push() } else { NSCursor.pop() }
            }
        }
        .accessibilityHidden(!controller.isDrawingFocus && controller.focusRegion == nil)
    }

    private static func normalized(from a: CGPoint, to b: CGPoint, in size: CGSize) -> CGRect {
        guard size.width > 0, size.height > 0 else { return .zero }
        let x0 = min(max(min(a.x, b.x) / size.width, 0), 1), x1 = min(max(max(a.x, b.x) / size.width, 0), 1)
        let y0 = min(max(min(a.y, b.y) / size.height, 0), 1), y1 = min(max(max(a.y, b.y) / size.height, 0), 1)
        return CGRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0)
    }
}

private extension View {
    /// Cuts `mask` out of the view.
    func reverseMask<Mask: View>(@ViewBuilder _ mask: () -> Mask) -> some View {
        self.mask {
            Rectangle().overlay { mask().blendMode(.destinationOut) }.compositingGroup()
        }
    }
}

/// "Focus Area" button under the image, and once a box exists: Emphasize / Only This Area and Clear.
private struct FocusRegionControls: View {
    @Environment(AnalysisController.self) private var controller

    var body: some View {
        @Bindable var controller = controller
        HStack(spacing: 8) {
            Button {
                withAnimation(.snappy) { controller.isDrawingFocus.toggle() }
            } label: {
                Label(controller.focusRegion == nil ? "Focus Area" : "Redraw", systemImage: "viewfinder")
            }
            .buttonStyle(.glass)
            .help("Drag a box over the part of the image the prompt should focus on")

            if controller.focusRegion != nil {
                Picker("Focus", selection: $controller.focusOnly) {
                    Text("Emphasize").tag(false)
                    Text("Only This Area").tag(true)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                .help("Emphasize: the whole image, with this area described in extra detail. Only This Area: just the crop is analyzed.")

                Button {
                    withAnimation(.snappy) {
                        controller.focusRegion = nil
                        controller.focusOnly = false
                        controller.isDrawingFocus = false
                    }
                } label: {
                    Label("Clear", systemImage: "xmark")
                }
                .buttonStyle(.glass)
                .help("Use the whole image again")
            }
            Spacer(minLength: 0)
        }
        .controlSize(.small)
    }
}

/// Small chip with the photo's camera settings (read on-device from EXIF and passed to the analysis as facts).
private struct CameraInfoChip: View {
    let camera: CameraInfo

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "camera.aperture")
                .foregroundStyle(.tint)
            if let name = camera.camera {
                Text(name).fontWeight(.medium).lineLimit(1)
            }
            if !camera.settingsLine.isEmpty {
                Text(camera.settingsLine)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .font(.caption)
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(.regularMaterial, in: .capsule)
        .overlay(Capsule().strokeBorder(.quaternary))
        .help(camera.details + "\n\nRead from the photo’s EXIF and given to the AI as facts.")
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Camera data: " + camera.details.replacingOccurrences(of: "\n", with: ", "))
    }
}

/// "Depth Map: Off / With Photo / Only Map" under Analyze. Asks to download the model the first time.
private struct MainDepthPicker: View {
    @Environment(AnalysisController.self) private var controller
    @State private var store = DepthModelStore.shared
    @State private var showingDownload = false
    @State private var wanted: AnalysisController.MainDepthMode = .off

    var body: some View {
        HStack(spacing: 8) {
            Label("Depth Map", systemImage: "square.3.layers.3d.down.right")
                .lineLimit(1)
                .fixedSize()
                .foregroundStyle(.secondary)
            Picker("Depth Map", selection: Binding(
                get: { controller.mainDepthMode },
                set: { mode in
                    if mode != .off && !store.isReady {
                        wanted = mode
                        showingDownload = true
                    } else {
                        withAnimation(.snappy) { controller.mainDepthMode = mode }
                    }
                }
            )) {
                ForEach(AnalysisController.MainDepthMode.allCases, id: \.self) { mode in
                    Text(mode.title).tag(mode).help(mode.help)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .controlSize(.small)
            .disabled(controller.hasDepthReference)
            .help(controller.hasDepthReference
                  ? "Pose comes from the depth reference, so no depth map of the main image is made or sent."
                  : AnalysisController.MainDepthMode.allCases.map { "\($0.title): \($0.help)" }.joined(separator: "\n"))
            .popover(isPresented: $showingDownload, arrowEdge: .bottom) {
                DepthModelPrompt {
                    showingDownload = false
                    withAnimation(.snappy) { controller.mainDepthMode = wanted }
                }
            }
        }
        .font(.callout)
        if controller.hasDepthReference {
            Label("Pose comes from the depth reference", systemImage: "figure.stand")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}
