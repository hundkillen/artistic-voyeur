import SwiftUI
import UniformTypeIdentifiers

/// Crop, mark and cover a reference, and see exactly what will be sent.
struct ReferenceEditorSheet: View {
    let referenceID: UUID
    @Environment(AnalysisController.self) private var controller
    @Environment(\.dismiss) private var dismiss

    enum Tool: String, CaseIterable, Identifiable {
        case head = "Head Crop", boxes = "Detail Boxes", cover = "Cover", pose = "Pose"
        var id: String { rawValue }
        var symbol: String {
            switch self {
            case .head: "person.crop.square"
            case .boxes: "rectangle.dashed"
            case .cover: "paintbrush.pointed"
            case .pose: "figure.stand"
            }
        }
        var help: String {
            switch self {
            case .head: "Drag to draw the area sent for face, hair, expression and makeup."
            case .boxes: "Drag to draw a box around a tattoo or detail. Each box is sent as its own close-up."
            case .cover: "Paint over anything you don't want sent. Covered areas are sent as flat grey."
            case .pose: "Drag the white dots to reshape the pose. Click an arm or leg to mark it toward or away from the camera. Only the stick figure and a description are sent, never the photo."
            }
        }
    }

    @State private var tool: Tool = .head
    @State private var dragStart: CGPoint?
    @State private var dragRect: CGRect?
    @State private var currentStroke: [CGPoint] = []
    @State private var brushRadius = 0.03
    @State private var parts: [ReferencePayload.Part] = []
    @State private var isBuilding = false
    @State private var exportPose: CardPNGDocument?
    @State private var lastPoint: CGPoint?
    /// The joint being dragged in the Pose tool.
    @State private var dragJoint: String?
    @State private var poseUndo: [PoseData] = []
    @State private var showingPerspective = false
    /// The joint under the pointer in the Pose tool, with where to show its name.
    @State private var hoverJoint: (name: String, at: CGPoint)?

    private var index: Int? { controller.references.firstIndex { $0.id == referenceID } }

    var body: some View {
        if let index, let image = controller.referenceImages[referenceID] {
            let reference = controller.references[index]
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 12) {
                    Picker("Tool", selection: $tool) {
                        ForEach(Tool.allCases) { tool in
                            Label(tool.rawValue, systemImage: tool.symbol).tag(tool)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    Text(tool.help).font(.callout).foregroundStyle(.secondary)

                    canvas(image: image, reference: reference)

                    toolControls(reference: reference)
                }
                .padding(20)
                .frame(minWidth: 520)

                Divider()

                preview
                    .frame(width: 300)
            }
            .frame(width: 900, height: 660)
            .task(id: reference) { await rebuild(reference: reference, archive: image.archive) }
            .fileExporter(
                isPresented: Binding(get: { exportPose != nil }, set: { if !$0 { exportPose = nil } }),
                document: exportPose, contentType: .png,
                defaultFilename: "\((reference.sourceName as NSString?)?.deletingPathExtension ?? "pose")-pose.png"
            ) { _ in }
        } else {
            ContentUnavailableView("Reference not found", systemImage: "photo")
                .frame(width: 400, height: 300)
        }
    }

    // MARK: Canvas

    private func canvas(image: LoadedImage, reference: ReferenceImage) -> some View {
        GeometryReader { proxy in
            let fitted = fittedRect(imageSize: CGSize(width: reference.pixelWidth, height: reference.pixelHeight), in: proxy.size)
            ZStack(alignment: .topLeading) {
                Image(nsImage: image.preview)
                    .resizable()
                    .frame(width: fitted.width, height: fitted.height)
                    .offset(x: fitted.minX, y: fitted.minY)

                Canvas { context, _ in
                    func r(_ n: CGRect) -> CGRect {
                        CGRect(x: fitted.minX + n.minX * fitted.width, y: fitted.minY + n.minY * fitted.height,
                               width: n.width * fitted.width, height: n.height * fitted.height)
                    }
                    func p(_ n: CGPoint) -> CGPoint { CGPoint(x: fitted.minX + n.x * fitted.width, y: fitted.minY + n.y * fitted.height) }

                    for stroke in reference.coverStrokes + [CoverStroke(points: currentStroke, radius: brushRadius)] where !stroke.points.isEmpty {
                        var path = Path()
                        path.addLines(stroke.points.map(p))
                        let width = stroke.radius * 2 * fitted.width
                        context.stroke(path, with: .color(Color(white: 0.5)), style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
                        let first = p(stroke.points[0])
                        context.fill(Path(ellipseIn: CGRect(x: first.x - width / 2, y: first.y - width / 2, width: width, height: width)), with: .color(Color(white: 0.5)))
                    }
                    if let head = reference.headCrop {
                        context.stroke(Path(roundedRect: r(head), cornerRadius: 6), with: .color(.yellow), style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
                    }
                    for (i, box) in reference.detailBoxes.enumerated() {
                        context.stroke(Path(roundedRect: r(box.rect), cornerRadius: 4), with: .color(.cyan), lineWidth: 2)
                        context.draw(Text("\(i + 1)").font(.caption.bold()).foregroundStyle(.cyan), at: CGPoint(x: r(box.rect).minX + 8, y: r(box.rect).minY - 8))
                    }
                    if let dragRect {
                        context.stroke(Path(r(dragRect)), with: .color(tool == .head ? .yellow : .cyan), style: StrokeStyle(lineWidth: 2, dash: [4, 3]))
                    }
                }
                .allowsHitTesting(false)

                if tool == .pose, let pose = reference.pose {
                    ZStack {
                        PoseOverlay(pose: pose, handleSize: 12, highlighted: dragJoint ?? hoverJoint?.name)
                        LimbDepthMarkers(pose: pose, perspective: reference.perspective)
                    }
                    .frame(width: fitted.width, height: fitted.height)
                    .offset(x: fitted.minX, y: fitted.minY)

                    if let hover = hoverJoint, dragJoint == nil {
                        Text(PoseData.displayName(hover.name))
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .glassEffect(.regular, in: .capsule)
                            .fixedSize()
                            .position(x: hover.at.x, y: hover.at.y - 22)
                            .allowsHitTesting(false)
                    }

                    if pose.isEdited {
                        HStack(spacing: 8) {
                            Label("Edited", systemImage: "hand.draw")
                                .font(.caption.weight(.semibold))
                            Button("Revert to Detected") { revertPose() }
                                .buttonStyle(.borderless)
                                .font(.caption)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .glassEffect(.regular, in: .capsule)
                        .padding(10)
                    }
                }
            }
            .contentShape(Rectangle())
            .gesture(drawGesture(fitted: fitted))
            .onContinuousHover { phase in
                guard tool == .pose, case .active(let location) = phase, let pose = reference.pose else {
                    if hoverJoint != nil { hoverJoint = nil }
                    return
                }
                let nearest = pose.joints.map { (name: $0.key, at: CGPoint(x: fitted.minX + $0.value.x * fitted.width, y: fitted.minY + $0.value.y * fitted.height)) }
                    .min { hypot($0.at.x - location.x, $0.at.y - location.y) < hypot($1.at.x - location.x, $1.at.y - location.y) }
                if let nearest, hypot(nearest.at.x - location.x, nearest.at.y - location.y) < 20 {
                    if hoverJoint?.name != nearest.name || hoverJoint?.at != nearest.at { hoverJoint = nearest }
                    NSCursor.openHand.set()
                } else if hoverJoint != nil {
                    hoverJoint = nil
                    NSCursor.arrow.set()
                }
            }
        }
        .background(.quaternary.opacity(0.3), in: .rect(cornerRadius: 12))
        .clipShape(.rect(cornerRadius: 12))
    }

    private func drawGesture(fitted: CGRect) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                let point = normalized(value.location, in: fitted)
                switch tool {
                case .head, .boxes:
                    if dragStart == nil { dragStart = normalized(value.startLocation, in: fitted) }
                    if let start = dragStart {
                        dragRect = CGRect(x: min(start.x, point.x), y: min(start.y, point.y),
                                          width: abs(point.x - start.x), height: abs(point.y - start.y))
                    }
                case .cover:
                    currentStroke.append(point)
                case .pose:
                    lastPoint = point
                    guard let index, var pose = controller.references[index].pose else { break }
                    if dragJoint == nil, hypot(value.translation.width, value.translation.height) > 3 {
                        // Start dragging the joint nearest the press (within ~20 pt).
                        let start = value.startLocation
                        dragJoint = pose.joints.min { a, b in
                            hypot(fitted.minX + a.value.x * fitted.width - start.x, fitted.minY + a.value.y * fitted.height - start.y)
                                < hypot(fitted.minX + b.value.x * fitted.width - start.x, fitted.minY + b.value.y * fitted.height - start.y)
                        }.flatMap { j in
                            hypot(fitted.minX + j.value.x * fitted.width - start.x, fitted.minY + j.value.y * fitted.height - start.y) < 20 ? j.key : nil
                        }
                        if dragJoint != nil {
                            poseUndo.append(pose)
                            if pose.original == nil { pose.original = pose.joints }
                        }
                    }
                    if let joint = dragJoint {
                        pose.joints[joint] = point
                        controller.references[index].pose = pose
                    }
                }
            }
            .onEnded { _ in
                guard let index else { return }
                switch tool {
                case .head:
                    if let rect = dragRect, rect.width > 0.02, rect.height > 0.02 { controller.references[index].headCrop = rect }
                case .boxes:
                    if let rect = dragRect, rect.width > 0.01, rect.height > 0.01 {
                        controller.references[index].detailBoxes.append(DetailBox(rect: rect))
                    }
                case .cover:
                    if !currentStroke.isEmpty {
                        controller.references[index].coverStrokes.append(CoverStroke(points: currentStroke, radius: brushRadius))
                    }
                case .pose:
                    if dragJoint != nil, var pose = controller.references[index].pose {
                        // Re-describe the edited pose; the stick figure sent follows the joints.
                        let ref = controller.references[index]
                        pose.description = ReferenceVision.describe(pose.joints, aspect: Double(ref.pixelWidth) / Double(max(ref.pixelHeight, 1)))
                        controller.references[index].pose = pose
                    } else if let start = dragStart ?? lastPoint, let pose = controller.references[index].pose,
                       let limb = ReferenceVision.limb(at: start, pose: pose,
                                                       aspect: Double(controller.references[index].pixelWidth) / Double(max(controller.references[index].pixelHeight, 1))) {
                        let current = controller.references[index].perspective.limbDepth[limb] ?? .neutral
                        controller.references[index].perspective.limbDepth[limb] = current.next
                    }
                }
                lastPoint = nil
                dragJoint = nil
                dragStart = nil
                dragRect = nil
                currentStroke = []
            }
    }

    private func revertPose() {
        guard let index, var pose = controller.references[index].pose, let original = pose.original else { return }
        poseUndo.append(pose)
        let ref = controller.references[index]
        pose.joints = original
        pose.description = ReferenceVision.describe(original, aspect: Double(ref.pixelWidth) / Double(max(ref.pixelHeight, 1)))
        controller.references[index].pose = pose
    }

    private func normalized(_ point: CGPoint, in fitted: CGRect) -> CGPoint {
        CGPoint(x: min(max((point.x - fitted.minX) / fitted.width, 0), 1),
                y: min(max((point.y - fitted.minY) / fitted.height, 0), 1))
    }

    private func fittedRect(imageSize: CGSize, in container: CGSize) -> CGRect {
        guard imageSize.width > 0, imageSize.height > 0 else { return CGRect(origin: .zero, size: container) }
        let scale = min(container.width / imageSize.width, container.height / imageSize.height)
        let size = CGSize(width: imageSize.width * scale, height: imageSize.height * scale)
        return CGRect(x: (container.width - size.width) / 2, y: (container.height - size.height) / 2, width: size.width, height: size.height)
    }

    // MARK: Tool controls

    @ViewBuilder
    private func toolControls(reference: ReferenceImage) -> some View {
        switch tool {
        case .head:
            HStack {
                Text(reference.headCrop == nil ? "No face found. Draw the area yourself." : "Yellow: sent for face, hair, expression and makeup.")
                    .font(.callout).foregroundStyle(.secondary)
                Spacer()
                Button("Use Whole Image") { if let index { controller.references[index].headCrop = nil } }
                    .buttonStyle(.glass)
            }
        case .boxes:
            VStack(alignment: .leading, spacing: 6) {
                if reference.detailBoxes.isEmpty {
                    Text("No boxes yet. Without boxes, details are taken from the whole (covered) image.")
                        .font(.callout).foregroundStyle(.secondary)
                }
                ForEach(Array(reference.detailBoxes.enumerated()), id: \.element.id) { i, box in
                    HStack {
                        Text("\(i + 1)").font(.callout.monospacedDigit().bold()).foregroundStyle(.cyan)
                        TextField("Label", text: Binding(
                            get: { box.label },
                            set: { if let index { controller.references[index].detailBoxes[i].label = $0 } }
                        ), prompt: Text("Label, e.g. rose tattoo"))
                        .textFieldStyle(.roundedBorder)
                        if let place = ReferenceVision.bodyLocation(of: box.rect, pose: reference.pose) {
                            Text(place).font(.caption).foregroundStyle(.secondary)
                        }
                        Button {
                            if let index { controller.references[index].detailBoxes.remove(at: i) }
                        } label: { Image(systemName: "trash") }
                        .buttonStyle(.borderless)
                    }
                }
            }
        case .cover:
            HStack {
                Text("Brush size")
                Slider(value: $brushRadius, in: 0.01...0.12).frame(width: 180)
                Spacer()
                Button("Undo Stroke") { if let index, !controller.references[index].coverStrokes.isEmpty { controller.references[index].coverStrokes.removeLast() } }
                    .disabled(reference.coverStrokes.isEmpty)
                Button("Clear All") { if let index { controller.references[index].coverStrokes = [] } }
                    .disabled(reference.coverStrokes.isEmpty)
            }
            .buttonStyle(.glass)
        case .pose:
            // One compact row, so the image stays as big as in the other tools.
            HStack(alignment: .center) {
                Text(reference.pose?.description ?? "No body pose found in this image.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .layoutPriority(-1)
                    .help(reference.pose?.description ?? "")
                Spacer()
                if reference.pose != nil {
                    Button {
                        showingPerspective.toggle()
                    } label: {
                        Label("Perspective", systemImage: "cube.transparent")
                    }
                    .buttonStyle(.glass)
                    .popover(isPresented: $showingPerspective, arrowEdge: .top) {
                        ScrollView { PerspectivePanel(referenceID: referenceID).padding(16) }
                            .frame(width: 420, height: 380)
                    }
                    .help("Camera height and which limbs point toward or away from the camera")
                }
                Button("Undo Move") {
                    if let index, let last = poseUndo.popLast() { controller.references[index].pose = last }
                }
                .keyboardShortcut("z", modifiers: .command)
                .disabled(poseUndo.isEmpty)
                Button(reference.pose == nil ? "Add Figure" : "Reset Figure") {
                    if let index {
                        let old = controller.references[index].pose
                        if let old { poseUndo.append(old) }
                        var figure = ReferenceVision.defaultFigure(aspect: Double(reference.pixelWidth) / Double(max(reference.pixelHeight, 1)))
                        figure.original = old?.original ?? old?.joints
                        controller.references[index].pose = figure
                    }
                }
                .help("A neutral standing figure you can drag into shape")
                Button {
                    if let data = controller.posePNG(for: referenceID) { exportPose = CardPNGDocument(data: data) }
                } label: {
                    Label("Export PNG…", systemImage: "square.and.arrow.up")
                }
                .buttonStyle(.glass)
                .disabled(reference.pose == nil)
                .help("OpenPose-style stick figure for ControlNet (Stable Diffusion, Flux)")
            }
        }
    }

    // MARK: Preview

    private var preview: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("What will be sent", systemImage: "paperplane").font(.headline)
                Spacer()
                if isBuilding { ProgressView().controlSize(.small) }
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if parts.isEmpty {
                        Text("Nothing yet. Pick what this reference contributes (Pose, Hair, Wardrobe…) on its tile.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                    ForEach(parts) { part in
                        VStack(alignment: .leading, spacing: 6) {
                            if let cg = part.preview {
                                Image(nsImage: NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height)))
                                    .resizable()
                                    .scaledToFit()
                                    .frame(maxWidth: .infinity, maxHeight: 240)
                                    .clipShape(.rect(cornerRadius: 10))
                            }
                            Text(part.title).font(.callout.weight(.semibold))
                            if let note = part.note {
                                Text(note).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            HStack {
                Spacer()
                Button("Done") { dismiss() }
                    .buttonStyle(.glassProminent)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
    }

    private func rebuild(reference: ReferenceImage, archive: Data) async {
        isBuilding = true
        let letter = ReferencePayload.letter(index ?? 0)
        let built = await Task.detached(priority: .userInitiated) {
            ReferencePayload.parts(for: reference, archive: archive, letter: letter)
        }.value
        parts = built
        isBuilding = false
    }
}
