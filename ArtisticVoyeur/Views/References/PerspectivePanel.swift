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
                    Label("Perspective", systemImage: "cube.transparent").font(.headline)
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
                if let message {
                    Text(message).font(.caption).foregroundStyle(.secondary)
                }

                row("Camera", PosePerspective.cameraAngles, perspective.cameraAngle) { controller.references[index].perspective.cameraAngle = $0 }
                row("Body", PosePerspective.orientations, perspective.orientation) { controller.references[index].perspective.orientation = $0 }
                row("Lean", PosePerspective.leans, perspective.lean) { controller.references[index].perspective.lean = $0 }
                row("Framing", PosePerspective.framings, perspective.framing) { controller.references[index].perspective.framing = $0 }

                VStack(alignment: .leading, spacing: 6) {
                    Text("Arms & legs").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                    Text("Click a limb on the stick figure, or here, to cycle Neutral → Toward camera → Away.")
                        .font(.caption).foregroundStyle(.tertiary)
                    HStack(spacing: 6) {
                        ForEach(PosePerspective.limbs, id: \.self) { limb in
                            let depth = perspective.limbDepth[limb] ?? .neutral
                            Button {
                                controller.references[index].perspective.limbDepth[limb] = depth.next
                            } label: {
                                VStack(spacing: 2) {
                                    Text(PosePerspective.limbName(limb)).font(.caption.weight(.medium))
                                    Text(depth.label).font(.caption2).foregroundStyle(depth == .neutral ? Color.secondary : depth.color)
                                }
                                .padding(.horizontal, 8).padding(.vertical, 5)
                                .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.plain)
                            .glassEffect(depth == .neutral ? .regular.interactive() : .regular.tint(depth.color.opacity(0.3)).interactive(),
                                         in: .rect(cornerRadius: 10))
                        }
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

/// Depth markers on the stick figure.
struct LimbDepthMarkers: View {
    let pose: PoseData
    let perspective: PosePerspective

    var body: some View {
        GeometryReader { proxy in
            ForEach(PosePerspective.limbs, id: \.self) { limb in
                if let depth = perspective.limbDepth[limb], depth != .neutral,
                   let mid = ReferenceVision.limbMidpoint(limb, pose: pose) {
                    Image(systemName: depth.symbol)
                        .font(.title3)
                        .foregroundStyle(.white, depth.color)
                        .shadow(radius: 2)
                        .position(x: mid.x * proxy.size.width, y: mid.y * proxy.size.height)
                }
            }
        }
        .allowsHitTesting(false)
    }
}
