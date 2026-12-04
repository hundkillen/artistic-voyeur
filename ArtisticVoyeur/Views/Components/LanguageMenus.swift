import SwiftUI

/// A compact menu for choosing a language, with "Other…" for anything not in the list.
struct LanguagePickerMenu: View {
    @Binding var selection: String
    var label: String = "Language"
    @State private var showingOther = false
    @State private var otherText = ""

    var body: some View {
        Menu {
            ForEach(Languages.common, id: \.self) { language in
                Toggle(language, isOn: Binding(get: { selection == language }, set: { _ in selection = language }))
            }
            if !Languages.common.contains(selection) {
                Toggle(selection, isOn: .constant(true))
            }
            Divider()
            Button("Other…") { otherText = ""; showingOther = true }
        } label: {
            Label("\(label): \(selection)", systemImage: "globe")
        }
        .fixedSize()
        .alert("Other language", isPresented: $showingOther) {
            TextField("Language", text: $otherText)
            Button("Use") {
                let trimmed = otherText.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty { selection = trimmed }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Type any language, e.g. Íslenska or Ukrainian.")
        }
    }
}

/// "Translate to… ▾": pick a language to translate into right away.
struct TranslateMenu: View {
    var title: String = "Translate to…"
    var iconOnly = false
    var note: String?
    var onPick: (String) -> Void
    @State private var showingOther = false
    @State private var otherText = ""

    var body: some View {
        Menu {
            if let note {
                Text(note)
                Divider()
            }
            ForEach(Languages.common, id: \.self) { language in
                Button(language) { onPick(language) }
            }
            Divider()
            Button("Other…") { otherText = ""; showingOther = true }
        } label: {
            if iconOnly {
                Image(systemName: "globe")
            } else {
                Label(title, systemImage: "globe")
            }
        }
        .fixedSize()
        .help(title)
        .alert("Translate to another language", isPresented: $showingOther) {
            TextField("Language", text: $otherText)
            Button("Translate") {
                let trimmed = otherText.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty { onPick(trimmed) }
            }
            Button("Cancel", role: .cancel) {}
        }
    }
}
