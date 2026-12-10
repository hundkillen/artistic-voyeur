import AppKit
import Carbon.HIToolbox

/// "Analyze in Artistic Voyeur" from anywhere: the browser right-click menu (artisticvoyeur:// links from the
/// Chrome extension), the Services menu, the menu bar icon and a global shortcut (default ⌃⌥A) for the
/// image on the clipboard.
@MainActor
final class QuickAnalyze: NSObject {
    static let shared = QuickAnalyze()

    private weak var controller: AnalysisController?
    private weak var targets: TargetStore?
    private weak var settings: SettingsStore?
    private var hotKey: EventHotKeyRef?
    private var handler: EventHandlerRef?

    func configure(controller: AnalysisController, targets: TargetStore, settings: SettingsStore) {
        self.controller = controller
        self.targets = targets
        self.settings = settings
        NSApp.servicesProvider = self
        NSUpdateDynamicServices()
        setHotKey(enabled: settings.globalShortcut, shortcut: settings.hotKey)
    }

    // MARK: Services menu

    /// Called by macOS for the "Analyze in Artistic Voyeur" service (NSMessage = analyzeImage).
    @objc func analyzeImage(_ pasteboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        // Read the bytes now: the service pasteboard and any file access only last for this call.
        guard let source = ImageImporter.clipboardSource(pasteboard), let data = Self.read(source) else {
            error.pointee = "Artistic Voyeur couldn't read an image from the selection." as NSString
            return
        }
        analyze(data)
    }

    // MARK: Global shortcut

    func setHotKey(enabled: Bool, shortcut: HotKey) {
        if let hotKey { UnregisterEventHotKey(hotKey); self.hotKey = nil }
        guard enabled else { return }
        if handler == nil {
            var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
                Task { @MainActor in QuickAnalyze.shared.analyzeClipboard() }
                return noErr
            }, 1, &spec, nil, &handler)
        }
        let id = EventHotKeyID(signature: OSType(0x4156_4F59), id: 1) // "AVOY"
        RegisterEventHotKey(shortcut.keyCode, shortcut.carbonModifiers, id, GetApplicationEventTarget(), 0, &hotKey)
    }

    func analyzeClipboard() {
        guard let source = ImageImporter.clipboardSource(), let data = Self.read(source) else {
            NSApp.activate()
            controller?.pasteFromClipboard() // shows "no image found"
            return
        }
        analyze(data)
    }

    // MARK: Links from the browser extension

    /// artisticvoyeur://analyze?url=<image URL>: downloads the image and analyzes it.
    func handle(_ url: URL) {
        if url.scheme == "artisticvoyeur", url.host() == "style" {
            handleStyle(url)
            return
        }
        if url.scheme == "artisticvoyeur", url.host() == "collect" {
            handleCollect(url)
            return
        }
        if url.scheme == "artisticvoyeur", url.host() == "collection" {
            openCollection()
            return
        }
        guard url.scheme == "artisticvoyeur",
              let item = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "url" }),
              let value = item.value, let imageURL = URL(string: value),
              ["http", "https", "data"].contains(imageURL.scheme?.lowercased() ?? "")
        else { return }
        NSApp.activate()
        Task {
            do {
                var request = URLRequest(url: imageURL, timeoutInterval: 30)
                request.setValue("image/*", forHTTPHeaderField: "Accept")
                let (data, _) = try await URLSession.shared.data(for: request)
                guard data.count < 40_000_000, NSImage(data: data) != nil else { throw ImageLoadError.unreadable }
                let name = imageURL.scheme == "data" ? nil : imageURL.lastPathComponent
                analyze((data, name))
            } catch {
                controller?.error = PresentedError(
                    title: "Couldn't download that image",
                    suggestion: "The site may block downloads. Right-click the image → Copy Image, then use the menu bar icon → Analyze Copied Image."
                )
            }
        }
    }

    /// artisticvoyeur://collect?img=<image URL>&page=<page URL>: "Add to Style Collection". Only the address is
    /// kept; the app stays in the background (Chrome is brought back to the front) so you can keep browsing.
    private func handleCollect(_ url: URL) {
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func web(_ value: String?) -> URL? {
            guard let value, let url = URL(string: value), ["http", "https"].contains(url.scheme?.lowercased() ?? "") else { return nil }
            return url
        }
        guard let image = web(items.first { $0.name == "img" }?.value) else { return }
        StyleCollection.shared.add(image, page: web(items.first { $0.name == "page" }?.value))
        // macOS brings the app forward to open the link; hand the focus back to the browser.
        let browsers = ["com.google.Chrome", "com.google.Chrome.beta", "com.google.Chrome.canary", "com.brave.Browser", "com.microsoft.edgemac", "company.thebrowser.Browser"]
        if let browser = browsers.lazy.compactMap({ NSRunningApplication.runningApplications(withBundleIdentifier: $0).first }).first {
            browser.activate()
        }
    }

    /// artisticvoyeur://collection: "Open Style Collection" opens Make a Style from Images with the collection.
    private func openCollection() {
        guard let controller else { return }
        NSApp.activate()
        NSApp.windows.first { $0.identifier?.rawValue == "main" || $0.title == "Artistic Voyeur" }?.makeKeyAndOrderFront(nil)
        if controller.styleSeed == nil { controller.styleSeed = StyleSeed() }
    }

    /// artisticvoyeur://style?page=<page URL>&img=<image URL>&img=…: "Send Page Images to Artistic Voyeur"
    /// from the Chrome extension. Opens Make a Style from Images with those images to pick from.
    private func handleStyle(_ url: URL) {
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func web(_ value: String?) -> URL? {
            guard let value, let url = URL(string: value), ["http", "https"].contains(url.scheme?.lowercased() ?? "") else { return nil }
            return url
        }
        let images = items.filter { $0.name == "img" }.compactMap { web($0.value) }
        let page = web(items.first { $0.name == "page" }?.value)
        guard let controller, !images.isEmpty || page != nil else { return }
        NSApp.activate()
        NSApp.windows.first { $0.identifier?.rawValue == "main" || $0.title == "Artistic Voyeur" }?.makeKeyAndOrderFront(nil)
        // With no image list (e.g. a page that hides its images from scripts), read the page itself.
        let seed = StyleSeed(imageURLs: Array(images.prefix(120)), pageURLs: images.isEmpty ? [page!] : [], sourcePage: page)
        if controller.styleSeed != nil {
            controller.styleSeed = nil
            Task { @MainActor in controller.styleSeed = seed }
        } else {
            controller.styleSeed = seed
        }
    }

    // MARK: Shared

    private func analyze(_ data: (Data, String?)) {
        guard let controller, let targets, let settings else { return }
        NSApp.activate()
        NSApp.windows.first { $0.identifier?.rawValue == "main" || $0.title == "Artistic Voyeur" }?.makeKeyAndOrderFront(nil)
        guard !controller.isBusy else { return }
        Task {
            await controller.load(.data(data.0, name: data.1)).value
            if controller.image != nil {
                controller.analyze(targets: targets.targets, settings: settings)
            }
        }
    }

    private static func read(_ source: ImageImporter.Source) -> (Data, String?)? {
        switch source {
        case .data(let data, let name): return (data, name)
        case .file(let url):
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            return (try? Data(contentsOf: url)).map { ($0, url.lastPathComponent) }
        }
    }
}
