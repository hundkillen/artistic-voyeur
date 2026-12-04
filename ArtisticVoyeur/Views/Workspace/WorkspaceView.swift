import SwiftUI

/// The main area: a drop zone when empty, the image and its prompts once loaded.
struct WorkspaceView: View {
    @Environment(AnalysisController.self) private var controller
    @Environment(SettingsStore.self) private var settings
    @State private var isDropTargeted = false

    var body: some View {
        @Bindable var controller = controller

        ZStack {
            if let image = controller.image {
                LoadedWorkspaceView(image: image)
                    .transition(.opacity)
            } else {
                VStack(spacing: 20) {
                    DropZoneView(isTargeted: isDropTargeted)
                    EmptyStateControls()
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
        ToolbarItemGroup(placement: .primaryAction) {
            Button {
                controller.isImporterPresented = true
            } label: {
                Label("Open Image", systemImage: "photo.badge.plus")
            }
            .help("Open an image (⌘O)")

            Button {
                controller.pasteFromClipboard()
            } label: {
                Label("Paste Image", systemImage: "doc.on.clipboard")
            }
            .help("Paste an image from the clipboard (⌘V)")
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

        if controller.image != nil {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    controller.clear()
                } label: {
                    Label("Close Image", systemImage: "xmark")
                }
                .help("Close this image and start over")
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
