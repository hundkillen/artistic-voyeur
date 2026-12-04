import SwiftUI

/// A readable, dismissible error with a hint about what to do next.
struct ErrorBanner: View {
    let error: PresentedError
    /// Called with the provider picked from "Try with …". Buttons only show when this is set.
    var onRetry: ((AIProviderKind) -> Void)? = nil
    var onDismiss: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.title3)
                .foregroundStyle(.orange)

            VStack(alignment: .leading, spacing: 4) {
                Text(error.title)
                    .font(.headline)
                if let message = error.message {
                    Text(message)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
                if let suggestion = error.suggestion {
                    Text(suggestion)
                        .foregroundStyle(.secondary)
                }
                if let onRetry, !error.retryOptions.isEmpty {
                    GlassEffectContainer(spacing: 8) {
                        HStack(spacing: 8) {
                            ForEach(error.retryOptions) { kind in
                                Button {
                                    onRetry(kind)
                                } label: {
                                    Label("Try with \(kind.displayName)", systemImage: kind.symbol)
                                }
                                .buttonStyle(.glass)
                                .help("Run the same analysis with \(kind.displayName). Your default provider stays the same.")
                            }
                        }
                    }
                    .padding(.top, 4)
                }
                if error.pointsToSettings {
                    SettingsLink { Text("Open Settings…") }
                        .buttonStyle(.glass)
                        .controlSize(.small)
                        .padding(.top, 4)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .font(.caption.weight(.bold))
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .help("Dismiss")
        }
        .padding(16)
        .background(Color.orange.opacity(0.12), in: .rect(cornerRadius: 16))
        .overlay {
            RoundedRectangle(cornerRadius: 16).strokeBorder(Color.orange.opacity(0.3), lineWidth: 0.5)
        }
        .transition(.move(edge: .top).combined(with: .opacity))
    }
}
