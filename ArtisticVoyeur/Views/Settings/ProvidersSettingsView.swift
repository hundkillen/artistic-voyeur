import SwiftUI

/// Choose the AI provider, enter API keys (saved in the Keychain) and model IDs.
struct ProvidersSettingsView: View {
    @Environment(SettingsStore.self) private var settings

    var body: some View {
        @Bindable var settings = settings

        Form {
            Section {
                Picker("Analyze images with", selection: $settings.activeProvider) {
                    ForEach(AIProviderKind.allCases) { kind in
                        Text(kind.displayName).tag(kind)
                    }
                }
                .pickerStyle(.segmented)
            } footer: {
                Label("API keys are stored securely in your Mac's Keychain and only sent to their own provider.", systemImage: "lock.fill")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            FallbackSection()

            ForEach(AIProviderKind.allCases) { kind in
                ProviderSection(kind: kind)
            }
        }
        .formStyle(.grouped)
    }
}

/// Optional automatic retry with other providers when one declines an image.
private struct FallbackSection: View {
    @Environment(SettingsStore.self) private var settings

    var body: some View {
        @Bindable var settings = settings
        let _ = settings.keyRevision // refresh "No key" labels when keys change

        Section {
            Toggle("If a provider declines, automatically try the next one", isOn: $settings.autoFallback.animation())

            if settings.autoFallback {
                ForEach(Array(settings.fallbackOrder.enumerated()), id: \.element) { index, kind in
                    let hasKey = KeychainService.hasKey(for: kind)
                    HStack(spacing: 10) {
                        Text("\(index + 1)")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .frame(width: 16)
                        Label(kind.displayName, systemImage: kind.symbol)
                            .foregroundStyle(hasKey ? .primary : .secondary)
                        if !hasKey {
                            Text("No key, skipped")
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                        }
                        Spacer()
                        Button {
                            withAnimation { settings.moveFallback(kind, by: -1) }
                        } label: {
                            Image(systemName: "chevron.up")
                        }
                        .disabled(index == 0)
                        .help("Try \(kind.displayName) earlier")
                        Button {
                            withAnimation { settings.moveFallback(kind, by: 1) }
                        } label: {
                            Image(systemName: "chevron.down")
                        }
                        .disabled(index == settings.fallbackOrder.count - 1)
                        .help("Try \(kind.displayName) later")
                    }
                    .buttonStyle(.borderless)
                }
            }
        } header: {
            Text("Fallback")
        } footer: {
            Text(settings.autoFallback
                 ? "Your chosen provider goes first, then the others in this order. Only providers with a saved key are used."
                 : "When off, you can still retry with another provider in one click if one declines.")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }
}

private struct ProviderSection: View {
    let kind: AIProviderKind
    @Environment(SettingsStore.self) private var settings

    @State private var key = ""
    @State private var loaded = false
    @State private var test = TestState.idle

    enum TestState: Equatable {
        case idle, testing, success
        case failure(String)
    }

    var body: some View {
        Section {
            SecureField("API Key", text: $key, prompt: Text(kind.keyPlaceholder))
                .onChange(of: key) { _, newValue in
                    guard loaded else { return }
                    KeychainService.setAPIKey(newValue, for: kind)
                    settings.keysChanged()
                    test = .idle
                }

            TextField("Model", text: modelBinding, prompt: Text(kind.defaultModel))
                .onChange(of: settings.modelOverride(for: kind)) { test = .idle }

            HStack(spacing: 10) {
                Button("Test Key") { runTest() }
                    .buttonStyle(.glass)
                    .disabled(key.trimmingCharacters(in: .whitespaces).isEmpty || test == .testing)
                testStatus
                Spacer()
                Link("Get an API key", destination: kind.consoleURL)
                    .font(.callout)
            }
        } header: {
            HStack {
                Label("\(kind.displayName) · \(kind.companyName)", systemImage: kind.symbol)
                if settings.activeProvider == kind {
                    Text("In use")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Color.accentColor.opacity(0.18), in: .capsule)
                        .foregroundStyle(Color.accentColor)
                }
            }
        }
        .onAppear {
            key = KeychainService.apiKey(for: kind) ?? ""
            DispatchQueue.main.async { loaded = true }
        }
    }

    private var modelBinding: Binding<String> {
        Binding(
            get: { settings.modelOverride(for: kind) },
            set: { settings.setModelOverride($0, for: kind) }
        )
    }

    @ViewBuilder
    private var testStatus: some View {
        switch test {
        case .idle:
            EmptyView()
        case .testing:
            ProgressView().controlSize(.small)
        case .success:
            Label("Key works", systemImage: "checkmark.circle.fill")
                .foregroundStyle(.green)
                .font(.callout)
        case .failure(let message):
            Label(message, systemImage: "xmark.octagon.fill")
                .foregroundStyle(.red)
                .font(.callout)
                .lineLimit(2)
                .help(message)
        }
    }

    private func runTest() {
        let provider = ProviderFactory.make(kind, apiKey: key.trimmingCharacters(in: .whitespacesAndNewlines), model: settings.model(for: kind))
        test = .testing
        Task {
            do {
                try await provider.validateKey()
                test = .success
            } catch {
                let presented = PresentedError(error)
                test = .failure(presented.message.map { "\(presented.title): \($0)" } ?? presented.title)
            }
        }
    }
}
