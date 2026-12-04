import SwiftUI

/// A soft purple-to-coral mesh gradient that drifts slowly behind the empty state.
/// Static when Reduce Motion is on.
struct AmbientGradient: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    private static let violet = Color(red: 0.45, green: 0.36, blue: 0.96)
    private static let orchid = Color(red: 0.78, green: 0.32, blue: 0.86)
    private static let coral = Color(red: 1.0, green: 0.55, blue: 0.45)

    var body: some View {
        Group {
            if reduceMotion {
                mesh(time: 0)
            } else {
                TimelineView(.animation(minimumInterval: 1.0 / 30)) { context in
                    mesh(time: context.date.timeIntervalSinceReferenceDate)
                }
            }
        }
        .opacity(colorScheme == .dark ? 0.42 : 0.26)
    }

    private func mesh(time: Double) -> some View {
        let a = Float(sin(time / 7))
        let b = Float(cos(time / 9))
        let c = Float(sin(time / 11 + 1))
        return MeshGradient(
            width: 3, height: 3,
            points: [
                [0, 0], [0.5 + 0.15 * c, 0], [1, 0],
                [0, 0.5 + 0.12 * a], [0.5 + 0.14 * b, 0.5 + 0.12 * c], [1, 0.5 - 0.12 * b],
                [0, 1], [0.5 - 0.15 * a, 1], [1, 1],
            ],
            colors: [
                Self.violet, Self.orchid, Self.coral,
                Self.orchid, Self.violet.opacity(0.5), Self.orchid,
                Self.coral, Self.violet, Self.orchid,
            ]
        )
    }
}
