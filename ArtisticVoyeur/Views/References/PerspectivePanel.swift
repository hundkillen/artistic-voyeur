import SwiftUI

/// "Perspective": camera angle, body orientation, lean, framing and limb depth for a pose reference.
/// Everything is optional ("Auto" = not stated); "Auto (3D)" pre-fills it on-device.
struct PerspectivePanel: View {
    let referenceID: UUID
    @Environment(AnalysisController.self) private var controller
    @State private var isEstimating = false
    @State private var message: String?

    private var index: Int? { controller.references.firstIndex { $0.id == referenceID } }

    var body: some View {
        if let index {
            let perspective = controller.references[index].perspective
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Label(controller.references[index].hasSeveralPeople
                          ? "Perspective: Person \(ReferenceImage.letter(controller.references[index].activeIndex))" : "Perspective", systemImage: "cube.transparent").font(.headline)
                    Spacer()
                    if isEstimating { ProgressView().controlSize(.small) }
                    Button {
                        Task {
                            isEstimating = true
                            let ok = await controller.autoPerspective(for: referenceID)
                            isEstimating = false
                            message = ok ? "Filled in from the 3D pose. Change anything that's off."
                                         : "Couldn't estimate depth. Set it manually."
                        }
                    } label: {
                        Label("Auto (3D)", systemImage: "wand.and.sparkles")
                    }
                    .buttonStyle(.glass)
                    .disabled(isEstimating)
                    .help("Estimate depth with Apple's 3D body pose, on your Mac")
                    Button("Reset") { controller.references[index].perspective = PosePerspective(); message = nil }
                        .buttonStyle(.glass)
                        .disabled(perspective.isEmpty)
                }
                if controller.references[index].hasSeveralPeople {
                    Text("Camera and framing are the same for everyone. The rest is only for this person.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                if let message {
                    Text(message).font(.caption).foregroundStyle(.secondary)
                }

                row("Camera", PosePerspective.cameraAngles, perspective.cameraAngle) { controller.references[index].perspective.cameraAngle = $0 }
                row("Body", PosePerspective.orientations, perspective.orientation) { controller.references[index].perspective.orientation = $0 }
                row("Lean", PosePerspective.leans, perspective.lean) { controller.references[index].perspective.lean = $0 }
                row("Framing", PosePerspective.framings, perspective.framing) { controller.references[index].perspective.framing = $0 }

                VStack(alignment: .leading, spacing: 6) {
                    Text("Toward or away").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                    Text("Click a line on the stick figure, or a part here, to cycle Neutral → Toward camera → Away. The head is set in the Face tab.")
                        .font(.caption).foregroundStyle(.tertiary)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 6) {
                        ForEach(PosePerspective.bodyParts, id: \.self) { partChip($0, perspective, index: index) }
                    }
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 4), spacing: 6) {
                        ForEach(PosePerspective.limbParts, id: \.self) { partChip($0, perspective, index: index) }
                    }
                }

                if !perspective.isEmpty {
                    let low = controller.references[index].pose.map {
                        ReferenceVision.posture($0.joints, aspect: controller.references[index].aspectRatio).headBelowHips
                    } ?? false
                    if low, perspective.lean == "Upright" {
                        Label("The figure is bent forward, so “Upright” isn't sent.", systemImage: "info.circle")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Text(perspective.sentence(headBelowHips: low))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                        .padding(8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 8))
                }
            }
        }
    }

    private func partChip(_ part: String, _ perspective: PosePerspective, index: Int) -> some View {
        let depth = perspective.limbDepth[part] ?? .neutral
        return Button {
            controller.references[index].perspective.limbDepth[part] = depth.next
        } label: {
            VStack(spacing: 2) {
                Text(PosePerspective.partName(part)).font(.caption.weight(.medium))
                Text(PosePerspective.label(depth, for: part)).font(.caption2)
                    .foregroundStyle(depth == .neutral ? Color.secondary : depth.color)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .padding(.horizontal, 6).padding(.vertical, 5)
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
        .glassEffect(depth == .neutral ? .regular.interactive() : .regular.tint(depth.color.opacity(0.3)).interactive(),
                     in: .rect(cornerRadius: 10))
    }

    private func row(_ title: String, _ options: [String], _ selected: String?, set: @escaping (String?) -> Void) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary).frame(width: 64, alignment: .leading)
            FlowLayout(spacing: 5) {
                chip("Auto", isOn: selected == nil) { set(nil) }
                ForEach(options, id: \.self) { option in
                    chip(option, isOn: selected == option) { set(option) }
                }
            }
        }
    }

    private func chip(_ title: String, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.caption.weight(.medium))
                .foregroundStyle(isOn ? Color.white : Color.primary)
                .padding(.horizontal, 8).padding(.vertical, 4)
                .background(isOn ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.quaternary), in: .capsule)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

extension LimbDepth {
    var color: Color {
        switch self {
        case .neutral: .secondary
        case .toward: .green
        case .away: .orange
        }
    }

    var symbol: String {
        switch self {
        case .neutral: "circle"
        case .toward: "arrow.down.forward.circle.fill"
        case .away: "arrow.up.backward.circle.fill"
        }
    }
}

/// Markers on the parts that go toward or away from the camera, and the line under the pointer lit up.
struct LimbDepthMarkers: View {
    let pose: PoseData
    let perspective: PosePerspective
    var highlighted: String? = nil

    var body: some View {
        GeometryReader { proxy in
            Canvas { context, size in
                func line(_ from: String, _ to: String) -> Path? {
                    guard let p = pose.joints[from], let q = pose.joints[to] else { return nil }
                    var path = Path()
                    path.move(to: CGPoint(x: p.x * size.width, y: p.y * size.height))
                    path.addLine(to: CGPoint(x: q.x * size.width, y: q.y * size.height))
                    return path
                }
                // The figure has no line between the hips: show where to click.
                if let hips = line("leftHip", "rightHip") {
                    context.stroke(hips, with: .color(.white.opacity(0.8)), style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [3, 5]))
                }
                for item in ReferenceVision.partLines where item.part == highlighted {
                    guard let path = line(item.from, item.to) else { continue }
                    context.stroke(path, with: .color(.accentColor.opacity(0.45)), style: StrokeStyle(lineWidth: 14, lineCap: .round))
                    context.stroke(path, with: .color(.white), style: StrokeStyle(lineWidth: 4, lineCap: .round))
                }
            }
            ForEach(PosePerspective.parts, id: \.self) { part in
                if let depth = perspective.limbDepth[part], depth != .neutral,
                   let at = ReferenceVision.markerPoint(part, depth: depth, pose: pose) {
                    // Shoulders and hips mark the side that's nearer.
                    let shown = part == "shoulders" || part == "hips" ? LimbDepth.toward : depth
                    Image(systemName: shown.symbol)
                        .font(.title3)
                        .foregroundStyle(.white, shown.color)
                        .shadow(radius: 2)
                        .position(x: at.x * proxy.size.width, y: at.y * proxy.size.height)
                }
            }
        }
        .allowsHitTesting(false)
    }
}
