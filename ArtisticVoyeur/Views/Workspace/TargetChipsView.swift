import SwiftUI

/// Target generators as toggleable glass chips.
struct TargetChipsView: View {
    /// Video generators (Video tab) instead of image generators (Analysis tab).
    var video = false
    @Environment(TargetStore.self) private var store
    @Environment(SettingsStore.self) private var settings

    var body: some View {
        @Bindable var store = store
        @Bindable var settings = settings

        VStack(alignment: .leading, spacing: 10) {
            GlassEffectContainer(spacing: 8) {
                FlowLayout(spacing: 8) {
                    ForEach(store.targets(video: video)) { target in
                        if let i = store.index(of: target.id) {
                            TargetChip(target: $store.targets[i])
                        }
                    }
                }
            }

            HStack(spacing: 14) {
                Button("Select All") { store.setAll(enabled: true, video: video) }
                Button("Select None") { store.setAll(enabled: false, video: video) }
                SettingsLink { Text("Edit Targets…") }

                Spacer(minLength: 12)

                Toggle(isOn: $settings.tasteful) {
                    Label("Tasteful", systemImage: "theatermask.and.paintbrush")
                }
                .toggleStyle(.switch)
                .controlSize(.mini)
                .fixedSize()
                .help("Describe everything in full detail, but word any nudity as implied, covered or tastefully obscured.")
            }
            .buttonStyle(.link)
            .font(.callout)
        }
    }
}

private struct TargetChip: View {
    @Binding var target: GeneratorTarget

    var body: some View {
        Button {
            withAnimation(.snappy(duration: 0.2)) { target.isEnabled.toggle() }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: target.isEnabled ? "checkmark.circle.fill" : "circle")
                    .contentTransition(.symbolEffect(.replace))
                Text(target.name)
            }
            .font(.body.weight(.medium))
            .foregroundStyle(target.isEnabled ? Color.white : Color.primary)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .glassEffect(
            target.isEnabled ? .regular.tint(.accentColor).interactive() : .regular.interactive(),
            in: .capsule
        )
        .accessibilityAddTraits(target.isEnabled ? .isSelected : [])
        .help(target.isEnabled ? "Don't write a prompt for \(target.name)" : "Write a prompt for \(target.name)")
    }
}
