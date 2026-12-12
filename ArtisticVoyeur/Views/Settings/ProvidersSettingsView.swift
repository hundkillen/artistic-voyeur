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

                let _ = settings.keyRevision // refresh the "no key" note when keys change
                Picker(selection: $settings.modProvider) {
                    Text("Same as Analyze (\(settings.activeProvider.displayName))").tag(AIProviderKind?.none)
                    Divider()
                    ForEach(AIProviderKind.allCases) { kind in
                        Text(kind.displayName).tag(Optional(kind))
                    }
                } label: {
                    Text("Create mods with")
                    if let kind = settings.modProvider, !KeychainService.hasKey(for: kind) {
                        Text("\(kind.displayName) has no API key yet. Add one below.")
                    } else {
                        Text("Help me make a mod, mods from a prompt, and Ask AI in a mod")
                    }
                }
            } footer: {
                Label("API keys are stored securely in your Mac's Keychain and only sent to their own provider.", systemImage: "lock.fill")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            FallbackSection()

            ImageGenerationSection()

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

            VStack(alignment: .leading, spacing: 6) {
                Picker("Speed", selection: Binding(
                    get: { settings.speed(for: kind) },
                    set: { settings.setSpeed($0, for: kind) }
                )) {
                    ForEach(ResponseSpeed.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                Text(speedNote)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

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

    private var speedNote: String {
        let speed = settings.speed(for: kind)
        let resolved = speed.resolve(kind: kind, model: settings.model(for: kind))
        var note = speed.hint(for: kind)
        if resolved.effort == nil { note += " This model has no thinking setting, so it runs as it is." }
        return note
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

/// Optional in-app image generation: provider, model, quality and your price per image.
private struct ImageGenerationSection: View {
    @Environment(SettingsStore.self) private var settings

    var body: some View {
        @Bindable var settings = settings
        let kind = settings.imageProvider
        let qualities = kind == .openAI ? ["low", "medium", "high"] : ["low", "medium"]

        Section {
            Picker("Generate images with", selection: $settings.imageProvider) {
                ForEach(ImageGenerator.supported) { Text($0.displayName).tag($0) }
            }
            TextField("Image model", text: Binding(
                get: { settings.imageModelOverride(for: kind) },
                set: { settings.setImageModelOverride($0, for: kind) }
            ), prompt: Text(ImageGenerator.defaultModel(kind)))
            Picker("Quality", selection: $settings.imageQuality) {
                ForEach(qualities, id: \.self) { Text($0.capitalized).tag($0) }
            }
            TextField("Price per image (USD)", value: Binding(
                get: { settings.price("\(kind.rawValue).image") },
                set: { settings.prices["\(kind.rawValue).image"] = $0 }
            ), format: .number.precision(.fractionLength(0...3)), prompt: Text("Unknown"))
        } header: {
            Text("Image generation (optional)")
        } footer: {
            Text("Uses that provider's API key and is billed per image. The free route is the card's image menu → Open in Grok or ChatGPT, which copies the prompt for your subscription. xAI lists $0.04 per image; check your provider's pricing page and enter what you pay.")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
        .onChange(of: kind) {
            if !qualities.contains(settings.imageQuality) { settings.imageQuality = "low" }
        }
    }
}
