import AppKit
import SwiftUI

/// Every change to the prompts, newest first. Pick a version to compare it with the current text,
/// copy it, or revert to it (which adds a new version, so nothing is ever lost).
struct TimelinePanel: View {
    @Environment(AnalysisController.self) private var controller
    @Environment(TargetStore.self) private var targets
    @Environment(SettingsStore.self) private var settings
    @State private var selected: Item.ID?

    struct Item: Identifiable, Hashable {
        let cardID: PromptResult.ID
        let targetName: String
        let index: Int
        let version: PromptVersion
        var id: String { "\(cardID.uuidString)-\(index)" }
    }

    var body: some View {
        @Bindable var controller = controller

        VStack(alignment: .leading, spacing: 0) {
            Picker("Show", selection: $controller.timelineCardID) {
                Text("All Prompts").tag(PromptResult.ID?.none)
                Divider()
                ForEach(controller.results) { result in
                    Text(result.targetName).tag(Optional(result.id))
                }
            }
            .labelsHidden()
            .padding(12)

            if items.isEmpty {
                ContentUnavailableView(
                    "No Changes Yet",
                    systemImage: "clock.arrow.circlepath",
                    description: Text("Analyses, mods, your edits and reverts appear here.")
                )
                .frame(maxHeight: .infinity)
            } else {
                List(selection: $selected) {
                    ForEach(items) { item in
                        TimelineRow(item: item, isCurrent: isCurrent(item), showsTarget: controller.timelineCardID == nil)
                            .tag(item.id)
                            .contextMenu {
                                if item.index > 0 {
                                    Button("Remove This Change", systemImage: "minus.circle") {
                                        withAnimation(.snappy) {
                                            _ = controller.removeChanges([item.version.id], targets: targets.targets, settings: settings)
                                        }
                                    }
                                    .disabled(controller.isBusy)
                                }
                                Button("Revert to This", systemImage: "arrow.uturn.backward") {
                                    withAnimation(.snappy) { controller.revert(cardID: item.cardID, toVersion: item.index) }
                                }
                                .disabled(controller.isBusy)
                            }
                    }
                }
                .listStyle(.inset)
                .scrollContentBackground(.hidden)

                if let item = items.first(where: { $0.id == selected }),
                   let card = controller.results.first(where: { $0.id == item.cardID }) {
                    Divider()
                    VersionDetail(item: item, card: card)
                        .frame(maxHeight: 340)
                }
            }
        }
        .onChange(of: controller.timelineCardID) { selected = nil }
    }

    private var items: [Item] {
        let filter = controller.timelineCardID
        var all: [Item] = []
        for card in controller.results where filter == nil || card.id == filter {
            for (index, version) in card.versions.enumerated() {
                all.append(Item(cardID: card.id, targetName: card.targetName, index: index, version: version))
            }
        }
        return all.sorted(by: Self.newestFirst)
    }

    private static func newestFirst(_ a: Item, _ b: Item) -> Bool {
        if a.version.date == b.version.date { return a.index > b.index }
        return a.version.date > b.version.date
    }

    private func isCurrent(_ item: Item) -> Bool {
        guard let card = controller.results.first(where: { $0.id == item.cardID }) else { return false }
        return card.versionIndex == item.index && !card.hasUncommittedEdit
    }
}

private struct TimelineRow: View {
    let item: TimelinePanel.Item
    let isCurrent: Bool
    let showsTarget: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: symbol)
                .foregroundStyle(tint)
                .frame(width: 18)
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text("v\(item.index + 1)")
                        .font(.caption.monospacedDigit().weight(.semibold))
                        .foregroundStyle(.secondary)
                    Text(item.version.cause)
                        .font(.callout.weight(.medium))
                        .lineLimit(1)
                    if let outcome = item.version.outcome {
                        Image(systemName: outcome.symbol)
                            .font(.caption)
                            .foregroundStyle(outcome == .works ? .green : outcome == .weak ? .orange : .red)
                            .help(outcome.title)
                    }
                    if let rating = item.version.rating {
                        Text("\(rating)/10")
                            .font(.caption2.monospacedDigit().weight(.semibold))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background((rating >= 8 ? Color.green : rating >= 5 ? Color.accentColor : Color.orange).opacity(0.18), in: .capsule)
                            .foregroundStyle(rating >= 8 ? Color.green : rating >= 5 ? Color.accentColor : Color.orange)
                    }
                    if isCurrent {
                        Text("Current")
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1)
                            .background(Color.accentColor.opacity(0.18), in: .capsule)
                            .foregroundStyle(Color.accentColor)
                    }
                }
                HStack(spacing: 4) {
                    if showsTarget { Text(item.targetName); Text("·") }
                    Text(item.version.date, format: .dateTime.hour().minute())
                    if let provider = item.version.provider { Text("·"); Text(provider.displayName) }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                Text(item.version.prompt)
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .lineLimit(2)
            }
        }
        .padding(.vertical, 3)
    }

    private var symbol: String {
        let cause = item.version.cause
        if cause.hasPrefix("Mod:") { return "wand.and.stars" }
        if cause.hasPrefix("Manual") { return "pencil" }
        if cause.hasPrefix("Revert") { return "arrow.uturn.backward.circle" }
        if cause.hasPrefix("Analyze Again") { return "arrow.clockwise" }
        if cause.hasPrefix("Analysis") { return "sparkles" }
        // Anything else with "Name: request" came from the chat assistant.
        if cause.contains(":") { return "bubble.left.and.text.bubble.right" }
        return "sparkles"
    }

    private var tint: Color {
        let cause = item.version.cause
        if cause.hasPrefix("Mod:") { return .purple }
        if cause.hasPrefix("Manual") { return .orange }
        if cause.hasPrefix("Revert") { return .blue }
        if !cause.hasPrefix("Analy"), cause.contains(":") { return .teal }
        return .accentColor
    }
}

/// The selected version compared with the card's current text.
private struct VersionDetail: View {
    let item: TimelinePanel.Item
    let card: PromptResult
    @Environment(AnalysisController.self) private var controller
    @Environment(TargetStore.self) private var targets
    @Environment(SettingsStore.self) private var settings

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("v\(item.index + 1) compared with now")
                    .font(.headline)
                Spacer()
            }
            HStack(spacing: 12) {
                Label("added", systemImage: "plus").foregroundStyle(.green)
                Label("removed", systemImage: "minus").foregroundStyle(.red)
            }
            .font(.caption)

            ScrollView {
                Text(diffText)
                    .font(.callout)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
            }
            .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 10))

            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 8) {
                    CopyButton(label: "Copy", text: item.version.prompt)
                    Spacer()
                    if item.index > 0 {
                        Button {
                            withAnimation(.snappy) {
                                _ = controller.removeChanges([item.version.id], targets: targets.targets, settings: settings)
                            }
                        } label: {
                            Label("Remove This Change", systemImage: "minus.circle")
                        }
                        .buttonStyle(.glass)
                        .disabled(controller.isBusy)
                        .help("Takes out only what this step changed and keeps everything after it (a new version).")
                    }
                    Button {
                        withAnimation(.snappy) { controller.revert(cardID: item.cardID, toVersion: item.index) }
                    } label: {
                        Label("Revert to This", systemImage: "arrow.uturn.backward")
                    }
                    .buttonStyle(.glassProminent)
                    .disabled(isCurrentText || controller.isBusy)
                    .help("Adds a new version with this text. Nothing is lost.")
                }
            }
        }
        .padding(12)
    }

    private var isCurrentText: Bool {
        card.prompt == item.version.prompt && (card.negativePrompt ?? "") == (item.version.negativePrompt ?? "")
    }

    /// From the current text to this version: green is what this version has that the current text doesn't.
    private var diffText: AttributedString {
        if isCurrentText {
            var same = AttributedString(item.version.prompt)
            same.foregroundColor = .primary
            return same
        }
        var result = AttributedString()
        for part in WordDiff.diff(from: card.prompt, to: item.version.prompt) {
            switch part {
            case .same(let text):
                result += AttributedString(text)
            case .added(let text):
                var a = AttributedString(text)
                a.backgroundColor = Color.green.opacity(0.25)
                a.foregroundColor = .primary
                result += a
            case .removed(let text):
                var r = AttributedString(text)
                r.strikethroughStyle = .single
                r.foregroundColor = .red
                result += r
            }
        }
        return result
    }
}
