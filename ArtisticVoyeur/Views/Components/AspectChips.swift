import SwiftUI

/// Which row an aspect chip sits in.
enum AspectGroup: String, CaseIterable, Identifiable {
    case technical, image, subject
    var id: String { rawValue }

    var title: String {
        switch self {
        case .technical: "Technical"
        case .image: "Image"
        case .subject: "Subject"
        }
    }

    var symbol: String {
        switch self {
        case .technical: "camera.aperture"
        case .image: "photo"
        case .subject: "figure.stand"
        }
    }

    static let builtIn: [String: AspectGroup] = [
        "Style/Medium": .technical, "Lighting": .technical, "Color grade": .technical, "Camera & lens": .technical,
        "Composition": .image, "Setting": .image, "Surroundings wear": .image, "Mood": .image,
        "Wardrobe": .subject, "Pose": .subject, "Action": .subject, "Body language": .subject, "Body type": .subject,
    ]

    /// A first guess for an aspect the user adds; they can move it with a right-click.
    static func guess(for aspect: String) -> AspectGroup {
        if let group = builtIn[aspect] { return group }
        let name = aspect.lowercased()
        let technical = ["camera", "lens", "grain", "blur", "haze", "focus", "sharp", "noise", "exposure", "film", "iso",
                         "aperture", "light", "color", "colour", "contrast", "medium", "render", "texture", "tone"]
        let image = ["mood", "aesthetic", "style", "vibe", "feel", "atmosphere", "setting", "background", "location",
                     "composition", "framing", "angle", "weather", "season", "time of day", "scene", "era"]
        if technical.contains(where: name.contains) { return .technical }
        if image.contains(where: name.contains) { return .image }
        return .subject
    }
}

/// The "what to capture" chips used when making a mod (and in the mod editor's "Changes only"): the built-in
/// aspects plus the user's own, in Technical, Image and Subject rows. Each row has a + chip; the user's own
/// chips can be moved to another row or removed with a right-click.
struct AspectChips: View {
    @Binding var selection: Set<String>
    @AppStorage("customAspects") private var stored = ""
    @AppStorage("customAspectGroups") private var storedGroups = ""
    @State private var addingTo: AspectGroup?
    @State private var newName = ""
    @FocusState private var fieldFocused: Bool

    /// The user's own aspects, in the order they were added.
    static func custom(from stored: String) -> [String] {
        let builtIn = Set(PromptBuilder.capturableAspects.map { $0.lowercased() })
        // Own aspects that are now built in (e.g. "pose") are shown once, as the built-in one.
        return stored.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !builtIn.contains($0.lowercased()) }
    }

    /// The rows the user moved their own aspects to ("name<TAB>group" lines).
    static func groups(from stored: String) -> [String: AspectGroup] {
        var result: [String: AspectGroup] = [:]
        for line in stored.components(separatedBy: "\n") {
            let parts = line.components(separatedBy: "\t")
            if parts.count == 2, let group = AspectGroup(rawValue: parts[1]) { result[parts[0]] = group }
        }
        return result
    }

    static func group(of aspect: String) -> AspectGroup {
        groups(from: UserDefaults.standard.string(forKey: "customAspectGroups") ?? "")[aspect] ?? AspectGroup.guess(for: aspect)
    }

    /// Built-in and custom aspects, in display order (row by row), limited to the selected ones.
    static func ordered(_ selection: Set<String>) -> [String] {
        let custom = custom(from: UserDefaults.standard.string(forKey: "customAspects") ?? "")
        let all = PromptBuilder.capturableAspects + custom
        let known = AspectGroup.allCases.flatMap { group in all.filter { Self.group(of: $0) == group } }
        // Aspects saved on a mod that are no longer chips are kept, last.
        return known.filter { selection.contains($0) } + selection.subtracting(known).sorted()
    }

    /// Adds one of the user's own aspects (e.g. a chip the AI suggested), guessing its row; returns its name.
    @discardableResult
    static func addCustom(_ raw: String) -> String {
        let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "\n", with: " ").replacingOccurrences(of: "\t", with: " ")
        let defaults = UserDefaults.standard
        let custom = custom(from: defaults.string(forKey: "customAspects") ?? "")
        if let existing = (PromptBuilder.capturableAspects + custom).first(where: { $0.caseInsensitiveCompare(name) == .orderedSame }) {
            return existing
        }
        defaults.set((custom + [name]).joined(separator: "\n"), forKey: "customAspects")
        return name
    }

    private var custom: [String] { Self.custom(from: stored) }
    private var groupOverrides: [String: AspectGroup] { Self.groups(from: storedGroups) }

    private func group(of aspect: String) -> AspectGroup {
        groupOverrides[aspect] ?? AspectGroup.guess(for: aspect)
    }

    var body: some View {
        Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 10, verticalSpacing: 8) {
            ForEach(AspectGroup.allCases) { group in
                GridRow {
                    Label(group.title, systemImage: group.symbol)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .gridColumnAlignment(.leading)
                    FlowLayout(spacing: 6) {
                        ForEach(PromptBuilder.capturableAspects.filter { self.group(of: $0) == group }, id: \.self) {
                            chip($0, isCustom: false)
                        }
                        ForEach(custom.filter { self.group(of: $0) == group }, id: \.self) { chip($0, isCustom: true) }
                        addChip(group)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func addChip(_ group: AspectGroup) -> some View {
        if addingTo == group {
            TextField("New aspect", text: $newName, prompt: Text(placeholder(group)))
                .textFieldStyle(.plain)
                .font(.callout.weight(.medium))
                .focused($fieldFocused)
                .frame(width: 150)
                .padding(.horizontal, 10).padding(.vertical, 5)
                .glassEffect(.regular, in: .capsule)
                .onSubmit { add(to: group) }
                .onExitCommand { addingTo = nil; newName = "" }
                .onChange(of: fieldFocused) { _, focused in if !focused { add(to: group) } }
        } else {
            Button {
                newName = ""
                addingTo = group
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
            .help("Add your own \(group.title.lowercased()) aspect")
            .accessibilityLabel("Add your own \(group.title.lowercased()) aspect")
        }
    }

    private func placeholder(_ group: AspectGroup) -> String {
        switch group {
        case .technical: "e.g. Graininess"
        case .image: "e.g. Weather"
        case .subject: "e.g. Expression"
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
                Menu("Move To") {
                    ForEach(AspectGroup.allCases) { group in
                        Button(group.title, systemImage: group.symbol) { move(aspect, to: group) }
                            .disabled(self.group(of: aspect) == group)
                    }
                }
                Divider()
                Button("Remove “\(aspect)”", role: .destructive) { remove(aspect) }
            }
        }
    }

    private func add(to group: AspectGroup) {
        let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "\n", with: " ").replacingOccurrences(of: "\t", with: " ")
        addingTo = nil
        newName = ""
        guard !name.isEmpty else { return }
        let all = PromptBuilder.capturableAspects + custom
        if let existing = all.first(where: { $0.caseInsensitiveCompare(name) == .orderedSame }) {
            selection.insert(existing)
            return
        }
        stored = (custom + [name]).joined(separator: "\n")
        move(name, to: group)
        selection.insert(name)
    }

    private func move(_ aspect: String, to group: AspectGroup) {
        var groups = groupOverrides
        groups[aspect] = group
        storedGroups = groups.map { "\($0.key)\t\($0.value.rawValue)" }.sorted().joined(separator: "\n")
    }

    private func remove(_ aspect: String) {
        stored = custom.filter { $0 != aspect }.joined(separator: "\n")
        var groups = groupOverrides
        groups[aspect] = nil
        storedGroups = groups.map { "\($0.key)\t\($0.value.rawValue)" }.sorted().joined(separator: "\n")
        selection.remove(aspect)
    }
}
