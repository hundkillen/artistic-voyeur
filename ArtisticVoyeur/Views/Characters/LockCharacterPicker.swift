import SwiftUI

/// "Character: None ▾" under Analyze: lock a saved character so new analyses describe the main person with
/// that character's looks (asked each time unless "Don't ask again this session").
struct LockCharacterPicker: View {
    @Environment(AnalysisController.self) private var controller
    @Environment(CharacterStore.self) private var characters
    @State private var showingCharacters = false

    var body: some View {
        let locked = controller.lockedCharacter
        HStack(spacing: 8) {
            Menu {
                Button {
                    controller.lockedCharacterID = nil
                    controller.alwaysUseLockedCharacter = false
                } label: {
                    if locked == nil { Label("None", systemImage: "checkmark") } else { Text("None") }
                }
                if !characters.characters.isEmpty { Divider() }
                ForEach(characters.characters) { character in
                    Button {
                        controller.lockedCharacterID = character.id
                        controller.alwaysUseLockedCharacter = false
                    } label: {
                        if character.id == locked?.id { Label(character.name, systemImage: "checkmark") } else { Text(character.name) }
                    }
                }
                Divider()
                Button("Manage Characters…") { showingCharacters = true }
            } label: {
                HStack(spacing: 6) {
                    if let locked {
                        CharacterAvatar(character: locked, size: 18)
                        Text("Character: \(locked.name)")
                    } else {
                        Image(systemName: "person.crop.square")
                        Text("Character: None")
                    }
                }
            }
            .menuStyle(.button)
            .buttonStyle(.glass)
            .tint(locked == nil ? nil : .teal)
            .fixedSize()
            .help(locked == nil
                  ? "Lock a saved character: new analyses describe the main person with its looks"
                  : "Analyses ask whether to use \(locked!.name) for the main person")
            if locked != nil, controller.alwaysUseLockedCharacter {
                Label("Always", systemImage: "lock.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.teal)
                    .help("Used on every analysis this session without asking")
            }
            Spacer(minLength: 0)
        }
        .font(.callout)
        .sheet(isPresented: $showingCharacters) { CharactersSheet() }
    }
}

/// Asked before analyzing with a locked character.
struct CharacterQuestionSheet: View {
    let question: AnalysisController.CharacterQuestion
    @Environment(AnalysisController.self) private var controller
    @State private var dontAskAgain = false

    var body: some View {
        VStack(spacing: 16) {
            CharacterAvatar(character: question.character, size: 64)
            VStack(spacing: 6) {
                Text("Use \(question.character.name) for the person in this image?")
                    .font(.title3.weight(.semibold))
                    .multilineTextAlignment(.center)
                Text("The main person gets \(question.character.name)'s face, hair, skin and build. Pose, expression, \(question.character.keepOutfit && !question.character.outfit.isEmpty ? "" : "clothing, ")setting, light and camera come from the image.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Toggle("Don't ask again this session", isOn: $dontAskAgain)
                .toggleStyle(.checkbox)
            HStack(spacing: 10) {
                Button("Analyze As Is") {
                    controller.answerCharacterQuestion(use: false, dontAskAgain: dontAskAgain)
                }
                .buttonStyle(.glass)
                .keyboardShortcut(.cancelAction)
                Button("Use \(question.character.name)") {
                    controller.answerCharacterQuestion(use: true, dontAskAgain: dontAskAgain)
                }
                .buttonStyle(.glassProminent)
                .keyboardShortcut(.defaultAction)
            }
            .controlSize(.large)
        }
        .padding(28)
        .frame(width: 420)
    }
}
