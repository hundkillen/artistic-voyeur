import SwiftUI

/// The sidebar. History arrives in a later step; for now it shows the current image.
struct SidebarView: View {
    @Environment(AnalysisController.self) private var controller

    var body: some View {
        List {
            if let image = controller.image {
                Section("Current") {
                    HStack(spacing: 10) {
                        Image(nsImage: image.preview)
                            .resizable()
                            .scaledToFill()
                            .frame(width: 36, height: 36)
                            .clipShape(.rect(cornerRadius: 7))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(image.sourceName ?? "Pasted image")
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Text(controller.results.isEmpty ? "Not analyzed yet" : "\(controller.results.count) prompts")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }

            Section("History") {
                Label {
                    Text("No analyses yet")
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: "clock.arrow.circlepath")
                        .foregroundStyle(.tertiary)
                }
                .font(.callout)
            }
        }
        .listStyle(.sidebar)
    }
}
