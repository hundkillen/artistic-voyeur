import SwiftUI

/// The Video tab: video generators, the video prompts and (Step 2) actions and video mods.
struct VideoTabView<Source: View>: View {
    @ViewBuilder var source: () -> Source
    @Environment(AnalysisController.self) private var controller
    @Environment(TargetStore.self) private var targets

    var body: some View {
        HStack(alignment: .top, spacing: 36) {
            source().frame(width: 260)
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Write video prompts for")
                        .font(.title2.weight(.semibold))
                    Text("Choose the video generators you use. Each gets a prompt in its own style.")
                        .foregroundStyle(.secondary)
                }
                TargetChipsView(video: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        ResultsSection(kind: .video)
    }
}
