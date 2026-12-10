import SwiftUI

/// The right-hand inspector: chat with the assistant, or the History Timeline.
struct InspectorContainer: View {
    @Environment(AnalysisController.self) private var controller
    @Environment(SettingsStore.self) private var settings

    var body: some View {
        @Bindable var controller = controller

        VStack(spacing: 0) {
            Picker("Panel", selection: $controller.inspectorMode) {
                Text(settings.displayAssistantName).tag(AnalysisController.InspectorMode.chat)
                Text("Timeline").tag(AnalysisController.InspectorMode.timeline)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding([.horizontal, .top], 12)

            switch controller.inspectorMode {
            case .chat: ChatPanel()
            case .timeline: TimelinePanel()
            }
        }
    }
}

/// Chat with the assistant ("Tom"): plain requests rewrite the prompts, and every change lands on the timeline.
struct ChatPanel: View {
    @Environment(AnalysisController.self) private var controller
    @Environment(SettingsStore.self) private var settings
    @Environment(TargetStore.self) private var targets
    @Environment(ModStore.self) private var mods
    @Environment(CharacterStore.self) private var characters
    @Environment(\.undoManager) private var undoManager
    @Environment(\.openSettings) private var openSettings
    @AppStorage(SettingsTab.storageKey) private var settingsTab: SettingsTab = .providers

    @State private var draft = ""
    @State private var scope: PromptResult.ID?
    @State private var showingLog = false
    @FocusState private var inputFocused: Bool

    private var name: String { settings.displayAssistantName }

    private var tools: ChatTools {
        ChatTools(mods: mods, targets: targets, settings: settings, characters: characters)
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            messages
            if let error = controller.error, controller.errorIsFromChat {
                ErrorBanner(error: error) { provider in
                    controller.retry(with: provider, settings: settings)
                } onDismiss: {
                    controller.error = nil
                }
                .padding(10)
            }
            Divider()
            composer
        }
        .onChange(of: controller.results.map(\.id)) { _, ids in
            if let scope, !ids.contains(scope) { self.scope = nil }
        }
    }

    // MARK: Header

    private var header: some View {
        @Bindable var settings = settings
        let keyed = AIProviderKind.allCases.filter { KeychainService.hasKey(for: $0) }

        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Picker("Change", selection: $scope) {
                    Text("All prompts").tag(PromptResult.ID?.none)
                    Divider()
                    ForEach(controller.results) { result in
                        Text(result.targetName).tag(Optional(result.id))
                    }
                }
                .labelsHidden()
                .fixedSize()
                .help("Which prompts \(name) may change")

                Spacer(minLength: 4)

                Menu {
                    Picker("Provider", selection: $settings.chatProvider) {
                        Text("Same as analysis (\(settings.activeProvider.displayName))").tag(AIProviderKind?.none)
                        Divider()
                        ForEach(keyed) { kind in
                            Text(kind.displayName).tag(Optional(kind))
                        }
                    }
                    .pickerStyle(.inline)
                    Divider()
                    Toggle("Let \(name) See the Image", isOn: $settings.chatSeesImage)
                        .disabled(controller.image == nil)
                    Divider()
                    Button("Clear Chat") { controller.clearChat() }
                        .disabled(controller.chat.isEmpty || controller.isChatting)
                    Button("Change Log…") { showingLog = true }
                } label: {
                    Label((settings.chatProvider ?? settings.activeProvider).displayName,
                          systemImage: (settings.chatProvider ?? settings.activeProvider).symbol)
                        .font(.callout)
                }
                .menuStyle(.button)
                .buttonStyle(.glass)
                .controlSize(.small)
                .fixedSize()
                .help("Which AI \(name) uses for replies")
            }
        }
        .padding(12)
        .sheet(isPresented: $showingLog) { ChangeLogSheet() }
    }

    // MARK: Messages

    private var messages: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    if controller.chat.isEmpty {
                        emptyState
                    }
                    ForEach(controller.chat) { message in
                        MessageBubble(message: message, assistantName: name, tools: tools) { action in
                            handle(action, for: message)
                        }
                        .id(message.id)
                    }
                    if controller.isChatting {
                        TypingIndicator(name: name, provider: controller.workingWith)
                            .id("typing")
                    }
                }
                .padding(12)
            }
            .onChange(of: controller.chat.count) {
                withAnimation(.smooth) { proxy.scrollTo(controller.chat.last?.id, anchor: .bottom) }
            }
            .onChange(of: controller.isChatting) { _, typing in
                if typing { withAnimation(.smooth) { proxy.scrollTo("typing", anchor: .bottom) } }
            }
        }
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(controller.results.isEmpty ? "Ask \(name) about your mods and settings" : "Ask \(name) to change the prompts",
                  systemImage: "bubble.left.and.text.bubble.right")
                .font(.headline)
            Text("Prompt changes land on the timeline. \(name) can also tidy your mods, targets, negatives and characters: each change shows as a card you Apply, and you can undo it.")
                .font(.callout)
                .foregroundStyle(.secondary)
            FlowLayout(spacing: 6) {
                let ideas = controller.results.isEmpty
                    ? ["Which mods do I have?", "Make a mod for golden-hour light", "Turn off the video targets"]
                    : ["Make her hair red", "Set it in Paris at night", "Less saturated, more film-like", "Why 85mm?"]
                ForEach(ideas, id: \.self) { idea in
                    Button(idea) { send(idea) }
                        .buttonStyle(.glass)
                        .controlSize(.small)
                        .disabled(controller.isBusy)
                }
            }
        }
        .padding(.vertical, 8)
    }

    // MARK: Composer

    private var composer: some View {
        HStack(alignment: .bottom, spacing: 8) {
            TextField("Message", text: $draft, prompt: Text("Ask \(name)…  (⇧↩ for a new line)"), axis: .vertical)
                .textFieldStyle(.plain)
                .lineLimit(1...6)
                .focused($inputFocused)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .glassEffect(.regular, in: .rect(cornerRadius: 16))
                .onKeyPress(.return, phases: .down) { press in
                    if press.modifiers.contains(.shift) {
                        draft += "\n"
                        return .handled
                    }
                    send(draft)
                    return .handled
                }

            if controller.isChatting {
                Button {
                    controller.cancelAnalysis()
                } label: {
                    Image(systemName: "stop.fill")
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(.glass)
                .help("Stop (⌘.)")
            } else {
                Button {
                    send(draft)
                } label: {
                    Image(systemName: "arrow.up")
                        .font(.body.weight(.semibold))
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(.glassProminent)
                .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || controller.isBusy)
                .help("Send (↩)")
            }
        }
        .padding(12)
        .onAppear { inputFocused = true }
    }

    // MARK: Actions

    private func send(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !controller.isBusy else { return }
        controller.sendChat(trimmed, scope: scope.map { [$0] }, targets: targets.targets, settings: settings, tools: tools)
        draft = ""
    }

    private func handle(_ action: MessageBubble.Action, for message: ChatMessage) {
        switch action {
        case .apply(let proposal):
            withAnimation(.snappy) {
                controller.applyProposal(proposal, in: message.id, tools: tools, undoManager: undoManager, assistantName: name)
            }
        case .cancel(let proposal):
            withAnimation(.snappy) { controller.cancelProposal(proposal, in: message.id) }
        case .undoChange(let changeID):
            withAnimation(.snappy) { ChangeLog.shared.undo(changeID, undoManager: undoManager) }
        case .redoChange(let changeID):
            withAnimation(.snappy) { ChangeLog.shared.redo(changeID, undoManager: undoManager) }
        case .undo:
            withAnimation(.snappy) { controller.undoChat(message.id) }
        case .remove:
            withAnimation(.snappy) { controller.removeChat(message.id, targets: targets.targets, settings: settings) }
        case .timeline:
            controller.showTimeline(for: message.changedCardIDs.count == 1 ? message.changedCardIDs.first : nil)
        case .saveAsMod:
            guard let request = message.request else { return }
            let words = request.split(whereSeparator: \.isWhitespace).prefix(4).joined(separator: " ")
            let mod = QuickMod(
                name: mods.uniqueName(words.isEmpty ? "Chat Mod" : words.prefix(1).uppercased() + words.dropFirst()),
                icon: "bubble.left.and.text.bubble.right",
                colorName: "indigo",
                rules: "Apply this change to the prompt: \(request). Weave it in naturally, replace anything that conflicts, and keep everything else the same.",
                summary: AnalysisController.shortened(request, to: 60)
            )
            mods.add(mod, toTab: mods.selectedTabID)
            mods.pendingSelection = mod.id
            settingsTab = .mods
            openSettings()
        }
    }
}

/// One chat bubble. Assistant replies that changed prompts get Undo / View in Timeline / Save as Mod.
private struct MessageBubble: View {
    enum Action {
        case undo, remove, timeline, saveAsMod
        case apply(ChatProposal.ID), cancel(ChatProposal.ID), undoChange(UUID), redoChange(UUID)
    }

    let message: ChatMessage
    let assistantName: String
    let tools: ChatTools
    var onAction: (Action) -> Void

    var body: some View {
        if message.role == .user {
            HStack {
                Spacer(minLength: 40)
                Text(message.text)
                    .textSelection(.enabled)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(Color.accentColor.gradient, in: .rect(cornerRadius: 16))
            }
        } else {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Text(assistantName).font(.caption.weight(.semibold))
                    if let provider = message.provider {
                        Text("· \(provider.displayName)").font(.caption).foregroundStyle(.tertiary)
                    }
                }
                .foregroundStyle(.secondary)

                Text(message.text)
                    .textSelection(.enabled)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(.regularMaterial, in: .rect(cornerRadius: 16))

                if message.changeCount > 0 {
                    HStack(spacing: 6) {
                        Text(message.undone
                             ? (message.removedNote ?? "Undone")
                             : "Changed \(message.changeCount) prompt\(message.changeCount == 1 ? "" : "s")")
                            .foregroundStyle(.secondary)
                        if !message.undone {
                            Text("·").foregroundStyle(.tertiary)
                            Button("Undo") { onAction(.undo) }
                                .help("Goes back to the prompt from before this reply (later changes go too; they stay in the Timeline).")
                            Text("·").foregroundStyle(.tertiary)
                            Button("Remove") { onAction(.remove) }
                                .help("Takes out only this reply's change and keeps everything changed after it.")
                        }
                        Text("·").foregroundStyle(.tertiary)
                        Button("View in Timeline") { onAction(.timeline) }
                        Text("·").foregroundStyle(.tertiary)
                        Button("Save as Mod") { onAction(.saveAsMod) }
                    }
                    .buttonStyle(.link)
                    .font(.caption)
                    .lineLimit(1)
                }

                ForEach(message.proposals) { proposal in
                    ProposalCard(proposal: proposal, changes: tools.changes(for: proposal.action), onAction: onAction)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// "Tom is typing…" with three pulsing dots.
private struct TypingIndicator: View {
    let name: String
    let provider: AIProviderKind?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 8) {
            HStack(spacing: 4) {
                ForEach(0..<3, id: \.self) { i in
                    Circle()
                        .fill(.secondary)
                        .frame(width: 7, height: 7)
                        .phaseAnimator(reduceMotion ? [1.0] : [0.3, 1.0]) { dot, phase in
                            dot.opacity(phase)
                        } animation: { _ in .easeInOut(duration: 0.5).delay(Double(i) * 0.15) }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(.regularMaterial, in: .capsule)
            Text("\(name) is thinking\(provider.map { " with \($0.displayName)" } ?? "")…")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}

/// A change the assistant proposed: what it does, before → after, and Apply / Cancel (then Undo / Redo).
private struct ProposalCard: View {
    let proposal: ChatProposal
    let changes: [ModFieldChange]
    var onAction: (MessageBubble.Action) -> Void
    @State private var expanded = false

    private var log: ChangeLog { .shared }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: proposal.action.symbol)
                    .font(.title3)
                    .foregroundStyle(proposal.action.isDestructive ? Color.red : Color.accentColor)
                    .symbolRenderingMode(.hierarchical)
                Text(proposal.action.title)
                    .font(.callout.weight(.semibold))
                    .lineLimit(2)
                Spacer(minLength: 0)
            }

            if !changes.isEmpty, proposal.state == .pending || expanded {
                ModChangesList(changes: changes, rulesLineLimit: expanded ? nil : 6)
                    .font(.callout)
            }

            footer
        }
        .padding(12)
        .background(.regularMaterial, in: .rect(cornerRadius: 14))
        .overlay {
            RoundedRectangle(cornerRadius: 14)
                .strokeBorder(proposal.state == .pending && proposal.action.isDestructive ? Color.red.opacity(0.4) : Color.secondary.opacity(0.2), lineWidth: 1)
        }
        .opacity(proposal.state == .cancelled ? 0.6 : 1)
    }

    @ViewBuilder
    private var footer: some View {
        switch proposal.state {
        case .pending:
            HStack {
                if changes.contains(where: \.isLongText) {
                    Button(expanded ? "Less" : "Show All") { expanded.toggle() }
                        .buttonStyle(.link)
                        .font(.caption)
                }
                Spacer()
                Button("Cancel") { onAction(.cancel(proposal.id)) }
                    .buttonStyle(.glass)
                Button(proposal.action.isDestructive ? "Delete" : "Apply", role: proposal.action.isDestructive ? .destructive : nil) {
                    onAction(.apply(proposal.id))
                }
                .buttonStyle(.glassProminent)
                .tint(proposal.action.isDestructive ? .red : .accentColor)
            }
            .controlSize(.small)
        case .applied, .undone:
            let undone = proposal.state == .undone
            HStack(spacing: 6) {
                Label(undone ? "Undone" : "Applied", systemImage: undone ? "arrow.uturn.backward.circle" : "checkmark.circle.fill")
                    .foregroundStyle(undone ? Color.secondary : Color.green)
                Spacer()
                if let id = proposal.changeID {
                    if !undone, log.canUndo(id) {
                        Button("Undo") { onAction(.undoChange(id)) }.buttonStyle(.glass)
                    } else if undone, log.canRedo(id) {
                        Button("Redo") { onAction(.redoChange(id)) }.buttonStyle(.glass)
                    }
                }
                if !changes.isEmpty {
                    Button(expanded ? "Hide" : "Details") { expanded.toggle() }.buttonStyle(.link)
                }
            }
            .font(.caption)
            .controlSize(.small)
        case .cancelled:
            Label("Cancelled", systemImage: "xmark.circle").font(.caption).foregroundStyle(.secondary)
        case .failed:
            Label(proposal.problem ?? "Couldn't apply this", systemImage: "exclamationmark.triangle.fill")
                .font(.caption)
                .foregroundStyle(.orange)
        }
    }
}

/// Everything the AI changed for you (Ask AI, chat), newest first, with Undo where it's still possible.
struct ChangeLogSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.undoManager) private var undoManager
    private var log: ChangeLog { .shared }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("Change Log", systemImage: "clock.arrow.circlepath")
                .font(.title2.weight(.semibold))
            Text("Changes made with Ask AI and in chat. Undo works for changes made since the app was opened.")
                .foregroundStyle(.secondary)
            if log.entries.isEmpty {
                ContentUnavailableView("No changes yet", systemImage: "checkmark.seal", description: Text("Applied suggestions show up here."))
                    .frame(maxHeight: .infinity)
            } else {
                List(log.entries.reversed()) { entry in
                    HStack(spacing: 10) {
                        Image(systemName: entry.undone ? "arrow.uturn.backward.circle" : "checkmark.circle.fill")
                            .foregroundStyle(entry.undone ? Color.secondary : Color.green)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(entry.summary).lineLimit(2)
                            Text("\(entry.source) · \(entry.date.formatted(date: .abbreviated, time: .shortened))\(entry.undone ? " · undone" : "")")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        if log.canUndo(entry.id) {
                            Button("Undo") { log.undo(entry.id, undoManager: undoManager) }
                        } else if log.canRedo(entry.id) {
                            Button("Redo") { log.redo(entry.id, undoManager: undoManager) }
                        }
                    }
                    .buttonStyle(.glass)
                    .controlSize(.small)
                }
                .listStyle(.inset)
                .scrollContentBackground(.hidden)
            }
            HStack {
                Button("Clear Log", role: .destructive) { log.clear() }
                    .disabled(log.entries.isEmpty)
                Spacer()
                Button("Done") { dismiss() }
                    .buttonStyle(.glassProminent)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 560, height: 520)
    }
}
