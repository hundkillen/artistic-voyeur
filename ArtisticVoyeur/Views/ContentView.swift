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
