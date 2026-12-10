import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Download / progress / remove for the optional on-device depth model.
struct DepthModelControls: View {
    var showsRemove = true
    @State private var store = DepthModelStore.shared
    @State private var confirmingRemove = false

    var body: some View {
        switch store.state {
        case .missing:
            Button {
                store.download()
            } label: {
                Label("Download Depth Model (\(DepthModelStore.sizeText))", systemImage: "arrow.down.circle")
            }
            .buttonStyle(.glassProminent)
        case .downloading(let fraction):
            HStack(spacing: 10) {
                ProgressView(value: fraction)
                    .frame(minWidth: 160)
                Text(fraction.formatted(.percent.precision(.fractionLength(0))))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .frame(width: 44, alignment: .trailing)
                Button("Cancel") { store.cancel() }
                    .buttonStyle(.glass)
                    .controlSize(.small)
            }
        case .compiling:
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Preparing the model…").foregroundStyle(.secondary)
            }
        case .ready:
            HStack(spacing: 8) {
                Label("Depth model installed", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                if showsRemove {
                    Spacer()
                    Button("Remove…", role: .destructive) { confirmingRemove = true }
                        .buttonStyle(.glass)
                        .controlSize(.small)
                }
            }
            .confirmationDialog("Remove the depth model?", isPresented: $confirmingRemove) {
                Button("Remove (\(DepthModelStore.sizeText))", role: .destructive) { store.remove() }
            } message: {
                Text("Depth maps you already made stay. You can download the model again any time.")
            }
        case .failed(let message):
            VStack(alignment: .leading, spacing: 6) {
                Label("Download failed: \(message)", systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                Button("Try Again") { store.download() }
                    .buttonStyle(.glass)
            }
        }
    }
}

/// Shown when you ask for a depth map before the model is downloaded.
struct DepthModelPrompt: View {
    var onReady: () -> Void = {}
    @State private var store = DepthModelStore.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Depth maps are made on this Mac", systemImage: "square.3.layers.3d.down.right")
                .font(.headline)
            Text("This needs a one-time download of Apple's depth model (\(DepthModelStore.sizeText)). After that, depth maps are made offline and your photos never leave the Mac for this.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            DepthModelControls(showsRemove: false)
            Text(DepthModelStore.attribution)
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
        .padding(18)
        .frame(width: 360)
        .onChange(of: store.state) { _, state in
            if state == .ready { onReady() }
        }
    }
}

/// Small depth-map thumbnail with Export PNG in its context menu.
struct DepthThumbnail: View {
    let image: CGImage
    var side: CGFloat = 72
    var name = "Depth Map"
    /// Double-click (and a menu item): use this map as a pose reference.
    var onUseAsPose: (() -> Void)?
    @Environment(AnalysisController.self) private var controller

    var body: some View {
        Image(decorative: image, scale: 1)
            .resizable()
            .aspectRatio(contentMode: .fit)
            .frame(maxWidth: side, maxHeight: side)
            .clipShape(.rect(cornerRadius: 8))
            .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(.quaternary) }
            .contentShape(.rect)
            .onTapGesture(count: 2) { onUseAsPose?() }
            .contextMenu {
                if let onUseAsPose {
                    Button("Use as Pose Reference", systemImage: "figure.stand", action: onUseAsPose)
                    Divider()
                }
                Button("Save to Depth Library") { saveToLibrary() }
                Button("Export PNG…") { PNGExport.save(ReferenceVision.pngData(image), name: name) }
            }
            .help(onUseAsPose == nil
                  ? "Depth map made on this Mac (brighter = closer). Right-click to save it to the Depth Library or export it as PNG."
                  : "Depth map made on this Mac (brighter = closer). Double-click to use it as a pose reference; right-click to save or export it.")
    }

    func saveToLibrary() {
        let source = name.hasSuffix(" depth") ? String(name.dropLast(6)) : name
        DepthLibraryActions.save(ReferenceVision.pngData(image), sourceName: source, controller: controller)
    }
}

@MainActor
enum DepthLibraryActions {
    /// Saves a map to the Depth Library and says how it went.
    static func save(_ png: Data?, sourceName: String, controller: AnalysisController) {
        guard let png else { return }
        let message: String? = switch DepthLibrary.shared.save(png: png, sourceName: sourceName) {
        case .saved: "Saved to the Depth Library"
        case .alreadyThere: "Already in the Depth Library"
        case .failed: "Couldn't save to the Depth Library"
        case .cancelled: nil
        }
        if let message { controller.showToast(.init(message: message, entryID: nil)) }
    }
}

enum PNGExport {
    @MainActor
    static func save(_ data: Data?, name: String) {
        guard let data else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.nameFieldStringValue = name.hasSuffix(".png") ? name : name + ".png"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        try? data.write(to: url, options: .atomic)
    }
}
