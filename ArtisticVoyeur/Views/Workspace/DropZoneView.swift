import SwiftUI

/// The inviting empty state: drop, paste or choose an image.
struct DropZoneView: View {
    var isTargeted: Bool
    @Environment(AnalysisController.self) private var controller

    var body: some View {
        VStack(spacing: 22) {
            Image(systemName: isTargeted ? "photo.badge.arrow.down.fill" : "photo.on.rectangle.angled")
                .font(.system(size: 46, weight: .light))
                .foregroundStyle(isTargeted ? Color.accentColor : .secondary)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 104, height: 104)
                .glassEffect(.regular, in: .circle)

            VStack(spacing: 8) {
                Text(isTargeted ? "Drop to analyze" : "Drop an image to begin")
                    .font(.largeTitle.weight(.semibold))
                    .contentTransition(.opacity)
                Text("Artistic Voyeur studies your image and writes prompts detailed enough to recreate it in Midjourney, Flux, Stable Diffusion and more.")
                    .font(.title3)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 460)
            }

            GlassEffectContainer(spacing: 12) {
                HStack(spacing: 12) {
                    Button {
                        controller.isImporterPresented = true
                    } label: {
                        Label("Choose Image…", systemImage: "folder")
                            .padding(.horizontal, 4)
                    }
                    .buttonStyle(.glassProminent)

                    Button {
                        controller.pasteFromClipboard()
                    } label: {
                        Label("Paste", systemImage: "doc.on.clipboard")
                            .padding(.horizontal, 4)
                    }
                    .buttonStyle(.glass)
                }
                .controlSize(.extraLarge)
            }
            .padding(.top, 6)

            Text("⌘O to open  ·  ⌘V to paste")
                .font(.callout)
                .foregroundStyle(.tertiary)

            if let error = controller.error {
                ErrorBanner(error: error) { controller.error = nil }
                    .frame(maxWidth: 520)
            }
        }
        .padding(48)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .glassEffect(
            .regular.tint(isTargeted ? Color.accentColor.opacity(0.18) : nil),
            in: .rect(cornerRadius: 36)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 26)
                .strokeBorder(
                    isTargeted ? Color.accentColor : Color.secondary.opacity(0.3),
                    style: StrokeStyle(lineWidth: isTargeted ? 2.5 : 1.5, dash: [9, 7])
                )
                .padding(10)
                .allowsHitTesting(false)
        }
        .scaleEffect(isTargeted ? 1.008 : 1)
        .animation(.spring(duration: 0.3), value: isTargeted)
    }
}
