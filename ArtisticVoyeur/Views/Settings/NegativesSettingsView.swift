import SwiftUI

/// The negative-prompt library: presets you can add to any card, and which ones are added automatically.
struct NegativesSettingsView: View {
    @State private var store = NegativeStore.shared

    var body: some View {
        Form {
            Section {
                ForEach($store.presets) { $preset in
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            TextField("Name", text: $preset.name)
                                .textFieldStyle(.roundedBorder)
                                .font(.headline)
                                .frame(maxWidth: 240)
                            Spacer()
                            Toggle("Add automatically", isOn: $preset.autoAdd)
                                .toggleStyle(.switch)
                                .controlSize(.small)
                            Button(role: .destructive) {
                                withAnimation { store.delete(preset.id) }
                            } label: {
                                Image(systemName: "trash")
                            }
                            .buttonStyle(.borderless)
                            .help("Delete preset")
                        }
                        TextField("Terms, separated by commas", text: $preset.terms, axis: .vertical)
                            .lineLimit(2...6)
                            .font(.callout)
                    }
                    .padding(.vertical, 4)
                }
            } header: {
                Text("Negative prompt library")
            } footer: {
                Text("“Add automatically” presets are merged into every negative prompt the AI writes (for targets with a negative prompt, like Stable Diffusion), without duplicates. Add any preset by hand from the menu next to a card's negative prompt.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Section {
                HStack {
                    Button("Add Preset") { withAnimation { _ = store.add() } }
                    Button("Restore Starter Presets") { store.restoreStarters() }
                }
            }
        }
        .formStyle(.grouped)
    }
}
