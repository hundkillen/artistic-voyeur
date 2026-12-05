import SwiftUI

struct ContentView: View {
    @Environment(AnalysisController.self) private var controller
    @Environment(SettingsStore.self) private var settings
    @State private var showIntro = !IntroState.hasPlayed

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
            if controller.isBusy {
                BusyOverlay()
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: controller.isBusy)
        .navigationTitle("Artistic Voyeur")
        .navigationSubtitle(controller.image?.sourceName ?? "")
        .fileImporter(isPresented: $controller.isImporterPresented, allowedContentTypes: [.image]) { result in
            if case .success(let url) = result { controller.load(url: url) }
        }
        // Images opened from Finder ("Open With") or dropped on the Dock icon.
        .onOpenURL { url in
            if url.isFileURL { controller.load(url: url) }
        }
        .background(PasteImageMonitor { controller.pasteFromClipboard() })
        .overlay {
            // Everything above is already loaded; the welcome screen only covers it.
            if showIntro && settings.playIntro {
                WelcomeView {
                    showIntro = false
                }
                .transition(.opacity)
            }
        }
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
        .onAppear { IntroState.hasPlayed = true }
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

/// The intro plays once per launch, not every time the window reappears.
@MainActor
enum IntroState {
    static var hasPlayed = false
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
