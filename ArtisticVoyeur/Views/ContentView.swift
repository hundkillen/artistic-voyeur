import SwiftUI

struct ContentView: View {
    @Environment(AnalysisController.self) private var controller
    @Environment(SettingsStore.self) private var settings
    @Environment(TargetStore.self) private var targets
    @Environment(\.controlActiveState) private var activeState

    /// Changes when something a "do this first" error asked for may have been done.
    private var errorConditions: String {
        "\(targets.enabledTargets.count)|\(controller.references.map(\.aspects.count))|\(DepthModelStore.shared.isReady)|\(activeState == .key)"
    }

    var body: some View {
        @Bindable var controller = controller

        NavigationSplitView(columnVisibility: Binding(
            get: { settings.showHistory ? .all : .detailOnly },
            set: { settings.showHistory = $0 != .detailOnly }
        )) {
            SidebarView()
                .navigationSplitViewColumnWidth(min: 200, ideal: 230, max: 320)
        } detail: {
            WorkspaceView()
        }
        // While the AI works, the window greys out and the overlay swallows clicks and scrolling
        // (Stop stays available). Not using .disabled here: re-enabling it can leave scroll views stuck.
        .overlay {
            // Always in the hierarchy; hidden and click-through when idle. (A conditional view with a
            // fade-out transition could linger invisibly and keep swallowing clicks.)
            BusyOverlay()
                .opacity(controller.isBusy ? 1 : 0)
                .allowsHitTesting(controller.isBusy)
                .accessibilityHidden(!controller.isBusy)
                .animation(.easeInOut(duration: 0.2), value: controller.isBusy)
        }
        .onChange(of: errorConditions) { controller.clearResolvedError(enabledTargets: targets.enabledTargets.count) }
        .navigationTitle("Artistic Voyeur")
        .navigationSubtitle(controller.image?.sourceName ?? "")
        .sheet(isPresented: $controller.isBatchPresented) { BatchSheet() }
        .sheet(item: $controller.styleSeed) { seed in StyleFromImagesSheet(seed: seed) }
        .sheet(item: $controller.pendingModQuestion) { question in
            ModQuestionSheet(question: question)
        }
        .sheet(item: $controller.characterQuestion) { question in
            CharacterQuestionSheet(question: question)
        }
        .fileImporter(isPresented: $controller.isImporterPresented, allowedContentTypes: [.image]) { result in
            if case .success(let url) = result { controller.load(url: url) }
        }
        // Images opened from Finder ("Open With") or dropped on the Dock icon.
        .onOpenURL { url in
            if url.isFileURL { controller.load(url: url) } else { QuickAnalyze.shared.handle(url) }
        }
        .background(PasteImageMonitor { controller.pasteFromClipboard() })
        .overlay(alignment: .bottom) {
            if let toast = controller.toast {
                HStack(spacing: 12) {
                    Label(toast.message, systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.primary)
                    if let id = toast.entryID {
                        Button("Open") {
                            controller.toast = nil
                            Task { await controller.open(id) }
                        }
                        .buttonStyle(.glassProminent)
                        .controlSize(.small)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .glassEffect(.regular, in: .capsule)
                .padding(.bottom, 24)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.spring(duration: 0.35), value: controller.toast)
        .task { await controller.restoreLastEntry() }
        .onAppear {
            // Debug aid for screenshots: launch with `-AVForceAppearance dark` (or light).
            switch UserDefaults.standard.string(forKey: "AVForceAppearance") {
            case "dark": NSApp.appearance = NSAppearance(named: .darkAqua)
            case "light": NSApp.appearance = NSAppearance(named: .aqua)
            default: break
            }
        }
    }
}

/// Greys out the window while the AI works, with what's happening and a Stop button.
private struct BusyOverlay: View {
    @Environment(AnalysisController.self) private var controller

    var body: some View {
        ZStack {
            Rectangle()
                .fill(.black.opacity(0.28))
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture {}   // swallow clicks
                .gesture(DragGesture(minimumDistance: 0))

            VStack(spacing: 14) {
                ProgressView()
                    .controlSize(.large)
                Text(controller.busyDescription)
                    .font(.headline)
                    .multilineTextAlignment(.center)
                if !controller.declinedDuringRun.isEmpty {
                    Text(ListFormatter.localizedString(byJoining: controller.declinedDuringRun.map(\.displayName)) + " declined, trying the next one.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                Button {
                    controller.cancelAnalysis()
                } label: {
                    Label("Stop", systemImage: "stop.fill")
                }
                .buttonStyle(.glass)
                .keyboardShortcut(".", modifiers: .command)
                .help("Stop (⌘.)")
            }
            .padding(28)
            .frame(minWidth: 280)
            .glassEffect(.regular, in: .rect(cornerRadius: 28))
        }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
    }
}
