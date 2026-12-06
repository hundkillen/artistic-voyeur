import AppKit
import SwiftUI

/// How a card shows its prompt. Only a view: the prompt that's copied or sent never changes.
enum PromptViewMode: String, CaseIterable, Identifiable {
    case text, organized, highlight
    var id: String { rawValue }

    var title: String {
        switch self {
        case .text: "Text"
        case .organized: "Organized"
        case .highlight: "Highlight"
        }
    }

    var symbol: String {
        switch self {
        case .text: "text.alignleft"
        case .organized: "square.stack.3d.up"
        case .highlight: "highlighter"
        }
    }
}

/// Small Text | Organized | Highlight switch for the card header.
struct PromptViewModePicker: View {
    @Binding var mode: PromptViewMode

    var body: some View {
        Picker("View", selection: $mode.animation(.snappy)) {
            ForEach(PromptViewMode.allCases) { mode in
                Image(systemName: mode.symbol)
                    .help(mode.title)
                    .accessibilityLabel(mode.title)
                    .tag(mode)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .controlSize(.small)
        .fixedSize()
        .help("Text, Organized (sorted into sections) or Highlight (colour by section)")
    }
}

/// Shown while a card's prompt is sorted, or when sorting failed.
struct OrganizeStatusView: View {
    let card: PromptResult
    @Environment(AnalysisController.self) private var controller
    @Environment(SettingsStore.self) private var settings

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let error = controller.organizeErrors[card.id] {
                HStack(spacing: 8) {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    Spacer()
                    Button("Try Again") { controller.organize(card.id, settings: settings) }
                        .buttonStyle(.glass)
                }
                .font(.callout)
            } else {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Sorting the prompt into sections…")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
            Text(card.prompt)
                .font(.body)
                .lineSpacing(3)
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(12)
        .background(.background.opacity(0.55), in: .rect(cornerRadius: 12))
    }
}

/// The prompt as labelled, collapsible sections. Editing a section rewrites that part of the prompt.
struct OrganizedSectionsView: View {
    let cardID: PromptResult.ID
    let organized: OrganizedPrompt
    @Environment(AnalysisController.self) private var controller
    @State private var collapsed: Set<PromptSection> = []

    var body: some View {
        VStack(spacing: 0) {
            let sections = organized.presentSections
            ForEach(Array(sections.enumerated()), id: \.element) { index, section in
                SectionRow(section: section, text: organized.text(of: section),
                           isCollapsed: collapsed.contains(section)) {
                    if collapsed.contains(section) { collapsed.remove(section) } else { collapsed.insert(section) }
                } onEdit: { newText in
                    controller.liveEditSection(section, of: cardID, to: newText)
                } onCommit: {
                    controller.commitSectionEdit(section, of: cardID)
                }
                if index < sections.count - 1 {
                    Divider().padding(.leading, 28)
                }
            }
        }
        .padding(.vertical, 4)
        .background(.background.opacity(0.55), in: .rect(cornerRadius: 12))
    }

    private struct SectionRow: View {
        let section: PromptSection
        let text: String
        let isCollapsed: Bool
        var onToggle: () -> Void
        var onEdit: (String) -> Void
        var onCommit: () -> Void
        @State private var draft = ""
        @FocusState private var focused: Bool
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        var body: some View {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Button {
                        withAnimation(reduceMotion ? nil : .snappy) { onToggle() }
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "chevron.right")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(.tertiary)
                                .rotationEffect(.degrees(isCollapsed ? 0 : 90))
                            Circle().fill(section.color).frame(width: 8, height: 8)
                            Text(section.title)
                                .font(.subheadline.weight(.semibold))
                            if isCollapsed {
                                Text(text)
                                    .font(.caption)
                                    .foregroundStyle(.tertiary)
                                    .lineLimit(1)
                            }
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    Spacer(minLength: 6)
                    SectionCopyButton(text: text, title: section.title)
                }
                if !isCollapsed {
                    TextField(section.title, text: $draft, axis: .vertical)
                        .textFieldStyle(.plain)
                        .font(.callout)
                        .lineSpacing(2)
                        .lineLimit(1...12)
                        .focused($focused)
                        .padding(.leading, 28)
                        .onSubmit { focused = false }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .onAppear { draft = text }
            .onChange(of: text) { if !focused { draft = text } }
            .onChange(of: draft) { if focused { onEdit(draft) } }
            .onChange(of: focused) { _, isFocused in
                if !isFocused { onCommit() }
            }
        }
    }
}

private struct SectionCopyButton: View {
    let text: String
    let title: String
    @State private var copied = false

    var body: some View {
        Button {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
            copied = true
            Task {
                try? await Task.sleep(for: .seconds(1.4))
                copied = false
            }
        } label: {
            Image(systemName: copied ? "checkmark" : "doc.on.doc")
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 16)
        }
        .buttonStyle(.borderless)
        .foregroundStyle(.secondary)
        .help("Copy \(title)")
    }
}

/// The original prompt text, unchanged, with each phrase tinted in its section colour.
struct HighlightedPromptView: View {
    let organized: OrganizedPrompt
    @State private var focus: PromptSection?
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(attributed)
                .font(.body)
                .lineSpacing(4)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .background(.background.opacity(0.55), in: .rect(cornerRadius: 12))

            FlowLayout(spacing: 6) {
                ForEach(organized.presentSections) { section in
                    Button {
                        withAnimation(.snappy) { focus = focus == section ? nil : section }
                    } label: {
                        HStack(spacing: 5) {
                            Circle().fill(section.color).frame(width: 7, height: 7)
                            Text(section.title)
                        }
                        .font(.caption)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(section.color.opacity(focus == section ? 0.25 : 0.0001), in: .capsule)
                        .overlay {
                            Capsule().strokeBorder(focus == section ? section.color.opacity(0.6) : Color.secondary.opacity(0.25), lineWidth: 0.5)
                        }
                        .contentShape(.capsule)
                    }
                    .buttonStyle(.plain)
                    .help(focus == section ? "Show all sections" : "Highlight only \(section.title)")
                }
            }
        }
    }

    private var attributed: AttributedString {
        var result = AttributedString()
        let strength = colorScheme == .dark ? 0.26 : 0.2
        for span in organized.spans {
            var piece = AttributedString(span.text)
            if focus == nil || focus == span.section {
                piece.backgroundColor = span.section.color.opacity(strength)
            } else {
                piece.foregroundColor = .secondary
            }
            result += piece
        }
        return result
    }
}
