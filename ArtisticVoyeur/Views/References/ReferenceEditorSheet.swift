import SwiftUI
import UniformTypeIdentifiers

/// Crop, mark and cover a reference, and see exactly what will be sent.
struct ReferenceEditorSheet: View {
    let referenceID: UUID
    @Environment(AnalysisController.self) private var controller
    @Environment(\.dismiss) private var dismiss

    enum Tool: String, CaseIterable, Identifiable {
        case head = "Head Crop", boxes = "Detail Boxes", cover = "Cover", pose = "Pose", paint = "Paint Pose", face = "Face"
        var id: String { rawValue }
        var symbol: String {
            switch self {
            case .head: "person.crop.square"
            case .boxes: "rectangle.dashed"
            case .cover: "paintbrush.pointed"
            case .pose: "figure.stand"
            case .paint: "paintpalette"
            case .face: "face.smiling"
            }
        }
        var help: String {
            switch self {
            case .head: "Drag to draw the area sent for face, hair, expression and makeup."
            case .boxes: "Drag to draw a box around a tattoo or detail. Each box is sent as its own close-up."
            case .cover: "Paint over anything you don't want sent. Covered areas are sent as flat grey."
            case .pose: "Drag the white dots, or click one and use the arrow keys (⇧ for bigger steps). ⌥-drag the pelvis to move the whole figure. Click a line to mark that part toward or away from the camera."
            case .paint: "Draw a stroke along each part you can see. Paint what's in front last, and leave hidden parts out. Sent instead of the stick figure, never with the photo."
            case .face: "Drag the white dots: brows, eyelids, pupils, mouth, nose (turn) and the top of the head (tilt). Only the words are sent, never the drawing."
            }
        }
    }

    @State private var tool: Tool

    init(referenceID: UUID, tool: Tool = .head) {
        self.referenceID = referenceID
        _tool = State(initialValue: tool)
    }

    @State private var dragStart: CGPoint?
    @State private var dragRect: CGRect?
    @State private var currentStroke: [CGPoint] = []
    @State private var brushRadius = 0.03
    @State private var parts: [ReferencePayload.Part] = []
    @State private var isBuilding = false
    @State private var exportPose: CardPNGDocument?
    /// The joint being dragged in the Pose tool.
    @State private var dragJoint: String?
    @State private var poseUndo: [(person: UUID, pose: PoseData)] = []
    /// Someone else's figure under the pointer: a click edits them.
    @State private var hoverPerson: (letter: String, at: CGPoint)?
    @State private var showingPerspective = false
    /// The joint under the pointer in the Pose tool, with where to show its name.
    @State private var hoverJoint: (name: String, at: CGPoint)?
    /// The line under the pointer in the Pose tool (no dot near), with where to show its name.
    @State private var hoverPart: (name: String, at: CGPoint)?
    /// The joint the arrow keys move.
    @State private var selectedJoint: String?
    @State private var lastNudge: (joint: String, time: Date)?
    /// ⌥-dragging the pelvis: the pose when the drag began.
    @State private var figureDrag: PoseData?
    @State private var brush = PaintBrush()
    @State private var viewport = CanvasViewport()
    @State private var parentSize: CGSize = Self.mainWindowSize
    @FocusState private var canvasFocused: Bool
    /// The hand whose own-words place is being typed ("left" / "right").
    @State private var typingHand: String?
    @State private var handText = ""
    @AppStorage("referencePreviewHidden") private var previewHidden = false

    private static var mainWindowSize: CGSize {
        (NSApp.mainWindow ?? NSApp.keyWindow)?.contentLayoutRect.size ?? CGSize(width: 1000, height: 700)
    }
    /// As big as the main window, with a slim margin.
    private var sheetSize: CGSize {
        CGSize(width: max(parentSize.width - 24, 820), height: max(parentSize.height - 24, 540))
    }

    private var index: Int? { controller.references.firstIndex { $0.id == referenceID } }

    var body: some View {
        if let index, let image = controller.referenceImages[referenceID] {
            let reference = controller.references[index]
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 12) {
                        Picker("Tool", selection: $tool) {
                            ForEach(Tool.allCases) { tool in
                                Label(tool.rawValue, systemImage: tool.symbol).tag(tool)
                            }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .frame(maxWidth: 720, alignment: .leading)
                        Spacer(minLength: 0)
                        Button {
                            withAnimation(.smooth(duration: 0.25)) { previewHidden.toggle() }
                        } label: {
                            Label(previewHidden ? "Show What's Sent" : "Hide What's Sent", systemImage: "sidebar.right")
                        }
                        .buttonStyle(.glass)
                        .help(previewHidden ? "Show the column with exactly what will be sent" : "Hide the column to give the image more room")
                        Button("Done") { dismiss() }
                            .buttonStyle(.glassProminent)
                            .keyboardShortcut(.defaultAction)
                    }
                    Text(tool.help).font(.callout).foregroundStyle(.secondary)

                    if reference.hasSeveralPeople, tool == .pose || tool == .paint || tool == .head || tool == .face {
                        PeopleBar(referenceID: referenceID)
                    }

                    if tool == .face {
                        FaceTab(referenceID: referenceID)
                            .id(reference.activePersonID)
                    } else {
                        canvas(image: image, reference: reference)

                        toolControls(reference: reference)
                    }
                }
                .padding(20)
                .frame(minWidth: 520)

                if !previewHidden {
                    Divider()

                    preview
                        .frame(width: 300)
                }
            }
            .frame(width: sheetSize.width, height: sheetSize.height)
            .background { EditorWindowBridge(viewport: viewport) { parentSize = $0 } }
            .onChange(of: reference.activePersonID) { if dragJoint == nil { selectedJoint = nil }; hoverJoint = nil; hoverPart = nil; hoverPerson = nil; lastNudge = nil }
            .onChange(of: tool) { selectedJoint = nil; hoverPerson = nil; hoverJoint = nil; hoverPart = nil; viewport.pointer = nil }
            .onChange(of: viewport.zoom) { hoverJoint = nil; hoverPart = nil }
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
            let imageSize = CGSize(width: reference.pixelWidth, height: reference.pixelHeight)
            let fitted = viewport.rect(image: imageSize, in: proxy.size)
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

                    for stroke in reference.coverStrokes + (tool == .cover ? [CoverStroke(points: currentStroke, radius: brushRadius)] : []) where !stroke.points.isEmpty {
                        var path = Path()
                        path.addLines(stroke.points.map(p))
                        let width = stroke.radius * 2 * fitted.width
                        context.stroke(path, with: .color(Color(white: 0.5)), style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
                        let first = p(stroke.points[0])
                        context.fill(Path(ellipseIn: CGRect(x: first.x - width / 2, y: first.y - width / 2, width: width, height: width)), with: .color(Color(white: 0.5)))
                    }
                    // Each box only in the tool that edits it, so it isn't in the way elsewhere.
                    if tool == .head, let head = reference.headCrop {
                        context.stroke(Path(roundedRect: r(head), cornerRadius: 6), with: .color(.yellow), style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
                    }
                    for (i, box) in reference.detailBoxes.enumerated() where tool == .boxes {
                        context.stroke(Path(roundedRect: r(box.rect), cornerRadius: 4), with: .color(.cyan), lineWidth: 2)
                        context.draw(Text("\(i + 1)").font(.caption.bold()).foregroundStyle(.cyan), at: CGPoint(x: r(box.rect).minX + 8, y: r(box.rect).minY - 8))
                    }
                    if let dragRect {
                        context.stroke(Path(r(dragRect)), with: .color(tool == .head ? .yellow : .cyan), style: StrokeStyle(lineWidth: 2, dash: [4, 3]))
                    }
                }
                .allowsHitTesting(false)

                if tool == .paint {
                    PaintLayer(reference: reference, brush: brush, stroke: currentStroke, pointer: viewport.pointer, imageRect: fitted)
                        .allowsHitTesting(false)
                }

                if tool == .pose, reference.hasSeveralPeople {
                    ForEach(Array(reference.allPeople.enumerated()), id: \.element.id) { i, person in
                        if person.id != reference.activePersonID, let pose = person.pose {
                            PoseOverlay(pose: pose, handleSize: 6, imageRect: fitted, person: i)
                                .opacity(person.included ? 0.65 : 0.25)
                        }
                    }
                    if let hover = hoverPerson, dragJoint == nil {
                        Text("Person \(hover.letter): click to edit")
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .glassEffect(.regular, in: .capsule)
                            .fixedSize()
                            .position(x: hover.at.x, y: hover.at.y - 24)
                            .allowsHitTesting(false)
                    }
                }

                if tool == .pose, let pose = reference.pose {
                    ZStack {
                        PoseOverlay(pose: pose, handleSize: 12, highlighted: dragJoint ?? hoverJoint?.name,
                                    selected: selectedJoint, imageRect: fitted,
                                    person: reference.hasSeveralPeople ? reference.activeIndex : nil)
                        LimbDepthMarkers(pose: pose, perspective: reference.perspective,
                                         highlighted: dragJoint == nil ? hoverPart?.name : nil)
                            .frame(width: fitted.width, height: fitted.height)
                            .position(x: fitted.midX, y: fitted.midY)
                    }
                    .allowsHitTesting(false)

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

                    if let part = hoverPart, dragJoint == nil {
                        let depth = reference.perspective.limbDepth[part.name] ?? .neutral
                        Text("\(PosePerspective.partName(part.name)): \(PosePerspective.label(depth, for: part.name))")
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .glassEffect(.regular, in: .capsule)
                            .fixedSize()
                            .position(x: part.at.x, y: part.at.y - 24)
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
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
            .clipped()
            .contentShape(Rectangle())
            .onChange(of: proxy.size, initial: true) { viewport.layout(image: imageSize, container: proxy.size) }
            .gesture(drawGesture(fitted: fitted))
            .focusable()
            .focusEffectDisabled()
            .focused($canvasFocused)
            .onKeyPress(keys: [.leftArrow, .rightArrow, .upArrow, .downArrow], phases: [.down, .repeat]) { press in
                nudge(press, fitted: fitted) ? .handled : .ignored
            }
            .onContinuousHover { phase in
                if case .active(let location) = phase { viewport.pointer = location } else { viewport.pointer = nil }
                if tool == .pose, case .active(let location) = phase, reference.hasSeveralPeople,
                   !isOnActive(location, reference: reference, fitted: fitted),
                   let other = person(near: location, reference: reference, fitted: fitted) {
                    hoverJoint = nil
                    hoverPart = nil
                    hoverPerson = (reference.letter(of: other) ?? "", location)
                    NSCursor.pointingHand.set()
                    return
                }
                if hoverPerson != nil { hoverPerson = nil; NSCursor.arrow.set() }
                guard tool == .pose, case .active(let location) = phase, let pose = reference.pose else {
                    if hoverJoint != nil { hoverJoint = nil }
                    if hoverPart != nil { hoverPart = nil }
                    return
                }
                let nearest = pose.joints.map { (name: $0.key, at: CGPoint(x: fitted.minX + $0.value.x * fitted.width, y: fitted.minY + $0.value.y * fitted.height)) }
                    .min { hypot($0.at.x - location.x, $0.at.y - location.y) < hypot($1.at.x - location.x, $1.at.y - location.y) }
                if let nearest, hypot(nearest.at.x - location.x, nearest.at.y - location.y) < Self.dotReach {
                    if hoverPart != nil { hoverPart = nil }
                    if hoverJoint?.name != nearest.name || hoverJoint?.at != nearest.at { hoverJoint = nearest }
                    NSCursor.openHand.set()
                } else {
                    let part = part(at: location, in: pose, aspect: reference.aspectRatio, fitted: fitted)
                    if hoverJoint != nil || (part == nil && hoverPart != nil) { NSCursor.arrow.set() }
                    if part != nil { NSCursor.pointingHand.set() }
                    hoverJoint = nil
                    hoverPart = part.map { ($0, location) }
                }
            }
        }
        .background(.quaternary.opacity(0.3), in: .rect(cornerRadius: 12))
        .clipShape(.rect(cornerRadius: 12))
        .overlay(alignment: .bottomTrailing) { zoomControls.padding(12) }
    }

    private var zoomControls: some View {
        HStack(spacing: 2) {
            Button("Zoom Out", systemImage: "minus.magnifyingglass") { viewport.zoom(by: 1 / 1.4) }
                .keyboardShortcut("-", modifiers: .command)
                .disabled(!viewport.isZoomed)
            Button { viewport.fit() } label: {
                Text("\(Int((viewport.zoom * 100).rounded()))%").monospacedDigit().frame(width: 46)
            }
            .keyboardShortcut("0", modifiers: .command)
            .help("Fit the image (⌘0, or double-click outside the figure)")
            Button("Zoom In", systemImage: "plus.magnifyingglass") { viewport.zoom(by: 1.4) }
                .keyboardShortcut("+", modifiers: .command)
                .disabled(viewport.zoom >= CanvasViewport.maxZoom)
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.borderless)
        .font(.callout)
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .glassEffect(.regular, in: .capsule)
        .help("Pinch or ⌘-scroll to zoom, scroll to move around")
    }

    /// Arrow keys move the selected joint by one screen point (⇧ ten), so zooming in makes the steps finer.
    private func nudge(_ press: KeyPress, fitted: CGRect) -> Bool {
        guard tool == .pose, let joint = selectedJoint, let index,
              var pose = controller.references[index].pose, let at = pose.joints[joint], fitted.width > 0 else { return false }
        let step: CGFloat = press.modifiers.contains(.shift) ? 10 : 1
        var delta = CGSize.zero
        switch press.key {
        case .leftArrow: delta.width = -step
        case .rightArrow: delta.width = step
        case .upArrow: delta.height = -step
        default: delta.height = step
        }
        // A run of key presses is one Undo Move.
        if lastNudge?.joint != joint || Date().timeIntervalSince(lastNudge?.time ?? .distantPast) > 1 { remember(pose) }
        lastNudge = (joint, Date())
        if pose.original == nil { pose.original = pose.joints }
        pose.move(joint, to: CGPoint(x: at.x + delta.width / fitted.width, y: at.y + delta.height / fitted.height))
        hoverJoint = nil
        save(pose, at: index)
        return true
    }

    /// Stores an edited pose with a fresh description; the stick figure that is sent follows the joints.
    private func save(_ pose: PoseData, at index: Int) {
        var pose = pose
        let ref = controller.references[index]
        pose.description = ReferenceVision.describe(pose.joints, aspect: ref.aspectRatio)
        controller.references[index].pose = pose
    }

    private func remember(_ pose: PoseData) {
        guard let index else { return }
        poseUndo.append((controller.references[index].activePersonID, pose))
    }

    private func undoPose() {
        guard let index else { return }
        // Skip steps of someone who has been removed since.
        while let last = poseUndo.popLast() {
            guard controller.references[index].allPeople.contains(where: { $0.id == last.person }) else { continue }
            controller.references[index].select(last.person)
            controller.references[index].pose = last.pose
            lastNudge = nil
            return
        }
    }

    /// Whether a spot belongs to the figure being edited (it wins where figures overlap).
    private func isOnActive(_ spot: CGPoint, reference: ReferenceImage, fitted: CGRect) -> Bool {
        guard let pose = reference.pose else { return false }
        return joint(near: spot, in: pose, fitted: fitted, reach: Self.dotReach) != nil
            || part(at: spot, in: pose, aspect: reference.aspectRatio, fitted: fitted) != nil
    }

    /// Someone else's figure at a spot.
    private func person(near spot: CGPoint, reference: ReferenceImage, fitted: CGRect) -> UUID? {
        reference.allPeople.first { person in
            guard person.id != reference.activePersonID, let pose = person.pose else { return false }
            return joint(near: spot, in: pose, fitted: fitted, reach: Self.dotReach) != nil
                || part(at: spot, in: pose, aspect: reference.aspectRatio, fitted: fitted) != nil
        }?.id
    }

    /// The joint nearest a spot on the canvas, within `reach` points.
    private func joint(near spot: CGPoint, in pose: PoseData, fitted: CGRect, reach: CGFloat) -> String? {
        func distance(_ p: CGPoint) -> CGFloat {
            hypot(fitted.minX + p.x * fitted.width - spot.x, fitted.minY + p.y * fitted.height - spot.y)
        }
        return pose.joints.min { distance($0.value) < distance($1.value) }.flatMap { distance($0.value) < reach ? $0.key : nil }
    }

    /// How near a dot the pointer must be (points) for the dot to win over the line under it.
    private static let dotReach: CGFloat = 14

    /// The line within 14 points of a spot on the canvas, at any zoom.
    private func part(at spot: CGPoint, in pose: PoseData, aspect: Double, fitted: CGRect) -> String? {
        guard fitted.width > 0, fitted.height > 0 else { return nil }
        let point = CGPoint(x: (spot.x - fitted.minX) / fitted.width, y: (spot.y - fitted.minY) / fitted.height)
        return ReferenceVision.part(at: point, pose: pose, aspect: aspect, reach: 14 / fitted.height)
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
                case .face: break   // has its own drawing
                case .cover:
                    currentStroke.append(point)
                case .paint:
                    currentStroke.append(point)
                    viewport.pointer = value.location
                case .pose:
                    guard let index, var pose = controller.references[index].pose else { break }
                    if dragJoint == nil, hypot(value.translation.width, value.translation.height) > 3 {
                        // Start dragging the joint nearest the press (within ~20 pt).
                        dragJoint = joint(near: value.startLocation, in: pose, fitted: fitted, reach: 20)
                        if dragJoint == nil {
                            let reference = controller.references[index]
                            if let other = reference.allPeople.first(where: { person in
                                person.id != reference.activePersonID
                                    && person.pose.map { joint(near: value.startLocation, in: $0, fitted: fitted, reach: Self.dotReach) != nil } ?? false
                            }), let figure = other.pose {
                                controller.references[index].select(other.id)
                                pose = figure
                                dragJoint = joint(near: value.startLocation, in: figure, fitted: fitted, reach: Self.dotReach)
                            }
                        }
                        if dragJoint != nil {
                            remember(pose)
                            if pose.original == nil { pose.original = pose.joints }
                            selectedJoint = dragJoint
                            lastNudge = nil
                            if dragJoint == "root", NSEvent.modifierFlags.contains(.option) { figureDrag = pose }
                        }
                    }
                    if var figure = figureDrag {
                        figure.moveAll(by: CGSize(width: value.translation.width / fitted.width, height: value.translation.height / fitted.height))
                        controller.references[index].pose = figure
                    } else if let joint = dragJoint {
                        pose.move(joint, to: point)
                        controller.references[index].pose = pose
                    }
                }
            }
            .onEnded { value in
                canvasFocused = true
                defer {
                    dragJoint = nil
                    figureDrag = nil
                    dragStart = nil
                    dragRect = nil
                    currentStroke = []
                }
                guard let index else { return }
                let isClick = hypot(value.translation.width, value.translation.height) <= 3
                let isDoubleClick = isClick && NSApp.currentEvent?.clickCount == 2
                switch tool {
                case .face: break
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
                case .paint:
                    let reference = controller.references[index]
                    guard let stroke = brush.stroke(currentStroke, reference: reference) else { break }
                    brush.remember(reference)
                    controller.changePainting(referenceID, of: reference.activePersonID) { $0.paint { $0.strokes.append(stroke) } }
                case .pose:
                    if dragJoint != nil, let pose = controller.references[index].pose {
                        save(pose, at: index)
                    } else if isClick, let pose = controller.references[index].pose,
                              let joint = joint(near: value.location, in: pose, fitted: fitted, reach: Self.dotReach) {
                        selectedJoint = joint
                    } else if isClick, let pose = controller.references[index].pose,
                              let part = part(at: value.location, in: pose, aspect: controller.references[index].aspectRatio, fitted: fitted) {
                        let current = controller.references[index].perspective.limbDepth[part] ?? .neutral
                        controller.references[index].perspective.limbDepth[part] = current.next
                    } else if isClick, let other = person(near: value.location, reference: controller.references[index], fitted: fitted) {
                        controller.references[index].select(other)
                    } else if isClick {
                        selectedJoint = nil
                        if isDoubleClick { viewport.fit() }
                    }
                }
                if isDoubleClick, tool == .head || tool == .boxes { viewport.fit() }
            }
    }

    private func revertPose() {
        guard let index, var pose = controller.references[index].pose, let original = pose.original else { return }
        remember(pose)
        pose.joints = original
        lastNudge = nil
        save(pose, at: index)
    }

    private func normalized(_ point: CGPoint, in fitted: CGRect) -> CGPoint {
        CGPoint(x: min(max((point.x - fitted.minX) / fitted.width, 0), 1),
                y: min(max((point.y - fitted.minY) / fitted.height, 0), 1))
    }

    // MARK: Tool controls

    @ViewBuilder
    private func toolControls(reference: ReferenceImage) -> some View {
        switch tool {
        case .face: EmptyView()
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
                        if let place = ReferencePayload.boxLocation(box.rect, in: reference) {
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
        case .paint: PaintPoseControls(referenceID: referenceID, brush: brush)
        case .pose:
            // Two compact rows, so the image stays big.
            let described = reference.activeDescription
            if let pose = reference.pose {
                HStack(spacing: 10) {
                    handMenu("left", pose: pose, reference: reference)
                    handMenu("right", pose: pose, reference: reference)
                    Spacer(minLength: 0)
                    if !reference.hasSeveralPeople { AddPersonMenu(referenceID: referenceID) }
                }
                .alert("The subject's \(typingHand ?? "left") hand…", isPresented: Binding(get: { typingHand != nil }, set: { if !$0 { typingHand = nil } })) {
                    TextField("e.g. holds the edge of the table", text: $handText)
                    Button("Set") { if let typingHand { setHand(typingHand, to: handText) } }
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text("Finish the sentence in your own words.")
                }
            }
            HStack(alignment: .center) {
                Text(described ?? "No body pose found in this image.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .layoutPriority(-1)
                    .help(described ?? "")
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
                Button("Undo Move") { undoPose() }
                .keyboardShortcut("z", modifiers: .command)
                .disabled(poseUndo.isEmpty)
                Button(reference.pose == nil ? "Add Figure" : "Reset Figure") {
                    if let index {
                        let old = controller.references[index].pose
                        if let old { remember(old) }
                        var figure = ReferenceVision.defaultFigure(aspect: Double(reference.pixelWidth) / Double(max(reference.pixelHeight, 1)))
                        figure.original = old?.original ?? old?.joints
                        figure.handContacts = old?.handContacts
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

    /// "Left hand: Auto ▾": what the hand rests on. The subject's own left and right.
    private func handMenu(_ side: String, pose: PoseData, reference: ReferenceImage) -> some View {
        let place = pose.handContacts?[side]
        let label = place.flatMap { reference.contactLabel($0) }
        return Menu {
            Toggle("Auto (from the dots)", isOn: Binding(get: { place == nil }, set: { _ in setHand(side, to: nil) }))
            Divider()
            ForEach(PoseData.handPlaces, id: \.self) { option in
                Toggle(option, isOn: Binding(get: { place == option }, set: { _ in setHand(side, to: option) }))
            }
            // On someone else.
            if reference.hasSeveralPeople {
                Divider()
                ForEach(reference.includedPeople.filter { $0.person.id != reference.activePersonID }, id: \.person.id) { item in
                    Menu("Person \(item.letter)") {
                        ForEach(ReferenceImage.otherPlaces, id: \.self) { spot in
                            let stored = ReferenceImage.contact(on: item.person.id, place: spot)
                            Toggle(spot, isOn: Binding(get: { place == stored }, set: { _ in setHand(side, to: stored) }))
                        }
                    }
                }
            }
            Divider()
            Button("Own Words…") {
                handText = place.flatMap { PoseData.handPlaces.contains($0) || ReferenceImage.otherContact($0) != nil ? nil : $0 } ?? ""
                typingHand = side
            }
        } label: {
            Label("\(side.capitalized) hand on: \(label ?? "Auto")", systemImage: "hand.raised")
                .lineLimit(1)
        }
        .menuStyle(.button)
        .buttonStyle(.glass)
        .frame(maxWidth: 260)
        .fixedSize(horizontal: true, vertical: false)
        .help("What the subject's own \(side) hand rests on. Your choice goes before what the app reads from the dots.")
    }

    private func setHand(_ side: String, to place: String?) {
        guard let index, var pose = controller.references[index].pose else { return }
        remember(pose)
        lastNudge = nil
        let trimmed = place?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        var hands = pose.handContacts ?? [:]
        hands[side] = trimmed.isEmpty ? nil : trimmed
        pose.handContacts = hands.isEmpty ? nil : hands
        save(pose, at: index)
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
        }
        .padding(20)
    }

    private func rebuild(reference: ReferenceImage, archive: Data) async {
        // Wait out a drag or a run of arrow keys before building the preview again.
        if !parts.isEmpty { try? await Task.sleep(for: .milliseconds(150)) }
        guard !Task.isCancelled else { return }
        isBuilding = true
        let letter = ReferencePayload.letter(index ?? 0)
        let built = await Task.detached(priority: .userInitiated) {
            ReferencePayload.parts(for: reference, archive: archive, letter: letter)
        }.value
        guard !Task.isCancelled else { return }
        parts = built
        isBuilding = false
    }
}
