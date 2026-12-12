import SwiftUI
import UniformTypeIdentifiers

/// References: add images and pick what each contributes. Only what's needed is sent.
struct ReferencesStrip: View {
    @Environment(AnalysisController.self) private var controller
    @Environment(TargetStore.self) private var targets
    @Environment(SettingsStore.self) private var settings
    /// On the text start page: just the header until there's a reference, so the editor keeps its room.
    var compactWhenEmpty = false
    @State private var isDropTargeted = false

    /// The image cards, in order, for "Apply to Prompts".
    private var imageCardIDs: [PromptResult.ID] { controller.cards(.image, in: targets.targets).map(\.id) }
    @State private var editing: ReferenceImage.ID?
    @State private var editingTool: ReferenceEditorSheet.Tool = .head

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Label("References", systemImage: "square.on.square")
                    .font(.headline)
                Text(controller.references.isEmpty
                     ? "Take the pose, hair, outfit… from other images."
                     : "Pick what each one contributes. Only those parts are sent.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer()
                if controller.isAddingReferences { ProgressView().controlSize(.small) }
                if !imageCardIDs.isEmpty, controller.references.contains(where: { !$0.aspects.isEmpty }) {
                    Button("Apply to Prompts", systemImage: "arrow.down.doc") {
                        controller.applyReferences(to: imageCardIDs, targets: targets.targets, settings: settings)
                    }
                    .buttonStyle(.glass)
                    .controlSize(.small)
                    .fixedSize()
                    .disabled(controller.isBusy)
                    .help("Brings only what each reference is tagged for into your current prompts (your edits and mods stay). Each card gets a new version.")
                }
                Menu {
                    Button("Choose Images…") { controller.isReferenceImporterPresented = true }
                    Button("Paste Image") { controller.pasteReference() }
                    Divider()
                    Button("Shape an Expression…") {
                        Task {
                            guard let id = await controller.expressionReference() else { return }
                            editingTool = .face
                            editing = id
                        }
                    }
                } label: {
                    Label("Add Reference", systemImage: "plus")
                }
                .menuStyle(.button)
                .buttonStyle(.glass)
                .controlSize(.small)
                .fixedSize()
            }

            if !compactWhenEmpty || !controller.references.isEmpty { tiles }

            ForEach(controller.aspectConflicts, id: \.aspect) { conflict in
                Label("\(conflict.aspect) is picked on references \(conflict.letters.joined(separator: " and ")). Reference \(conflict.letters.last ?? "") wins.",
                      systemImage: "exclamationmark.triangle")
                    .font(.callout)
                    .foregroundStyle(.orange)
            }
        }
        .padding(16)
        .background(.regularMaterial.opacity(0.6), in: .rect(cornerRadius: 22))
        .onDrop(of: ImageImporter.dropTypes, isTargeted: $isDropTargeted) { providers in
            controller.addReferencesFromDrop(providers)
        }
        .sheet(item: Binding(get: { editing.map(EditingID.init) }, set: { editing = $0?.id })) { item in
            ReferenceEditorSheet(referenceID: item.id, tool: editingTool)
        }
    }

    private var tiles: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .top, spacing: 14) {
                ForEach(Array(controller.references.enumerated()), id: \.element.id) { index, reference in
                    ReferenceTile(reference: reference, letter: ReferencePayload.letter(index)) {
                        editingTool = .head
                        editing = reference.id
                    }
                }
                AddReferenceTile(isTargeted: isDropTargeted)
            }
            .padding(.vertical, 4)
        }
        .scrollClipDisabled()
    }

    private struct EditingID: Identifiable { let id: UUID }
}

/// One reference: thumbnail, letter, tag chips, remove and "Edit What's Sent…".
private struct ReferenceTile: View {
    let reference: ReferenceImage
    let letter: String
    var onEdit: () -> Void
    @Environment(AnalysisController.self) private var controller
    @Environment(AspectStore.self) private var aspects
    @State private var addingCustom = false
    @State private var customText = ""
    @State private var showingPerspective = false
    @State private var showingDepthDownload = false
    @Environment(\.openWindow) private var openWindow
    @State private var pendingDepthReplace: Bool?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ZStack(alignment: .topLeading) {
                if let image = controller.referenceImages[reference.id] {
                    Image(nsImage: image.preview)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .overlay {
                            if reference.aspects.contains("Pose") {
                                let people = reference.includedPeople
                                ForEach(people, id: \.person.id) { item in
                                    if let pose = item.person.pose {
                                        PoseOverlay(pose: pose, person: people.count > 1 ? item.index : nil)
                                    }
                                }
                            }
                        }
                        .overlay(alignment: .bottomTrailing) {
                            if let face = reference.expression, reference.aspects.contains(ReferenceAspects.expression) {
                                FaceDrawing(face: face)
                                    .frame(width: 58, height: 64)
                                    .background(.regularMaterial, in: .rect(cornerRadius: 10))
                                    .padding(6)
                                    .help(face.sentence)
                            }
                        }
                        .frame(maxWidth: 280, maxHeight: 180)
                        .frame(width: 280, height: 180)
                        .contentShape(Rectangle())
                        .onTapGesture(perform: onEdit)
                        .help("Click to edit what's sent (and drag the pose)")
                        .background(.quaternary.opacity(0.5))
                        .clipShape(.rect(cornerRadius: 14))
                        .contextMenu {
                            if reference.aspects.contains(ReferenceAspects.depth) {
                                Button("Save to Depth Library") {
                                    DepthLibraryActions.save(controller.referencePNG(reference.id),
                                                             sourceName: (reference.sourceName ?? "Reference").replacingOccurrences(of: " depth.png", with: ""),
                                                             controller: controller)
                                }
                                Button("Export Depth Map PNG…") {
                                    PNGExport.save(controller.referencePNG(reference.id),
                                                   name: ((reference.sourceName ?? "Depth Map") as NSString).deletingPathExtension)
                                }
                            } else {
                                Button("Make Depth Map") { makeDepth(replace: false) }
                                Button("Replace Photo with Depth Map") { makeDepth(replace: true) }
                            }
                        }
                }
                Text(letter)
                    .font(.headline)
                    .frame(width: 30, height: 30)
                    .glassEffect(.regular, in: .circle)
                    .padding(8)
            }
            .overlay(alignment: .topTrailing) {
                Button {
                    withAnimation(.snappy) { controller.removeReference(reference.id) }
                } label: {
                    Image(systemName: "xmark").font(.caption.weight(.bold)).frame(width: 26, height: 26)
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: .circle)
                .padding(8)
                .help("Remove this reference")
            }

            FlowLayout(spacing: 5) {
                ForEach(aspects.aspects, id: \.self) { aspect in
                    let isOn = reference.aspects.contains(aspect)
                    Button {
                        controller.toggleAspect(aspect, on: reference.id)
                    } label: {
                        Text(aspect)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(isOn ? Color.white : Color.primary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(isOn ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.quaternary), in: .capsule)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isOn ? .isSelected : [])
                }
                Button {
                    addingCustom = true
                } label: {
                    Image(systemName: "plus").font(.caption.weight(.bold))
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background(.quaternary, in: .capsule)
                }
                .buttonStyle(.plain)
                .help("Add your own tag, e.g. Nails or Eye color")
                .popover(isPresented: $addingCustom) {
                    HStack {
                        TextField("Custom tag", text: $customText, prompt: Text("e.g. Nails"))
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 180)
                            .onSubmit(addCustom)
                        Button("Add", action: addCustom)
                    }
                    .padding(12)
                }
            }
            .frame(width: 280, alignment: .leading)

            if reference.aspects.contains(ReferenceAspects.depth) {
                Label("Sets the pose: overrides the main image's pose and camera angle", systemImage: "figure.stand")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(width: 280, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack(spacing: 6) {
                Button(action: onEdit) {
                    Label("Edit What's Sent…", systemImage: "eye")
                        .frame(maxWidth: .infinity)
                }
                if !reference.aspects.contains(ReferenceAspects.depth) {
                    Menu {
                        Button("Add Depth Map") { makeDepth(replace: false) }
                        Button("Replace Photo with Depth Map") { makeDepth(replace: true) }
                        Divider()
                        Button("Choose from Depth Library…") { openWindow(id: "depthLibrary") }
                    } label: {
                        Image(systemName: "square.3.layers.3d.down.right")
                    }
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .help("Make a depth map of this reference on this Mac. Replace sends only the map, so the photo never leaves the Mac.")
                    .popover(isPresented: $showingDepthDownload) {
                        DepthModelPrompt {
                            showingDepthDownload = false
                            if let replace = pendingDepthReplace { controller.makeDepthReference(from: reference.id, replace: replace) }
                        }
                    }
                }
                if (reference.aspects.contains("Pose") && reference.pose != nil) || reference.aspects.contains(ReferenceAspects.depth) {
                    Button {
                        showingPerspective = true
                    } label: {
                        Image(systemName: reference.perspective.isEmpty ? "cube.transparent" : "cube.transparent.fill")
                    }
                    .help("Perspective: camera angle, body turn, lean, framing, limb depth")
                    .popover(isPresented: $showingPerspective) {
                        PerspectivePanel(referenceID: reference.id)
                            .padding(16)
                            .frame(width: 460)
                    }
                }
            }
            .buttonStyle(.glass)
            .controlSize(.small)
            .help("Crop, mark details, cover areas and preview exactly what goes to the AI")
        }
        .frame(width: 280)
    }

    private func makeDepth(replace: Bool) {
        if DepthModelStore.shared.isReady {
            controller.makeDepthReference(from: reference.id, replace: replace)
        } else {
            pendingDepthReplace = replace
            showingDepthDownload = true
        }
    }

    private func addCustom() {
        if let added = aspects.add(customText), !reference.aspects.contains(added) {
            controller.toggleAspect(added, on: reference.id)
        }
        customText = ""
        addingCustom = false
    }
}

/// The dashed "drop here" tile at the end of the strip.
private struct AddReferenceTile: View {
    let isTargeted: Bool
    @Environment(AnalysisController.self) private var controller

    var body: some View {
        Button {
            controller.isReferenceImporterPresented = true
        } label: {
            VStack(spacing: 10) {
                Image(systemName: "photo.badge.plus").font(.system(size: 28, weight: .light))
                Text("Drop or choose\nreference images").font(.callout).multilineTextAlignment(.center)
            }
            .foregroundStyle(isTargeted ? Color.accentColor : .secondary)
            .frame(width: 180, height: 180)
            .background {
                RoundedRectangle(cornerRadius: 14)
                    .strokeBorder(isTargeted ? Color.accentColor : Color.secondary.opacity(0.4), style: StrokeStyle(lineWidth: 1.5, dash: [7, 5]))
            }
            .contentShape(.rect(cornerRadius: 14))
        }
        .buttonStyle(.plain)
    }
}

/// The detected skeleton drawn over a reference (for checking).
struct PoseOverlay: View {
    let pose: PoseData
    var handleSize: CGFloat = 6
    /// Joint under the pointer (or being dragged): drawn larger.
    var highlighted: String? = nil
    /// The joint the arrow keys move: keeps a ring.
    var selected: String? = nil
    /// Where the image is on the canvas (nil = it fills it). Lets a zoomed image keep a canvas the size of the view.
    var imageRect: CGRect? = nil
    /// With several people: whose figure this is, drawn in their colour with their letter.
    var person: Int? = nil

    var body: some View {
        Canvas { context, size in
            let image = imageRect ?? CGRect(origin: .zero, size: size)
            func point(_ name: String) -> CGPoint? {
                pose.joints[name].map { CGPoint(x: image.minX + $0.x * image.width, y: image.minY + $0.y * image.height) }
            }
            for (a, b, color) in ReferenceVision.limbs {
                guard let p = point(a), let q = point(b) else { continue }
                var path = Path()
                path.move(to: p)
                path.addLine(to: q)
                context.stroke(path, with: .color(Color(nsColor: ReferenceVision.lineColor(a, b, standard: color, person: person))), style: StrokeStyle(lineWidth: 3, lineCap: .round))
            }
            for name in pose.joints.keys {
                guard let p = point(name) else { continue }
                let size = name == highlighted ? handleSize * 1.7 : handleSize
                let r = size / 2
                let rect = CGRect(x: p.x - r, y: p.y - r, width: size, height: size)
                if name == highlighted {
                    context.fill(Path(ellipseIn: rect.insetBy(dx: -5, dy: -5)), with: .color(Color.accentColor.opacity(0.3)))
                }
                if name == selected {
                    context.stroke(Path(ellipseIn: rect.insetBy(dx: -4, dy: -4)), with: .color(.yellow), lineWidth: 2)
                }
                context.fill(Path(ellipseIn: rect), with: .color(.white))
                if handleSize > 6 {
                    context.stroke(Path(ellipseIn: rect), with: .color(.accentColor), lineWidth: 2)
                }
            }
            if let person, let top = ReferenceVision.labelPoint(pose) {
                let at = CGPoint(x: image.minX + top.x * image.width, y: image.minY + top.y * image.height - 24)
                let circle = CGRect(x: at.x - 9, y: at.y - 9, width: 18, height: 18)
                context.fill(Path(ellipseIn: circle), with: .color(Color(nsColor: ReferenceVision.tint(person))))
                context.draw(Text(ReferenceImage.letter(person)).font(.caption.bold()).foregroundStyle(.black), at: at)
            }
        }
        .allowsHitTesting(false)
    }
}
