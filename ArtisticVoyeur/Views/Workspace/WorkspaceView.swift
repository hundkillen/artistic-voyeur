import SwiftUI

/// The main area: a drop zone when empty, the image and its prompts once loaded.
struct WorkspaceView: View {
    @Environment(AnalysisController.self) private var controller
    @State private var isDropTargeted = false

    var body: some View {
        ZStack {
            if let image = controller.image {
                LoadedWorkspaceView(image: image)
                    .transition(.opacity)
            } else {
                DropZoneView(isTargeted: isDropTargeted)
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
                LinearGradient(
                    colors: [Color.accentColor.opacity(0.10), Color.purple.opacity(0.06), Color.clear],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            }
        }
        .clipped()
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}
