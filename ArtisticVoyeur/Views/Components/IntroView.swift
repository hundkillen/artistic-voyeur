import AppKit
import SwiftUI

/// A short launch intro: the eye opens, the aperture iris dilates and the wordmark fades in,
/// then it dissolves into the window. Any click or key skips it. The app loads behind it.
struct IntroView: View {
    var onFinish: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var start = Date()
    @State private var leaving = false
    @State private var keyMonitor: Any?

    private let duration = 1.2

    var body: some View {
        ZStack {
            Rectangle().fill(.background)
            AmbientGradient()

            TimelineView(.animation(minimumInterval: 1.0 / 60, paused: reduceMotion)) { context in
                let t = reduceMotion ? duration : context.date.timeIntervalSince(start)
                VStack(spacing: 26) {
                    EyeMark(
                        openness: reduceMotion ? 1 : ease(t / 0.45),
                        dilation: reduceMotion ? 1 : ease((t - 0.25) / 0.65),
                        glow: reduceMotion ? 1 : ease((t - 0.45) / 0.5)
                    )
                    .frame(width: 220, height: 220)

                    Text("Artistic Voyeur")
                        .font(.system(size: 34, weight: .semibold, design: .rounded))
                        .opacity(reduceMotion ? 1 : ease((t - 0.5) / 0.5))
                        .offset(y: reduceMotion ? 0 : 8 * (1 - ease((t - 0.5) / 0.5)))
                }
            }
        }
        .ignoresSafeArea()
        .opacity(leaving ? 0 : 1)
        .scaleEffect(leaving && !reduceMotion ? 1.04 : 1)
        .contentShape(.rect)
        .onTapGesture { finish() }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Artistic Voyeur")
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("Skips the intro")
        .onAppear {
            start = Date()
            keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { _ in
                finish()
                return nil
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + (reduceMotion ? 0.7 : duration)) { finish() }
        }
        .onDisappear(perform: removeMonitor)
    }

    private func ease(_ x: Double) -> Double {
        let c = min(max(x, 0), 1)
        return 1 - pow(1 - c, 3)
    }

    private func finish() {
        guard !leaving else { return }
        removeMonitor()
        withAnimation(.easeOut(duration: reduceMotion ? 0.25 : 0.4)) { leaving = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + (reduceMotion ? 0.25 : 0.4)) { onFinish() }
    }

    private func removeMonitor() {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
    }
}

/// The app's eye mark, drawn live so it can animate. Same geometry as design/*.svg (1024-point canvas).
struct EyeMark: View {
    /// 0 = closed lid, 1 = open.
    var openness: Double
    /// 0 = aperture nearly closed, 1 = open.
    var dilation: Double
    /// Keyhole light, 0...1.
    var glow: Double

    var body: some View {
        Canvas { context, size in
            let s = min(size.width, size.height) / 1024
            context.scaleBy(x: s, y: s)
            let c = CGPoint(x: 512, y: 512)

            // Background tile
            let tile = Path(roundedRect: CGRect(x: 0, y: 0, width: 1024, height: 1024), cornerRadius: 230, style: .continuous)
            context.fill(tile, with: .linearGradient(
                Gradient(colors: [Color(red: 0.45, green: 0.36, blue: 0.96), Color(red: 1.0, green: 0.55, blue: 0.45)]),
                startPoint: .zero, endPoint: CGPoint(x: 0, y: 1024)
            ))

            // Eye (lids open vertically)
            let o = max(openness, 0.02)
            var eye = Path()
            eye.move(to: CGPoint(x: 104, y: 512))
            eye.addCurve(to: CGPoint(x: 920, y: 512), control1: CGPoint(x: 278, y: 512 - 286 * o), control2: CGPoint(x: 746, y: 512 - 286 * o))
            eye.addCurve(to: CGPoint(x: 104, y: 512), control1: CGPoint(x: 746, y: 512 + 286 * o), control2: CGPoint(x: 278, y: 512 + 286 * o))
            eye.closeSubpath()
            context.fill(eye, with: .color(.white))

            context.drawLayer { iris in
                iris.clip(to: eye)
                let r: CGFloat = 212
                iris.fill(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)), with: .radialGradient(
                    Gradient(colors: [Color(red: 0.38, green: 0.28, blue: 0.92), Color(red: 0.15, green: 0.07, blue: 0.37)]),
                    center: CGPoint(x: 512, y: 470), startRadius: 0, endRadius: 260
                ))

                // Aperture: opening radius and blade twist follow the dilation.
                let hexR = 40 + 56 * dilation
                let twist = -35 * (1 - dilation)
                let hex = (0..<6).map { i -> CGPoint in
                    let a = (Double(i) * 60 - 90 + twist) * .pi / 180
                    return CGPoint(x: c.x + hexR * cos(a), y: c.y + hexR * sin(a))
                }
                for (i, p) in hex.enumerated() {
                    let base = Double(i) * 60 - 90 + twist
                    let ea = (base + 62) * .pi / 180
                    let ma = (base + 20) * .pi / 180
                    var blade = Path()
                    blade.move(to: p)
                    blade.addQuadCurve(
                        to: CGPoint(x: c.x + (r - 14) * cos(ea), y: c.y + (r - 14) * sin(ea)),
                        control: CGPoint(x: c.x + r * 0.74 * cos(ma), y: c.y + r * 0.74 * sin(ma))
                    )
                    iris.stroke(blade, with: .color(Color(red: 0.65, green: 0.59, blue: 1.0)), style: StrokeStyle(lineWidth: 11, lineCap: .round))
                }
                var pupil = Path()
                pupil.addLines(hex)
                pupil.closeSubpath()
                iris.fill(pupil, with: .color(Color(red: 0.07, green: 0.04, blue: 0.18)))

                // Keyhole of light
                iris.opacity = glow
                let k = 0.6 + 0.4 * dilation
                var keyhole = Path(ellipseIn: CGRect(x: c.x - 28 * k, y: c.y - 16 * k - 28 * k, width: 56 * k, height: 56 * k))
                keyhole.addLines([
                    CGPoint(x: c.x - 13 * k, y: c.y - 4 * k), CGPoint(x: c.x + 13 * k, y: c.y - 4 * k),
                    CGPoint(x: c.x + 23 * k, y: c.y + 54 * k), CGPoint(x: c.x - 23 * k, y: c.y + 54 * k),
                ])
                keyhole.closeSubpath()
                iris.fill(keyhole, with: .linearGradient(
                    Gradient(colors: [Color(red: 1.0, green: 0.88, blue: 0.8), Color(red: 1.0, green: 0.48, blue: 0.35)]),
                    startPoint: CGPoint(x: 512, y: 470), endPoint: CGPoint(x: 512, y: 570)
                ))
            }
        }
        .shadow(color: .black.opacity(0.18), radius: 24, y: 12)
    }
}
