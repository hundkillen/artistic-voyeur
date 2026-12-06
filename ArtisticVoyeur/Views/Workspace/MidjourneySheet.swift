import AppKit
import SwiftUI

/// Midjourney parameters and a live preview of the /imagine command.
struct MidjourneySheet: View {
    let prompt: String
    let negative: String?
    let aspect: String?
    @Environment(\.dismiss) private var dismiss
    @State private var params = MidjourneyParams.load()
    @State private var copied = false

    private var command: String {
        MidjourneyCommand.build(prompt: prompt, negative: negative, aspect: aspect, params: params)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Copy as /imagine").font(.title2.weight(.semibold))
            Form {
                TextField("Version (--v)", text: $params.version, prompt: Text("Midjourney's default"))
                optionalNumber("Stylize (--stylize)", value: $params.stylize, range: 0...1000)
                optionalNumber("Chaos (--chaos)", value: $params.chaos, range: 0...100)
                optionalNumber("Weird (--weird)", value: $params.weird, range: 0...3000)
                Toggle("Raw style (--style raw)", isOn: $params.raw)
                TextField("Extra parameters", text: $params.extra, prompt: Text("e.g. --q 2 --tile"))
            }
            .formStyle(.grouped)
            .scrollDisabled(true)
            .frame(height: 300)

            Text(command)
                .font(.callout.monospaced())
                .textSelection(.enabled)
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.background.opacity(0.6), in: .rect(cornerRadius: 10))
            Text("Parameters already in the prompt are kept. Aspect ratio comes from your image; the negative prompt becomes --no.")
                .font(.caption).foregroundStyle(.secondary)

            HStack {
                Spacer()
                Button("Close") { dismiss() }.keyboardShortcut(.cancelAction)
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(command, forType: .string)
                    copied = true
                    Task { try? await Task.sleep(for: .seconds(0.6)); dismiss() }
                } label: {
                    Label(copied ? "Copied" : "Copy Command", systemImage: copied ? "checkmark" : "doc.on.doc")
                }
                .buttonStyle(.glassProminent)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 560)
        .onChange(of: params) { params.save() }
    }

    private func optionalNumber(_ title: String, value: Binding<Int?>, range: ClosedRange<Int>) -> some View {
        TextField(title, value: Binding(
            get: { value.wrappedValue },
            set: { value.wrappedValue = $0.map { min(max($0, range.lowerBound), range.upperBound) } }
        ), format: .number, prompt: Text("Default"))
    }
}
