import AppKit
import SwiftUI

/// The welcome screen shown on launch (design by Elias): icon, title, three glass cards,
/// "Get Started" and "Skip Intro". Esc or Return dismisses it; dropping an image starts right away.
/// The main window is fully loaded behind it.
struct WelcomeView: View {
    var onFinish: () -> Void

    @Environment(AnalysisController.self) private var controller
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appeared = false
    @State private var leaving = false
    @State private var isDropTargeted = false
    @State private var keyMonitor: Any?
    @State private var compact = false

    var body: some View {
        ZStack {
            Backdrop()

            VStack(spacing: compact ? 14 : 22) {
                Image("WelcomeIcon")
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .frame(width: compact ? 130 : 190)
                    .shadow(color: .black.opacity(0.35), radius: 30, y: 16)
                    .scaleEffect(appeared ? 1 : 0.92)
                    .opacity(appeared ? 1 : 0)

                VStack(spacing: 10) {
                    Text("Artistic Voyeur")
                        .font(.system(size: compact ? 40 : 52, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white)
                    Text("Turn any image into detailed, generator-specific prompts for AI image creation.")
                        .font(.title3)
                        .foregroundStyle(.white.opacity(0.78))
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 460)
                }
                .offset(y: appeared ? 0 : 10)
                .opacity(appeared ? 1 : 0)
                .animation(entrance(delay: 0.08), value: appeared)

                GlassEffectContainer(spacing: 16) {
                    HStack(spacing: 16) {
                        StepCard(symbol: "photo", title: "Drop an image", isHighlighted: isDropTargeted) {
                            finish()
                            controller.isImporterPresented = true
                        }
                        .help("Choose an image to start")
                        StepCard(symbol: "sparkles", title: "Analyze & get prompts")
                        StepCard(symbol: "square.stack.3d.up", title: "Refine with Quick Mods")
                    }
                }
                .padding(.top, compact ? 4 : 10)
                .offset(y: appeared ? 0 : 14)
                .opacity(appeared ? 1 : 0)
                .animation(entrance(delay: 0.16), value: appeared)

                VStack(spacing: 12) {
                    Button(action: finish) {
                        HStack(spacing: 10) {
                            Text("Get Started")
                            Image(systemName: "arrow.right")
                        }
                        .font(.title3.weight(.semibold))
                        .padding(.horizontal, 40)
                        .padding(.vertical, 4)
                    }
                    .buttonStyle(.glass)
                    .controlSize(.extraLarge)

                    Button("Skip Intro", action: finish)
                        .buttonStyle(.plain)
                        .foregroundStyle(.white.opacity(0.7))
                        .help("Turn this screen off in Settings → General")
                }
                .padding(.top, compact ? 4 : 12)
                .opacity(appeared ? 1 : 0)
                .animation(entrance(delay: 0.24), value: appeared)
            }
            .padding(32)
            .environment(\.colorScheme, .dark)
        }
        .onGeometryChange(for: Bool.self) { $0.size.height < 720 } action: { compact = $0 }
        .opacity(leaving ? 0 : 1)
        .scaleEffect(leaving && !reduceMotion ? 1.03 : 1)
        .onDrop(of: ImageImporter.dropTypes, isTargeted: $isDropTargeted) { providers in
            finish()
            return controller.handleDrop(providers)
        }
        .onAppear {
            withAnimation(entrance(delay: 0)) { appeared = true }
            keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
                // Esc (53), Return (36) and keypad Enter (76) dismiss.
                guard [53, 36, 76].contains(event.keyCode) else { return event }
                finish()
                return nil
            }
        }
        .onDisappear(perform: removeMonitor)
        .accessibilityAddTraits(.isModal)
    }

    private func entrance(delay: Double) -> Animation {
        reduceMotion ? .easeOut(duration: 0.2) : .spring(duration: 0.7, bounce: 0.15).delay(delay)
    }

    private func finish() {
        guard !leaving else { return }
        removeMonitor()
        withAnimation(.easeOut(duration: reduceMotion ? 0.2 : 0.35)) { leaving = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + (reduceMotion ? 0.2 : 0.35)) { onFinish() }
    }

    private func removeMonitor() {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
    }
}

/// Warm, softly blurred backlit scene with the app's violet-to-coral tones.
private struct Backdrop: View {
    var body: some View {
        ZStack {
            Color(red: 0.12, green: 0.10, blue: 0.20)
            Image("WelcomeBackdrop")
                .resizable()
                .scaledToFill()
                .blur(radius: 18, opaque: true)
                .opacity(0.9)
            // Deepen the left and top so the text reads; let the warm light glow through on the right.
            LinearGradient(
                colors: [Color(red: 0.13, green: 0.11, blue: 0.24).opacity(0.85), Color(red: 0.24, green: 0.18, blue: 0.36).opacity(0.45), .clear],
                startPoint: .leading, endPoint: .trailing
            )
            LinearGradient(
                colors: [.clear, Color(red: 1.0, green: 0.55, blue: 0.45).opacity(0.18)],
                startPoint: .center, endPoint: .bottomLeading
            )
            Rectangle().fill(.black.opacity(0.18))
        }
        .ignoresSafeArea()
    }
}

/// One of the three glass steps.
private struct StepCard: View {
    let symbol: String
    let title: String
    var isHighlighted = false
    var action: (() -> Void)?

    var body: some View {
        let content = VStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 30, weight: .light))
            Text(title)
                .font(.callout.weight(.medium))
                .multilineTextAlignment(.center)
        }
        .foregroundStyle(.white)
        .frame(width: 168, height: 112)
        .contentShape(.rect(cornerRadius: 22))

        Group {
            if let action {
                Button(action: action) { content }.buttonStyle(.plain)
            } else {
                content
            }
        }
        .glassEffect(
            isHighlighted ? .regular.tint(Color.accentColor.opacity(0.5)).interactive() : .regular.interactive(),
            in: .rect(cornerRadius: 22)
        )
        .scaleEffect(isHighlighted ? 1.05 : 1)
        .animation(.spring(duration: 0.3), value: isHighlighted)
    }
}
