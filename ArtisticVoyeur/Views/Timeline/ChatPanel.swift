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
    @Environment(\.openSettings) private var openSettings
    @AppStorage(SettingsTab.storageKey) private var settingsTab: SettingsTab = .providers

    @State private var draft = ""
    @State private var scope: PromptResult.ID?
    @FocusState private var inputFocused: Bool

    private var name: String { settings.displayAssistantName }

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
                        MessageBubble(message: message, assistantName: name) { action in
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
            Label("Ask \(name) to change the prompts", systemImage: "bubble.left.and.text.bubble.right")
                .font(.headline)
            Text("Every change is saved on the timeline, so you can always go back.")
                .font(.callout)
                .foregroundStyle(.secondary)
            FlowLayout(spacing: 6) {
                ForEach(["Make her hair red", "Set it in Paris at night", "Less saturated, more film-like", "Why 85mm?"], id: \.self) { idea in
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
        controller.sendChat(trimmed, scope: scope.map { [$0] }, targets: targets.targets, settings: settings)
        draft = ""
    }

    private func handle(_ action: MessageBubble.Action, for message: ChatMessage) {
        switch action {
        case .undo:
            withAnimation(.snappy) { controller.undoChat(message.id) }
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
    enum Action { case undo, timeline, saveAsMod }

    let message: ChatMessage
    let assistantName: String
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
                             ? "Undone"
                             : "Changed \(message.changeCount) prompt\(message.changeCount == 1 ? "" : "s")")
                            .foregroundStyle(.secondary)
                        if !message.undone {
                            Text("·").foregroundStyle(.tertiary)
                            Button("Undo") { onAction(.undo) }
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
