import SwiftUI

struct ContentView: View {
    @Environment(AnalysisController.self) private var controller
    @Environment(SettingsStore.self) private var settings
    @State private var showIntro = !IntroState.hasPlayed

    var body: some View {
        @Bindable var controller = controller

        NavigationSplitView {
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
