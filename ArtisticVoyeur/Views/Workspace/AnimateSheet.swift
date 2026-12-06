import SwiftUI

/// "Animate This": turns a card's still prompt into a video prompt (Veo, Kling, Grok Imagine…).
struct AnimateSheet: View {
    let cardID: PromptResult.ID
    @Environment(AnalysisController.self) private var controller
    @Environment(TargetStore.self) private var targets
    @Environment(SettingsStore.self) private var settings
    @Environment(\.dismiss) private var dismiss
    @AppStorage("animateTarget") private var targetName = "Veo (video)"
    @AppStorage("animateMotion") private var motion = Motion.natural.rawValue
    @AppStorage("animateCamera") private var camera = CameraMove.auto.rawValue
    @AppStorage("animateSeconds") private var seconds = 8
    @AppStorage("animateSound") private var sound = true

    enum Motion: String, CaseIterable, Identifiable {
        case still, natural, dynamic
        var id: String { rawValue }
        var title: String { rawValue.capitalized }
        var instruction: String {
            switch self {
            case .still: "almost a living photo: subtle movement only (breathing, hair or fabric in the air, light flicker)"
            case .natural: "natural, unhurried movement that fits the scene"
            case .dynamic: "energetic, clearly visible action and movement"
            }
        }
    }

    enum CameraMove: String, CaseIterable, Identifiable {
        case auto, locked, pushIn, pullOut, orbit, pan, tracking, handheld, crane
        var id: String { rawValue }
        var title: String {
            switch self {
            case .auto: "Let the AI choose"
            case .locked: "Locked off (static)"
            case .pushIn: "Slow push in"
            case .pullOut: "Slow pull out"
            case .orbit: "Orbit around subject"
            case .pan: "Slow pan"
            case .tracking: "Tracking shot"
            case .handheld: "Handheld"
            case .crane: "Crane up"
            }
        }
        var instruction: String {
            self == .auto ? "choose one simple camera move that suits the shot" : title.lowercased()
        }
    }

    private var videoTargets: [GeneratorTarget] { targets.videoTargets }
    private var target: GeneratorTarget? { videoTargets.first { $0.name == targetName } ?? videoTargets.first }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Animate This").font(.title2.weight(.semibold))
                Text("Writes a video prompt from this one and adds it as a card. The still prompt stays as it is.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            if videoTargets.isEmpty {
                ContentUnavailableView("No video targets", systemImage: "film",
                                       description: Text("Add one in Settings → Targets and turn on “Video generator”."))
            } else {
                Form {
                    Picker("Video generator", selection: Binding(get: { target?.name ?? "" }, set: { targetName = $0 })) {
                        ForEach(videoTargets) { Text($0.name).tag($0.name) }
                    }
                    Picker("Motion", selection: $motion) {
                        ForEach(Motion.allCases) { Text($0.title).tag($0.rawValue) }
                    }
                    .pickerStyle(.segmented)
                    Picker("Camera", selection: $camera) {
                        ForEach(CameraMove.allCases) { Text($0.title).tag($0.rawValue) }
                    }
                    Picker("Length", selection: $seconds) {
                        ForEach([5, 8, 10, 15], id: \.self) { Text("\($0) s").tag($0) }
                    }
                    .pickerStyle(.segmented)
                    Toggle("Describe sound", isOn: $sound)
                }
                .formStyle(.grouped)
                .scrollDisabled(true)
                .frame(height: 250)
            }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button {
                    guard let target else { return }
                    let m = (Motion(rawValue: motion) ?? .natural).instruction
                    let c = (CameraMove(rawValue: camera) ?? .auto).instruction
                    controller.animate(cardID, target: target, motion: m, camera: c, seconds: seconds, sound: sound, settings: settings)
                    dismiss()
                } label: {
                    Label("Animate", systemImage: "film")
                }
                .buttonStyle(.glassProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(target == nil || controller.isBusy)
            }
        }
        .padding(24)
        .frame(width: 520)
    }
}
