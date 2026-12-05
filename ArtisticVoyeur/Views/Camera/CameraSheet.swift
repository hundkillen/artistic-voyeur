import SwiftUI

/// "Change Camera": drag the camera around and above the subject (or pick a preset like Ant POV),
/// choose distance and lens, then rewrite the prompts from that viewpoint.
struct CameraSheet: View {
    /// nil = all prompts.
    var cardID: PromptResult.ID?
    @Environment(AnalysisController.self) private var controller
    @Environment(TargetStore.self) private var targets
    @Environment(SettingsStore.self) private var settings
    @Environment(ModStore.self) private var mods
    @Environment(\.dismiss) private var dismiss
    @AppStorage("lastCameraSetup") private var savedSetup: Data = Data()
    @State private var camera = CameraSetup()

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Label("Change camera", systemImage: "camera.viewfinder").font(.title2.weight(.semibold))
                Text("Pick a preset or drag the camera. The AI re-describes the scene from that viewpoint.")
                    .foregroundStyle(.secondary)
            }

            // Presets
            FlowLayout(spacing: 6) {
                ForEach(CameraSetup.presets, id: \.name) { preset in
                    let isOn = camera.presetName == preset.setup.presetName
                    Button {
                        withAnimation(.snappy) { camera = preset.setup }
                    } label: {
                        Label(preset.name, systemImage: preset.symbol)
                            .font(.callout.weight(.medium))
                            .foregroundStyle(isOn ? Color.white : Color.primary)
                            .padding(.horizontal, 10).padding(.vertical, 5)
                    }
                    .buttonStyle(.plain)
                    .glassEffect(isOn ? .regular.tint(.accentColor).interactive() : .regular.interactive(), in: .capsule)
                }
            }

            // Dials
            HStack(alignment: .top, spacing: 24) {
                VStack(spacing: 6) {
                    OrbitDial(azimuth: Binding(get: { camera.azimuth }, set: { camera.azimuth = $0; camera.presetName = nil }))
                        .frame(width: 190, height: 190)
                    Text("Around the subject (seen from above)").font(.caption).foregroundStyle(.secondary)
                }
                VStack(spacing: 6) {
                    ElevationArc(elevation: Binding(get: { camera.elevation }, set: { camera.elevation = $0; camera.presetName = nil }))
                        .frame(width: 190, height: 190)
                    Text("Height (seen from the side)").font(.caption).foregroundStyle(.secondary)
                }
                VStack(alignment: .leading, spacing: 12) {
                    picker("Distance", CameraSetup.Distance.allCases, camera.distance, \.title) { camera.distance = $0; camera.presetName = nil }
                    picker("Lens", CameraSetup.Lens.allCases, camera.lens, \.title) { camera.lens = $0; camera.presetName = nil }
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Tilt (Dutch angle): \(Int(camera.roll))°").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                        Slider(value: Binding(get: { camera.roll }, set: { camera.roll = $0.rounded(); camera.presetName = nil }), in: -45...45)
                    }
                }
                .frame(maxWidth: .infinity)
            }

            // Live description
            Label(camera.description, systemImage: "text.quote")
                .font(.callout)
                .foregroundStyle(.secondary)
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 12))
                .textSelection(.enabled)

            HStack {
                Button("Reset") { withAnimation(.snappy) { camera = CameraSetup() } }
                Button("Save as Mod") {
                    let mod = QuickMod(
                        name: mods.uniqueName(camera.shortLabel),
                        icon: "camera.viewfinder", colorName: "teal",
                        rules: "Re-describe the scene from this camera position, updating perspective, foreshortening, what is visible and the background accordingly, and replacing any old camera, angle, framing and lens words: \(camera.description) Keep the subject, appearance, pose, clothing, setting, lighting and style.",
                        summary: "Camera: " + camera.shortLabel
                    )
                    mods.add(mod, toTab: mods.selectedTabID)
                    controller.showToast(.init(message: "Camera saved as mod “\(mod.name)”", entryID: nil))
                }
                .help("Save this camera as a reusable mod (stackable)")
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button {
                    savedSetup = (try? JSONEncoder().encode(camera)) ?? Data()
                    controller.applyCamera(camera, to: cardID.map { [$0] }, targets: targets.targets, settings: settings)
                    dismiss()
                } label: {
                    Label(cardID == nil ? "Apply to All Prompts" : "Apply to This Prompt", systemImage: "camera.viewfinder")
                }
                .buttonStyle(.glassProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(controller.results.isEmpty)
            }
            .buttonStyle(.glass)
        }
        .padding(24)
        .frame(width: 760)
        .onAppear {
            if let last = try? JSONDecoder().decode(CameraSetup.self, from: savedSetup) { camera = last }
        }
    }

    private func picker<T: Hashable>(_ title: String, _ options: [T], _ selected: T, _ label: KeyPath<T, String>, set: @escaping (T) -> Void) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
            FlowLayout(spacing: 4) {
                ForEach(options, id: \.self) { option in
                    let isOn = option == selected
                    Button { withAnimation(.snappy) { set(option) } } label: {
                        Text(option[keyPath: label])
                            .font(.caption.weight(.medium))
                            .foregroundStyle(isOn ? Color.white : Color.primary)
                            .padding(.horizontal, 8).padding(.vertical, 4)
                            .background(isOn ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.quaternary), in: .capsule)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

/// Top view: the subject in the middle, drag the camera around it. Front is at the bottom.
private struct OrbitDial: View {
    @Binding var azimuth: Double

    var body: some View {
        GeometryReader { proxy in
            let size = min(proxy.size.width, proxy.size.height)
            let c = CGPoint(x: proxy.size.width / 2, y: proxy.size.height / 2)
            let r = size / 2 - 30
            let a = azimuth * .pi / 180
            let cam = CGPoint(x: c.x + r * sin(a), y: c.y + r * cos(a))
            ZStack {
                Circle().strokeBorder(.secondary.opacity(0.35), style: StrokeStyle(lineWidth: 1.5, dash: [4, 4]))
                    .frame(width: r * 2, height: r * 2).position(c)
                Text("Front").font(.caption2).foregroundStyle(.tertiary).position(x: c.x, y: c.y + r + 24)
                Text("Back").font(.caption2).foregroundStyle(.tertiary).position(x: c.x, y: c.y - r - 24)
                Text("Left").font(.caption2).foregroundStyle(.tertiary).position(x: c.x - r - 22, y: c.y)
                Text("Right").font(.caption2).foregroundStyle(.tertiary).position(x: c.x + r + 22, y: c.y)
                Image(systemName: "figure.stand").font(.system(size: 34)).foregroundStyle(.secondary).position(c)
                Path { p in p.move(to: cam); p.addLine(to: c) }
                    .stroke(Color.accentColor.opacity(0.5), style: StrokeStyle(lineWidth: 1.5, dash: [3, 3]))
                Image(systemName: "camera.fill")
                    .foregroundStyle(.white)
                    .frame(width: 30, height: 30)
                    .background(Color.accentColor, in: .circle)
                    .position(cam)
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { value in
                let dx = value.location.x - c.x, dy = value.location.y - c.y
                var deg = atan2(dx, dy) * 180 / .pi
                for snap in [0.0, 45, 90, 135, 180, -45, -90, -135, -180] where abs(deg - snap) < 6 { deg = snap }
                azimuth = deg
            })
        }
        .accessibilityElement()
        .accessibilityLabel("Camera position around the subject")
        .accessibilityValue("\(Int(azimuth)) degrees")
        .accessibilityAdjustableAction { direction in
            azimuth += direction == .increment ? 15 : -15
        }
    }
}

/// Side view: drag the camera from below the ground (looking up) to straight overhead.
private struct ElevationArc: View {
    @Binding var elevation: Double

    var body: some View {
        GeometryReader { proxy in
            let c = CGPoint(x: proxy.size.width * 0.32, y: proxy.size.height / 2)
            let r = min(proxy.size.width * 0.6, proxy.size.height / 2 - 26)
            let e = elevation * .pi / 180
            let cam = CGPoint(x: c.x + r * cos(e), y: c.y - r * sin(e))
            ZStack {
                Path { p in
                    p.addArc(center: c, radius: r, startAngle: .degrees(90), endAngle: .degrees(-90), clockwise: true)
                }
                .stroke(.secondary.opacity(0.35), style: StrokeStyle(lineWidth: 1.5, dash: [4, 4]))
                Path { p in p.move(to: CGPoint(x: c.x - 30, y: c.y + 18)); p.addLine(to: CGPoint(x: c.x + r + 10, y: c.y + 18)) }
                    .stroke(.secondary.opacity(0.4), lineWidth: 1)
                Text("Ground").font(.caption2).foregroundStyle(.tertiary).position(x: c.x - 4, y: c.y + 28)
                Text("Above").font(.caption2).foregroundStyle(.tertiary).position(x: c.x, y: c.y - r - 20)
                Text("Below").font(.caption2).foregroundStyle(.tertiary).position(x: c.x, y: c.y + r + 20)
                Image(systemName: "figure.stand").font(.system(size: 30)).foregroundStyle(.secondary).position(c)
                Path { p in p.move(to: cam); p.addLine(to: c) }
                    .stroke(Color.accentColor.opacity(0.5), style: StrokeStyle(lineWidth: 1.5, dash: [3, 3]))
                Image(systemName: "camera.fill")
                    .foregroundStyle(.white)
                    .frame(width: 30, height: 30)
                    .background(Color.accentColor, in: .circle)
                    .position(cam)
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { value in
                let dx = max(value.location.x - c.x, 0.001), dy = c.y - value.location.y
                var deg = atan2(dy, dx) * 180 / .pi
                for snap in [0.0, 30, 60, 90, -30, -60, -90] where abs(deg - snap) < 5 { deg = snap }
                elevation = min(max(deg, -90), 90)
            })
        }
        .accessibilityElement()
        .accessibilityLabel("Camera height")
        .accessibilityValue("\(Int(elevation)) degrees")
        .accessibilityAdjustableAction { direction in
            elevation = min(max(elevation + (direction == .increment ? 10 : -10), -90), 90)
        }
    }
}
