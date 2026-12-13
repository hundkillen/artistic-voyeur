import SwiftUI

/// The brush in Paint Pose, with its own undo.
@MainActor
@Observable
final class PaintBrush {
    enum Mode: String, CaseIterable, Identifiable {
        case brush = "Brush", fill = "Outline & Fill", erase = "Erase"
        var id: String { rawValue }
        var symbol: String {
            switch self {
            case .brush: "paintbrush.pointed"
            case .fill: "lasso"
            case .erase: "eraser"
            }
        }
    }

    var mode: Mode = .brush
    /// nil = Auto: the part comes from the figure's nearest line.
    var part: PaintPart?
    /// Times the width that fits the part.
    var size = 1.0
    private(set) var undo: [(person: UUID, painting: PosePainting?)] = []

    /// The part a stroke gets. Auto needs a figure; without one it's the torso.
    func part(for points: [CGPoint], reference: ReferenceImage) -> PaintPart {
        if let part { return part }
        guard let pose = reference.pose else { return .torso }
        return PosePainter.part(along: points, pose: pose, perspective: reference.perspective, aspect: reference.aspectRatio) ?? .torso
    }

    func radius(for part: PaintPart?, reference: ReferenceImage) -> Double {
        size * PosePainter.brushRadius(part ?? .leftArm, pose: reference.pose, aspect: reference.aspectRatio)
    }

    func stroke(_ points: [CGPoint], reference: ReferenceImage) -> PaintStroke? {
        guard !points.isEmpty else { return nil }
        let part = mode == .erase ? nil : part(for: points, reference: reference)
        if mode == .fill {
            let xs = points.map(\.x), ys = points.map(\.y)
            guard points.count > 2, (xs.max() ?? 0) - (xs.min() ?? 0) > 0.005, (ys.max() ?? 0) - (ys.min() ?? 0) > 0.005 else { return nil }
        }
        return PaintStroke(part: part, points: Self.thinned(points), radius: radius(for: part, reference: reference), isFill: mode == .fill)
    }

    /// Drops points that add nothing, so a long drag stays small in History.
    static func thinned(_ points: [CGPoint]) -> [CGPoint] {
        guard let first = points.first, let last = points.last else { return [] }
        var out = [first]
        for p in points.dropFirst() where hypot(p.x - out[out.count - 1].x, p.y - out[out.count - 1].y) > 0.003 { out.append(p) }
        if out.count > 1 { out[out.count - 1] = last }
        return out
    }

    func remember(_ reference: ReferenceImage) {
        undo.append((reference.activePersonID, reference.painting))
        if undo.count > 60 { undo.removeFirst() }
    }

    /// Takes back the last step and shows whose it was.
    func undoLast(_ reference: inout ReferenceImage) {
        while let last = undo.popLast() {
            guard reference.allPeople.contains(where: { $0.id == last.person }) else { continue }
            reference.select(last.person)
            reference.painting = last.painting
            return
        }
    }
}

/// Keeps the drawn painting until it changes, so moving the pointer doesn't redraw it.
@MainActor
private final class PaintCache {
    private var painting: PosePainting?
    private var size = CGSize.zero
    private var image: CGImage?

    func image(for painting: PosePainting, width: Int, height: Int) -> CGImage? {
        let size = CGSize(width: width, height: height)
        if painting.strokes != self.painting?.strokes || painting.base != self.painting?.base || size != self.size {
            self.painting = painting
            self.size = size
            image = PosePainter.image(painting, width: width, height: height)
        }
        return image
    }
}

/// The painting over the photo, the stroke being drawn and the size of the brush.
struct PaintLayer: View {
    let reference: ReferenceImage
    let brush: PaintBrush
    let stroke: [CGPoint]
    let pointer: CGPoint?
    let imageRect: CGRect
    @State private var own = PaintCache()

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(reference.allPeople.filter { $0.id != reference.activePersonID && $0.painting?.isEmpty == false }) { person in
                if let painting = person.painting {
                    OtherPainting(painting: painting, width: reference.pixelWidth, height: reference.pixelHeight)
                        .frame(width: imageRect.width, height: imageRect.height)
                        .offset(x: imageRect.minX, y: imageRect.minY)
                        .opacity(0.3)
                }
            }
            if let painting = reference.painting, !painting.isEmpty,
               let image = own.image(for: painting, width: reference.pixelWidth, height: reference.pixelHeight) {
                Image(decorative: image, scale: 1)
                    .resizable()
                    .frame(width: imageRect.width, height: imageRect.height)
                    .offset(x: imageRect.minX, y: imageRect.minY)
                    .opacity(painting.isOn ? 0.68 : 0.3)
            }
            Canvas { context, _ in
                func p(_ n: CGPoint) -> CGPoint { CGPoint(x: imageRect.minX + n.x * imageRect.width, y: imageRect.minY + n.y * imageRect.height) }
                let part = brush.mode == .erase || stroke.isEmpty ? brush.part : brush.part(for: stroke, reference: reference)
                let color = brush.mode == .erase ? Color(white: 0.5) : part.map { Color(cgColor: PosePainter.color($0)) } ?? .white
                if !stroke.isEmpty {
                    var path = Path()
                    path.addLines(stroke.map(p))
                    if brush.mode == .fill {
                        path.closeSubpath()
                        context.fill(path, with: .color(color.opacity(0.5)))
                        context.stroke(path, with: .color(color), lineWidth: 2)
                    } else {
                        let width = brush.radius(for: brush.mode == .erase ? nil : part, reference: reference) * 2 * imageRect.width
                        if stroke.count == 1 { path.addLine(to: CGPoint(x: p(stroke[0]).x + 0.1, y: p(stroke[0]).y)) }
                        context.opacity = 0.75
                        context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
                        context.opacity = 1
                    }
                }
                if let pointer, brush.mode != .fill {
                    let radius = brush.radius(for: brush.mode == .erase ? nil : part, reference: reference) * imageRect.width
                    let ring = Path(ellipseIn: CGRect(x: pointer.x - radius, y: pointer.y - radius, width: radius * 2, height: radius * 2))
                    context.stroke(ring, with: .color(.black.opacity(0.6)), lineWidth: 2.5)
                    context.stroke(ring, with: .color(color), lineWidth: 1.5)
                }
            }
        }
    }
}

private struct OtherPainting: View {
    let painting: PosePainting
    let width: Int
    let height: Int
    @State private var cache = PaintCache()

    var body: some View {
        if let image = cache.image(for: painting, width: width, height: height) { Image(decorative: image, scale: 1).resizable() }
    }
}

/// Colours, brush, hidden parts and Read Pose under the canvas.
struct PaintPoseControls: View {
    let referenceID: UUID
    @Bindable var brush: PaintBrush
    @Environment(AnalysisController.self) private var controller
    @Environment(SettingsStore.self) private var settings
    @State private var isFilling = false
    @State private var isReading = false
    @State private var message: String?

    private var index: Int? { controller.references.firstIndex { $0.id == referenceID } }

    var body: some View {
        if let index {
            let reference = controller.references[index]
            let painting = reference.painting ?? PosePainting()
            VStack(alignment: .leading, spacing: 10) {
                colors(reference)
                tools(reference, painting)
                if !painting.isEmpty { reading(reference, painting) }
                if !reference.aspects.contains("Pose") {
                    HStack(spacing: 8) {
                        Label("This reference isn't used for Pose, so the painting isn't sent.", systemImage: "info.circle")
                            .foregroundStyle(.secondary)
                        Button("Use for Pose") { controller.references[index].aspects.append("Pose") }.buttonStyle(.glass)
                    }
                    .font(.callout)
                }
                if let message {
                    Label(message, systemImage: "exclamationmark.triangle.fill").font(.callout).foregroundStyle(.orange)
                }
            }
            .onChange(of: reference.activePersonID) { message = nil }
            .onAppear { if reference.pose == nil, brush.part == nil { brush.part = .torso } }
        }
    }

    // MARK: Colours

    private func colors(_ reference: ReferenceImage) -> some View {
        FlowLayout(spacing: 6) {
            chip(nil, "Auto")
                .disabled(reference.pose == nil)
                .help(reference.pose == nil ? "Auto needs a figure. Add one in the Pose tab, or pick the parts yourself."
                      : "The color comes from the part of the figure you paint along. Pick a part when it guesses wrong.")
            ForEach(PaintPart.allCases) { part in
                chip(part, part.name.prefix(1).uppercased() + part.name.dropFirst())
                    .help(part.isLimb ? "The person's own \(part.name), not the viewer's" : part.name.capitalized)
            }
        }
        .disabled(brush.mode == .erase)
        .opacity(brush.mode == .erase ? 0.45 : 1)
    }

    private func chip(_ part: PaintPart?, _ title: String) -> some View {
        let isOn = brush.part == part
        return Button { brush.part = part } label: {
            HStack(spacing: 5) {
                if let part {
                    Circle().fill(Color(cgColor: PosePainter.color(part))).frame(width: 12, height: 12)
                        .overlay { Circle().strokeBorder(.primary.opacity(0.25), lineWidth: 0.5) }
                } else {
                    Image(systemName: "wand.and.stars").font(.caption)
                }
                Text(title).font(.callout.weight(isOn ? .semibold : .regular))
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(isOn ? AnyShapeStyle(Color.accentColor.opacity(0.25)) : AnyShapeStyle(.quaternary.opacity(0.5)), in: .capsule)
            .overlay { if isOn { Capsule().strokeBorder(Color.accentColor, lineWidth: 1.5) } }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    // MARK: Tools

    private func tools(_ reference: ReferenceImage, _ painting: PosePainting) -> some View {
        FlowLayout(spacing: 8) {
            Picker("Mode", selection: $brush.mode) {
                ForEach(PaintBrush.Mode.allCases) { Label($0.rawValue, systemImage: $0.symbol).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            .help("Brush: draw along a part. Outline & Fill: draw around an area. Erase: take paint away.")
            HStack(spacing: 6) {
                Image(systemName: "circle.fill").font(.system(size: 6))
                Slider(value: $brush.size, in: 0.3...3).frame(width: 110)
                Image(systemName: "circle.fill").font(.system(size: 14))
            }
            .foregroundStyle(.secondary)
            .frame(height: 28)
            .help("Brush size. Each part starts with a width that fits it.")
            .accessibilityLabel("Brush size")
            Button("Start from Figure", systemImage: "figure.stand") {
                guard let pose = reference.pose else { return }
                edit(reference) { $0.base = nil; $0.strokes = PosePainter.strokes(from: pose, perspective: reference.perspective, aspect: reference.aspectRatio) }
            }
            .disabled(reference.pose == nil)
            .help("Replaces the painting with a rough one from the stick figure. Then fix what's wrong.")
            Button { fill(reference) } label: {
                if isFilling { ProgressView().controlSize(.small) } else { Label("Fill Body", systemImage: "person.fill") }
            }
            .disabled(reference.pose == nil || isFilling)
            .help("Replaces the painting with the person's outline from the photo, each part in its color. Made on this Mac.")
            hiddenMenu(reference, painting)
            Button("Swap Left and Right", systemImage: "arrow.left.arrow.right") {
                brush.remember(reference)
                controller.changePainting(referenceID, of: reference.activePersonID) { $0.swapSides() }
            }
            .disabled(painting.isEmpty)
            Button("Undo", systemImage: "arrow.uturn.backward") {
                if let index { brush.undoLast(&controller.references[index]) }
            }
            .keyboardShortcut("z", modifiers: .command)
            .disabled(brush.undo.isEmpty)
            Button("Clear") { edit(reference) { $0.base = nil; $0.strokes = [] } }
                .disabled(painting.isEmpty)
                .help("Removes the painting. The stick figure is sent again.")
            Toggle("Send Painting", isOn: Binding(
                get: { painting.isOn }, set: { on in controller.changePainting(referenceID, of: reference.activePersonID) { $0.isOn = on } }))
                .toggleStyle(.checkbox)
                .frame(height: 28)
                .disabled(painting.isEmpty)
                .help("Off: the painting is kept, but the stick figure is sent")
        }
        .buttonStyle(.glass)
    }

    private func hiddenMenu(_ reference: ReferenceImage, _ painting: PosePainting) -> some View {
        Menu {
            ForEach(PaintPart.allCases.filter(\.isLimb)) { part in
                let current = painting.hidden[part.rawValue]
                Menu(part.name.prefix(1).uppercased() + part.name.dropFirst() + (current.map { ": \($0.rawValue)" } ?? "")) {
                    Toggle("Not Stated", isOn: Binding(get: { current == nil }, set: { _ in edit(reference) { $0.hidden[part.rawValue] = nil } }))
                    ForEach(HiddenReason.allCases) { reason in
                        Toggle(reason.rawValue, isOn: Binding(get: { current == reason }, set: { _ in edit(reference) { $0.hidden[part.rawValue] = reason } }))
                    }
                }
            }
        } label: {
            Label(painting.hidden.isEmpty ? "Hidden Parts" : "Hidden Parts (\(painting.hidden.count))", systemImage: "eye.slash")
        }
        .menuStyle(.button)
        .fixedSize()
        .help("Say why a part, or the rest of it, isn't painted: behind the body, covered or out of frame")
    }

    private func edit(_ reference: ReferenceImage, _ change: @escaping (inout PosePainting) -> Void) {
        brush.remember(reference)
        message = nil
        controller.changePainting(referenceID, of: reference.activePersonID) { $0.paint(change) }
    }

    private func fill(_ reference: ReferenceImage) {
        isFilling = true
        message = nil
        Task {
            defer { isFilling = false }
            // The step to go back to is the painting as it was just before the outline arrives.
            let before = controller.references.first { $0.id == referenceID } ?? reference
            if await controller.fillBody(referenceID) { brush.remember(before) }
            else { message = "No outline of this person was found in the photo. Try Start from Figure, or paint it yourself." }
        }
    }

    // MARK: Read Pose

    private func reading(_ reference: ReferenceImage, _ painting: PosePainting) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Button { read() } label: {
                if isReading { ProgressView().controlSize(.small) } else { Label("Read Pose", systemImage: "text.viewfinder") }
            }
            .buttonStyle(.glass)
            .disabled(isReading)
            .help("Shows how the AI reads the painting, so you can correct it. One small AI call; only the painting is sent.")
            if painting.reading != nil {
                VStack(alignment: .leading, spacing: 4) {
                    TextField("The pose in words", text: Binding(
                        get: { painting.reading ?? "" },
                        set: { text in
                            controller.changePainting(referenceID, of: reference.activePersonID) { $0.reading = text.isEmpty ? nil : text }
                        }
                    ), axis: .vertical)
                    .labelsHidden()
                    .textFieldStyle(.roundedBorder)
                    .lineLimit(2...4)
                    if painting.isReadingOld {
                        HStack(spacing: 8) {
                            Text("The painting has changed since, so this text isn't sent.").foregroundStyle(.secondary)
                            Button("Use It Anyway") {
                                controller.changePainting(referenceID, of: reference.activePersonID) { $0.isReadingOld = false }
                            }
                            .buttonStyle(.link)
                        }
                        .font(.caption)
                    } else {
                        Text("Sent with the painting. Correct it if something is wrong.").font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private func read() {
        isReading = true
        message = nil
        Task {
            defer { isReading = false }
            do { try await controller.readPose(referenceID, settings: settings) } catch {
                let p = PresentedError(error)
                message = [p.title, p.suggestion].compactMap { $0 }.joined(separator: ". ")
            }
        }
    }
}
