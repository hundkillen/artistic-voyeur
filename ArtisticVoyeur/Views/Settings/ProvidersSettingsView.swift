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

            ForEach(AIProviderKind.allCases) { kind in
                ProviderSection(kind: kind)
            }
        }
        .formStyle(.grouped)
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
