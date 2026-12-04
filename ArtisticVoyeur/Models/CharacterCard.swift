import Foundation

/// The generated fields of a character card.
enum CardField: String, CaseIterable, Identifiable, Codable, Sendable {
    case name, bio, scenario, personality, firstMessage

    var id: String { rawValue }

    var title: String {
        switch self {
        case .name: "Character Name"
        case .bio: "Character Bio"
        case .scenario: "Scenario"
        case .personality: "Personality"
        case .firstMessage: "First Message"
        }
    }

    var subtitle: String? {
        switch self {
        case .firstMessage: "Descriptive opening in 2nd person"
        case .bio: "Appearance includes the selected and custom traits"
        default: nil
        }
    }

    /// Key in the generation JSON.
    var jsonKey: String {
        switch self {
        case .name: "names"
        case .bio: "bios"
        case .scenario: "scenarios"
        case .personality: "personalities"
        case .firstMessage: "first_messages"
        }
    }
}

/// Three options for one field, the chosen one, and the (editable) final text.
struct CardFieldState: Codable, Hashable, Sendable {
    var options: [String] = []
    var selected: Int?
    var text: String = ""
}

/// A roleplay character card being built from the current image (Character Card V2 on export).
struct CharacterCard: Codable, Hashable, Sendable {
    /// Names of library traits ticked for the bio.
    var includedTraits: [String] = []
    /// Free-text traits that must stay consistent ("platinum blond slicked-back hair").
    var customTraits: [String] = []
    var nameHint: String = ""
    var scenarioHint: String = ""
    var fields: [String: CardFieldState] = [:]
    var tags: [String] = []
    var exampleDialogue: String = ""
    var creator: String = ""
    var cropToPortrait: Bool = false

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        includedTraits = try c.decodeIfPresent([String].self, forKey: .includedTraits) ?? []
        customTraits = try c.decodeIfPresent([String].self, forKey: .customTraits) ?? []
        nameHint = try c.decodeIfPresent(String.self, forKey: .nameHint) ?? ""
        scenarioHint = try c.decodeIfPresent(String.self, forKey: .scenarioHint) ?? ""
        fields = try c.decodeIfPresent([String: CardFieldState].self, forKey: .fields) ?? [:]
        tags = try c.decodeIfPresent([String].self, forKey: .tags) ?? []
        exampleDialogue = try c.decodeIfPresent(String.self, forKey: .exampleDialogue) ?? ""
        creator = try c.decodeIfPresent(String.self, forKey: .creator) ?? ""
        cropToPortrait = try c.decodeIfPresent(Bool.self, forKey: .cropToPortrait) ?? false
    }

    subscript(field: CardField) -> CardFieldState {
        get { fields[field.rawValue] ?? CardFieldState() }
        set { fields[field.rawValue] = newValue }
    }

    func text(_ field: CardField) -> String { self[field].text.trimmingCharacters(in: .whitespacesAndNewlines) }

    var hasGenerated: Bool { CardField.allCases.contains { !self[$0].options.isEmpty || !self[$0].text.isEmpty } }

    var isEmpty: Bool { self == CharacterCard() }

    /// Replaces a field's options and selects the first.
    mutating func setOptions(_ options: [String], for field: CardField) {
        var state = self[field]
        state.options = options
        state.selected = options.isEmpty ? nil : 0
        state.text = options.first ?? state.text
        self[field] = state
    }

    mutating func select(_ index: Int, for field: CardField) {
        var state = self[field]
        guard state.options.indices.contains(index) else { return }
        state.selected = index
        state.text = state.options[index]
        self[field] = state
    }

    // MARK: Character Card V2

    /// The chara_card_v2 JSON object.
    func v2JSON() -> [String: Any] {
        let first = self[.firstMessage]
        let alternates = first.options.enumerated()
            .filter { $0.offset != first.selected && $0.element.trimmingCharacters(in: .whitespacesAndNewlines) != text(.firstMessage) }
            .map(\.element)
        let data: [String: Any] = [
            "name": text(.name),
            "description": text(.bio),
            "personality": text(.personality),
            "scenario": text(.scenario),
            "first_mes": text(.firstMessage),
            "mes_example": exampleDialogue,
            "creator_notes": "Made with Artistic Voyeur.",
            "system_prompt": "",
            "post_history_instructions": "",
            "alternate_greetings": alternates,
            "tags": tags,
            "creator": creator,
            "character_version": "1.0",
            "extensions": [
                "artistic_voyeur": [
                    "included_traits": includedTraits,
                    "custom_traits": customTraits,
                    "name_hint": nameHint,
                    "scenario_hint": scenarioHint,
                ],
            ],
            "character_book": NSNull(),
        ]
        return ["spec": "chara_card_v2", "spec_version": "2.0", "data": data]
    }

    /// Builds a card from a V2 (or V1/V3-style) JSON object, e.g. from an imported PNG.
    static func fromCardJSON(_ json: [String: Any]) -> CharacterCard {
        let data = json["data"] as? [String: Any] ?? json
        func s(_ key: String) -> String { (data[key] as? String) ?? "" }
        var card = CharacterCard()
        card[.name] = CardFieldState(text: s("name"))
        card[.bio] = CardFieldState(text: s("description"))
        card[.personality] = CardFieldState(text: s("personality"))
        card[.scenario] = CardFieldState(text: s("scenario"))
        let alternates = (data["alternate_greetings"] as? [String]) ?? []
        let first = s("first_mes")
        card[.firstMessage] = CardFieldState(options: first.isEmpty ? alternates : [first] + alternates,
                                             selected: first.isEmpty ? nil : 0, text: first)
        card.exampleDialogue = s("mes_example")
        card.tags = (data["tags"] as? [String]) ?? []
        card.creator = s("creator")
        if let ours = (data["extensions"] as? [String: Any])?["artistic_voyeur"] as? [String: Any] {
            card.includedTraits = ours["included_traits"] as? [String] ?? []
            card.customTraits = ours["custom_traits"] as? [String] ?? []
            card.nameHint = ours["name_hint"] as? String ?? ""
            card.scenarioHint = ours["scenario_hint"] as? String ?? ""
        }
        return card
    }
}
