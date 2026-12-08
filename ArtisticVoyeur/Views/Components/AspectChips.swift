import SwiftUI

/// The "what to capture" chips used when making a mod from a prompt or from images: the built-in aspects
/// plus the user's own (saved, removable with a right-click), and a + chip to add one.
struct AspectChips: View {
    @Binding var selection: Set<String>
    @AppStorage("customAspects") private var stored = ""
    @State private var isAdding = false
    @State private var newName = ""
    @FocusState private var fieldFocused: Bool

    /// The user's own aspects, in the order they were added.
    static func custom(from stored: String) -> [String] {
        let builtIn = Set(PromptBuilder.capturableAspects.map { $0.lowercased() })
        // Own aspects that are now built in (e.g. "pose") are shown once, as the built-in one.
        return stored.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !builtIn.contains($0.lowercased()) }
    }

    /// Built-in and custom aspects, in display order, limited to the selected ones.
    static func ordered(_ selection: Set<String>) -> [String] {
        let custom = custom(from: UserDefaults.standard.string(forKey: "customAspects") ?? "")
        return (PromptBuilder.capturableAspects + custom).filter { selection.contains($0) }
    }

    private var custom: [String] { Self.custom(from: stored) }

    var body: some View {
        FlowLayout(spacing: 6) {
            ForEach(PromptBuilder.capturableAspects, id: \.self) { chip($0, isCustom: false) }
            ForEach(custom, id: \.self) { chip($0, isCustom: true) }
            if isAdding {
                TextField("New aspect", text: $newName, prompt: Text("e.g. Skin texture"))
                    .textFieldStyle(.plain)
                    .font(.callout.weight(.medium))
                    .focused($fieldFocused)
                    .frame(width: 150)
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .glassEffect(.regular, in: .capsule)
                    .onSubmit(add)
                    .onExitCommand { isAdding = false; newName = "" }
                    .onChange(of: fieldFocused) { _, focused in if !focused { add() } }
            } else {
                Button {
                    isAdding = true
                    fieldFocused = true
                } label: {
                    Label("Add", systemImage: "plus")
                        .labelStyle(.iconOnly)
                        .font(.callout.weight(.semibold))
                        .frame(minWidth: 16)
                        .padding(.horizontal, 10).padding(.vertical, 5)
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: .capsule)
                .help("Add your own aspect to capture")
                .accessibilityLabel("Add your own aspect")
            }
        }
    }

    private func chip(_ aspect: String, isCustom: Bool) -> some View {
        let isOn = selection.contains(aspect)
        return Button {
            if isOn { selection.remove(aspect) } else { selection.insert(aspect) }
        } label: {
            Label(aspect, systemImage: isOn ? "checkmark.circle.fill" : "circle")
                .font(.callout.weight(.medium))
                .foregroundStyle(isOn ? Color.white : Color.primary)
                .padding(.horizontal, 10).padding(.vertical, 5)
        }
        .buttonStyle(.plain)
        .glassEffect(isOn ? .regular.tint(.accentColor).interactive() : .regular.interactive(), in: .capsule)
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .contextMenu {
            if isCustom {
                Button("Remove “\(aspect)”", role: .destructive) { remove(aspect) }
            }
        }
    }

    private func add() {
        let name = newName.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "\n", with: " ")
        isAdding = false
        newName = ""
        guard !name.isEmpty else { return }
        let all = PromptBuilder.capturableAspects + custom
        if let existing = all.first(where: { $0.caseInsensitiveCompare(name) == .orderedSame }) {
            selection.insert(existing)
            return
        }
        stored = (custom + [name]).joined(separator: "\n")
        selection.insert(name)
    }

    private func remove(_ aspect: String) {
        stored = custom.filter { $0 != aspect }.joined(separator: "\n")
        selection.remove(aspect)
    }
}
