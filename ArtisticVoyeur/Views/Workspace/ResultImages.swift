import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// The card's image menu: open the prompt in Grok/ChatGPT (free with a subscription), generate in the app
/// (priced), or add a result image you made elsewhere.
struct ImageActionsMenu: View {
    let card: PromptResult
    var onAddFromFile: () -> Void
    @Environment(AnalysisController.self) private var controller
    @Environment(SettingsStore.self) private var settings

    var body: some View {
        Menu {
            Section("Make the image (prompt is copied)") {
                Button { open("https://grok.com/imagine", host: "grok.com", service: "Grok") } label: { Label("Open in Grok", systemImage: "bolt") }
                Button { open("https://chatgpt.com/", host: "chatgpt.com", service: "ChatGPT") } label: { Label("Open in ChatGPT", systemImage: "circle.hexagongrid") }
            }
            Section("Generate here (uses your API)") {
                Button {
                    controller.generateImage(for: card.id, settings: settings)
                } label: {
                    Label("Generate with \(settings.imageProvider.displayName)\(priceText)", systemImage: "sparkles")
                }
            }
            Section("Compare a result with the original") {
                Button("Add Result Image…", action: onAddFromFile)
                Button("Paste Result Image") {
                    if let source = ImageImporter.clipboardSource() { controller.addResultImage(source, to: card.id) }
                }
            }
        } label: {
            Image(systemName: "photo.badge.plus")
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Make an image from this prompt, or add one to compare with the original")
    }

    private var priceText: String {
        guard let price = settings.imagePriceEstimate else { return "" }
        return String(format: " (≈ $%.2f)", price)
    }

    private func open(_ url: String, host: String, service: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(card.prompt, forType: .string)
        controller.showToast(.init(message: "Prompt copied, paste with ⌘V in \(service)", entryID: nil))
        if let link = URL(string: url) { BrowserTabs.open(link, matching: host) }
    }
}

/// Small thumbnails of a card's result images; click to compare.
struct ResultImagesStrip: View {
    let card: PromptResult
    var onOpen: (GeneratedImage.ID) -> Void
    @Environment(AnalysisController.self) private var controller

    var body: some View {
        let images = card.generations ?? []
        if !images.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(images.reversed()) { generated in
                        Button { onOpen(generated.id) } label: {
                            ZStack(alignment: .bottomTrailing) {
                                if let image = controller.generatedImage(generated) {
                                    Image(nsImage: image).resizable().scaledToFill()
                                } else {
                                    Rectangle().fill(.quaternary)
                                }
                                if let rating = generated.rating {
                                    Text("\(rating)").font(.caption2.bold()).foregroundStyle(.white)
                                        .padding(4).background(.black.opacity(0.55), in: .circle).padding(3)
                                }
                            }
                            .frame(width: 64, height: 64)
                            .clipShape(.rect(cornerRadius: 10))
                        }
                        .buttonStyle(.plain)
                        .help(generated.provider.map { "Made with \($0.displayName) · click to compare" } ?? "Your result · click to compare")
                    }
                }
            }
        }
    }
}

/// Original vs result side by side, with Compare → differences → "Make it more like".
struct CompareSheet: View {
    let cardID: PromptResult.ID
    @State var generatedID: GeneratedImage.ID
    @Environment(AnalysisController.self) private var controller
    @Environment(TargetStore.self) private var targets
    @Environment(SettingsStore.self) private var settings
    @Environment(\.dismiss) private var dismiss
    @State private var comparison: AnalysisController.Comparison?
    @State private var isComparing = false
    @State private var errorText: String?

    private var card: PromptResult? { controller.results.first { $0.id == cardID } }
    private var generated: GeneratedImage? { card?.generations?.first { $0.id == generatedID } }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Compare with the original").font(.title2.weight(.semibold))
                Spacer()
                if let card, (card.generations?.count ?? 0) > 1 {
                    Picker("Result", selection: $generatedID) {
                        ForEach(Array((card.generations ?? []).enumerated()), id: \.element.id) { index, g in
                            Text("Result \(index + 1)").tag(g.id)
                        }
                    }
                    .labelsHidden()
                    .fixedSize()
                }
            }

            HStack(spacing: 14) {
                imageColumn(title: "Original", image: controller.image?.preview)
                imageColumn(title: generated?.provider.map { "Result · \($0.displayName)" } ?? "Result · added by you",
                            image: generated.flatMap { controller.generatedImage($0) })
            }
            .frame(height: 300)

            if let generated {
                HStack {
                    Text("Your rating").font(.callout).foregroundStyle(.secondary)
                    PromptRatingBar(rating: Binding(get: { generated.rating },
                                                    set: { controller.rateGenerated(generatedID, on: cardID, rating: $0) }))
                    Spacer()
                    Button("Show in Finder") {
                        if let url = controller.generatedURL(generated) { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                    }
                    Button("Delete", role: .destructive) {
                        controller.deleteGenerated(generatedID, from: cardID)
                        dismiss()
                    }
                }
                .buttonStyle(.glass)
                .controlSize(.small)
            }

            if let comparison {
                VStack(alignment: .leading, spacing: 6) {
                    Text("What's different").font(.headline)
                    ForEach(comparison.differences, id: \.self) { d in
                        Label(d, systemImage: "arrow.right.circle").font(.callout)
                    }
                    Text("Improved prompt").font(.headline).padding(.top, 4)
                    PromptText(text: comparison.prompt).frame(maxHeight: 120)
                }
            }
            if let errorText {
                Label(errorText, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange).font(.callout)
            }

            HStack {
                if controller.image == nil {
                    Text("Comparing needs an original image (this session started from text).")
                        .font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                Button("Close") { dismiss() }.keyboardShortcut(.cancelAction)
                if let comparison {
                    Button("Apply Fix") { controller.applyFix(comparison, to: cardID); dismiss() }
                        .buttonStyle(.glassProminent)
                        .help("Save the improved prompt as a new version (then make the image again)")
                } else {
                    Button {
                        runCompare()
                    } label: {
                        if isComparing { ProgressView().controlSize(.small) } else { Label("Compare & Improve", systemImage: "wand.and.stars") }
                    }
                    .buttonStyle(.glassProminent)
                    .disabled(isComparing || controller.image == nil || generated == nil)
                    .keyboardShortcut(.defaultAction)
                }
            }
        }
        .padding(24)
        .frame(width: 820)
        .onChange(of: generatedID) { comparison = nil; errorText = nil }
    }

    private func imageColumn(title: String, image: NSImage?) -> some View {
        VStack(spacing: 6) {
            Group {
                if let image { Image(nsImage: image).resizable().scaledToFit() }
                else { Rectangle().fill(.quaternary).overlay { Text("No image").foregroundStyle(.secondary) } }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipShape(.rect(cornerRadius: 12))
            Text(title).font(.caption).foregroundStyle(.secondary)
        }
    }

    private func runCompare() {
        guard let generated else { return }
        isComparing = true
        errorText = nil
        Task {
            defer { isComparing = false }
            do {
                comparison = try await controller.compare(generated, cardID: cardID, targets: targets.targets, settings: settings)
            } catch {
                let p = PresentedError(error)
                errorText = [p.title, p.suggestion].compactMap { $0 }.joined(separator: ". ")
            }
        }
    }
}
