import SwiftUI

/// Glass chips for every mod. One click rewrites all prompts with that mod.
struct QuickModsBar: View {
    @Environment(AnalysisController.self) private var controller
    @Environment(ModStore.self) private var mods
    @Environment(TargetStore.self) private var targets
    @Environment(SettingsStore.self) private var settings
    @Environment(\.openSettings) private var openSettings
    @AppStorage(SettingsTab.storageKey) private var settingsTab: SettingsTab = .providers
    @State private var showingDraft = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Label("Quick Mods", systemImage: "wand.and.stars")
                    .font(.headline)
                Text(statusText)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer()
                if controller.applyingMod != nil {
                    Button("Stop") { controller.cancelAnalysis() }
                        .buttonStyle(.glass)
                        .controlSize(.small)
                }
            }

            GlassEffectContainer(spacing: 8) {
                FlowLayout(spacing: 8) {
                    ForEach(mods.mods) { mod in
                        ModChip(mod: mod) {
                            controller.apply(mod, targets: targets.targets, settings: settings)
                        } onEdit: {
                            edit(mod.id)
                        }
                        .disabled(controller.isBusy)
                    }

                    Button {
                        showingDraft = true
                    } label: {
                        Label("Help me make a mod", systemImage: "sparkles")
                            .font(.body.weight(.medium))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                    }
                    .buttonStyle(.plain)
                    .glassEffect(.regular.interactive(), in: .capsule)

                    Button {
                        edit(nil)
                    } label: {
                        Label("Manage Mods…", systemImage: "slider.horizontal.3")
                            .font(.body.weight(.medium))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                    }
                    .buttonStyle(.plain)
                    .glassEffect(.regular.interactive(), in: .capsule)
                }
            }
        }
        .padding(16)
        .background(.regularMaterial.opacity(0.6), in: .rect(cornerRadius: 22))
        .sheet(isPresented: $showingDraft) {
            ModDraftSheet()
        }
    }

    private var statusText: String {
        if let applying = controller.applyingMod {
            let who = controller.workingWith.map { " with \($0.displayName)" } ?? ""
            return "Applying \(applying.name)\(who)…"
        }
        return "Click a mod to rewrite every prompt. Use the wand on a card for just that one."
    }

    private func edit(_ id: QuickMod.ID?) {
        mods.pendingSelection = id
        settingsTab = .mods
        openSettings()
    }
}

/// One mod as a glass chip tinted with its color.
struct ModChip: View {
    let mod: QuickMod
    var action: () -> Void
    var onEdit: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                ModIcon(mod: mod)
                    .foregroundStyle(mod.color)
                Text(mod.name)
            }
            .font(.body.weight(.medium))
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.tint(mod.color.opacity(0.22)).interactive(), in: .capsule)
        .help(mod.summary.isEmpty ? "Apply \(mod.name) to every prompt" : mod.summary)
        .contextMenu {
            Button("Apply to All Prompts", action: action)
            Button("Edit Mod…", action: onEdit)
        }
    }
}
