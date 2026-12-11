import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// The character's Face Code: fixed face values that always become the same locked "Face: …" sentence.
/// Measure from an image on this Mac, fine-tune with sliders and menus, copy or paste the code.
struct FaceCodeSections: View {
    @Binding var face: FaceCode
    @Environment(AnalysisController.self) private var controller
    @State private var measured: Set<FaceTrait> = []
    @State private var isMeasuring = false
    @State private var note: String?
    @State private var noteIsError = false

    private var groups: [(String, [FaceTrait])] {
        var order: [String] = []
        var map: [String: [FaceTrait]] = [:]
        for trait in FaceTrait.allCases {
            if map[trait.group] == nil { order.append(trait.group) }
            map[trait.group, default: []].append(trait)
        }
        return order.map { ($0, map[$0] ?? []) }
    }

    var body: some View {
        Section {
            HStack(spacing: 8) {
                Text(face.isEmpty ? "No face values yet" : face.code)
                    .font(.callout.monospaced())
                    .foregroundStyle(face.isEmpty ? .secondary : .primary)
                    .textSelection(.enabled)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer()
                Button("Copy Code", systemImage: "doc.on.doc") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(face.code, forType: .string)
                }
                .labelStyle(.iconOnly)
                .disabled(face.isEmpty)
                .help("Copy the Face Code")
                Button("Paste Code", systemImage: "doc.on.clipboard") { paste() }
                    .labelStyle(.iconOnly)
                    .help("Paste a Face Code (FC1-…)")
                Button("Clear", systemImage: "xmark.circle") {
                    face = FaceCode()
                    measured = []
                    note = nil
                }
                .labelStyle(.iconOnly)
                .disabled(face.isEmpty)
                .help("Clear all face values")
            }
            .buttonStyle(.borderless)

            HStack(spacing: 10) {
                Button {
                    measureCurrentImage()
                } label: {
                    Label("Measure Current Image", systemImage: "ruler")
                }
                .disabled(controller.image == nil || isMeasuring)
                Button {
                    chooseAndMeasure()
                } label: {
                    Label("Measure Image File…", systemImage: "photo")
                }
                .disabled(isMeasuring)
                if isMeasuring { ProgressView().controlSize(.small) }
            }
            .buttonStyle(.glass)

            if let note {
                Label(note, systemImage: noteIsError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                    .font(.caption)
                    .foregroundStyle(noteIsError ? .orange : .secondary)
            }
        } header: {
            Text("Face Code")
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                Text("Measuring runs on this Mac (Apple Vision) and sets the proportions it can see. Set the rest yourself. In prompts this becomes one locked sentence, word for word, that mods and chat keep.")
                if let sentence = face.sentence {
                    Text(sentence)
                        .font(.caption)
                        .foregroundStyle(.primary)
                        .padding(8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 8))
                        .textSelection(.enabled)
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }

        ForEach(groups, id: \.0) { group in
            Section(group.0) {
                ForEach(group.1) { trait in
                    TraitRow(trait: trait, value: Binding(get: { face[trait] }, set: { face[trait] = $0 }),
                             wasMeasured: measured.contains(trait))
                }
            }
        }
    }

    private func paste() {
        guard let text = NSPasteboard.general.string(forType: .string), let code = FaceCode(code: text) else {
            note = "The clipboard doesn't hold a Face Code (it starts with \(FaceCode.prefix))."
            noteIsError = true
            return
        }
        face = code
        measured = []
        note = "Face Code pasted."
        noteIsError = false
    }

    private func measureCurrentImage() {
        guard let data = controller.image?.archive else { return }
        measure(data)
    }

    private func chooseAndMeasure() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url, let data = try? Data(contentsOf: url) else { return }
        measure(data)
    }

    private func measure(_ data: Data) {
        isMeasuring = true
        note = nil
        let base = face
        Task {
            defer { isMeasuring = false }
            do {
                guard let image = FaceMeasure.cgImage(from: data) else { throw FaceMeasure.Problem.unreadable }
                let result = try await FaceMeasure.measure(image, base: base)
                withAnimation(.snappy) {
                    face = result.face
                    measured = result.measured
                }
                note = "Measured \(result.measured.count) features on this Mac. Check them and set the rest."
                noteIsError = false
            } catch {
                let p = PresentedError(error)
                note = [p.title, p.suggestion].compactMap { $0 }.joined(separator: ". ")
                noteIsError = true
            }
        }
    }
}

private struct TraitRow: View {
    let trait: FaceTrait
    @Binding var value: Int
    let wasMeasured: Bool

    var body: some View {
        LabeledContent {
            if trait.isScale {
                HStack(spacing: 10) {
                    Slider(value: Binding(get: { Double(value) }, set: { value = Int($0.rounded()) }),
                           in: 0...Double(trait.options.count), step: 1)
                        .frame(width: 150)
                    Text(value == 0 ? "Not set" : trait.options[value - 1])
                        .font(.callout)
                        .foregroundStyle(value == 0 ? .tertiary : .primary)
                        .frame(width: 200, alignment: .leading)
                        .lineLimit(1)
                }
            } else {
                Picker(trait.title, selection: $value) {
                    Text("Not set").tag(0)
                    Divider()
                    ForEach(Array(trait.options.enumerated()), id: \.offset) { index, option in
                        Text(option).tag(index + 1)
                    }
                }
                .labelsHidden()
                .fixedSize()
            }
        } label: {
            HStack(spacing: 5) {
                Text(trait.title)
                if wasMeasured {
                    Image(systemName: "ruler")
                        .font(.caption)
                        .foregroundStyle(.teal)
                        .help("Measured from the image")
                }
            }
        }
    }
}

/// An optional seed kept with the character, to type into generators that take one.
struct SeedSection: View {
    @Binding var seed: UInt32?
    @State private var text = ""

    var body: some View {
        Section {
            HStack(spacing: 8) {
                TextField("Seed", text: $text, prompt: Text("No seed"))
                    .textFieldStyle(.roundedBorder)
                    .font(.callout.monospaced())
                    .frame(width: 160)
                    .onSubmit(commit)
                    .onChange(of: text) { commit() }
                Button("New Seed", systemImage: "dice") {
                    seed = UInt32.random(in: 1...UInt32.max)
                    text = seed.map { String($0) } ?? ""
                }
                .help("Pick a random seed")
                Button("Copy Seed", systemImage: "doc.on.doc") {
                    guard let seed else { return }
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(String(seed), forType: .string)
                }
                .labelStyle(.iconOnly)
                .disabled(seed == nil)
                .help("Copy the seed")
                Spacer()
            }
            .buttonStyle(.borderless)
        } header: {
            Text("Seed")
        } footer: {
            Text("Use the same seed in your generator's seed field (Venice, ComfyUI, Midjourney --seed…) for a steadier face. Shown on cards that use this character; never sent to the AI.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .onAppear { text = seed.map { String($0) } ?? "" }
    }

    private func commit() {
        let digits = text.filter(\.isNumber)
        if digits != text { text = digits; return }
        let value = digits.isEmpty ? nil : UInt32(digits)
        if value != seed { seed = value }
    }
}
