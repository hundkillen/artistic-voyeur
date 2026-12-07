import Foundation

/// A change the assistant proposed with a tool. Nothing happens until the user clicks Apply on its card.
struct ChatProposal: Identifiable, Codable, Hashable, Sendable {
    enum State: String, Codable, Sendable { case pending, applied, cancelled, undone, failed }

    var id = UUID()
    var action: ChatAction
    var state: State = .pending
    /// The ChangeLog entry once applied (undo works for this launch).
    var changeID: UUID?
    /// Why applying failed, when it did.
    var problem: String?
}

/// What a proposal does. Each case carries the values to apply; undo data is captured when it's applied.
enum ChatAction: Codable, Hashable, Sendable {
    case createMod(QuickMod, tabIDs: [UUID])
    case editMod(before: QuickMod, after: QuickMod)
    case deleteMod(QuickMod)
    /// `position` is 1-based in My Order; nil leaves it.
    case arrangeMod(modID: UUID, name: String, position: Int?, addTabs: [UUID], removeTabs: [UUID])
    case createTab(ModTab)
    case setSpeed(provider: AIProviderKind, from: ResponseSpeed, to: ResponseSpeed)
    case setTarget(id: UUID, name: String, enabled: Bool)
    case createNegative(NegativePreset)
    case editNegative(before: NegativePreset, after: NegativePreset)
    case deleteNegative(NegativePreset)
    case createCharacter(SavedCharacter)
    case editCharacter(before: SavedCharacter, after: SavedCharacter)
    case deleteCharacter(SavedCharacter)

    var isDestructive: Bool {
        switch self {
        case .deleteMod, .deleteNegative, .deleteCharacter: true
        default: false
        }
    }

    var title: String {
        switch self {
        case .createMod(let mod, _): "New mod “\(mod.name)”"
        case .editMod(let before, _): "Edit mod “\(before.name)”"
        case .deleteMod(let mod): "Delete mod “\(mod.name)”"
        case .arrangeMod(_, let name, _, _, _): "Move mod “\(name)”"
        case .createTab(let tab): "New tab “\(tab.name)”"
        case .setSpeed(let provider, _, _): "\(provider.displayName) speed"
        case .setTarget(_, let name, let enabled): "\(enabled ? "Turn on" : "Turn off") target “\(name)”"
        case .createNegative(let preset): "New negative preset “\(preset.name)”"
        case .editNegative(let before, _): "Edit negative preset “\(before.name)”"
        case .deleteNegative(let preset): "Delete negative preset “\(preset.name)”"
        case .createCharacter(let character): "New character “\(character.name)”"
        case .editCharacter(let before, _): "Edit character “\(before.name)”"
        case .deleteCharacter(let character): "Delete character “\(character.name)”"
        }
    }

    var symbol: String {
        switch self {
        case .createMod, .createTab, .createNegative, .createCharacter: "plus.circle.fill"
        case .editMod, .editNegative, .editCharacter: "pencil.circle.fill"
        case .deleteMod, .deleteNegative, .deleteCharacter: "trash.circle.fill"
        case .arrangeMod: "arrow.up.arrow.down.circle.fill"
        case .setSpeed: "gauge.with.dots.needle.50percent"
        case .setTarget(_, _, let enabled): enabled ? "checkmark.circle.fill" : "minus.circle.fill"
        }
    }
}
