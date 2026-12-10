import Foundation

/// One turn in the chat with the assistant ("Tom"), saved with its History entry.
struct ChatMessage: Identifiable, Codable, Hashable, Sendable {
    enum Role: String, Codable, Sendable { case user, assistant }

    var id: UUID = UUID()
    var role: Role
    var text: String
    var date: Date = Date()
    var provider: AIProviderKind?
    /// For assistant replies that changed prompts: the request, and the versions it created (for Undo / Save as Mod).
    var request: String?
    var changedVersionIDs: [UUID] = []
    var changedCardIDs: [UUID] = []
    var undone: Bool = false
    /// Set when its changes were removed with Remove (which keeps later changes): "Removed on this Mac" / "with AI".
    var removedNote: String?
    /// Changes the assistant proposed with tools (mods, targets, …), each waiting for Apply.
    var proposals: [ChatProposal] = []

    init(role: Role, text: String, provider: AIProviderKind? = nil) {
        self.role = role
        self.text = text
        self.provider = provider
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        role = try c.decodeIfPresent(Role.self, forKey: .role) ?? .assistant
        text = try c.decodeIfPresent(String.self, forKey: .text) ?? ""
        date = try c.decodeIfPresent(Date.self, forKey: .date) ?? Date()
        provider = try c.decodeIfPresent(AIProviderKind.self, forKey: .provider)
        request = try c.decodeIfPresent(String.self, forKey: .request)
        changedVersionIDs = try c.decodeIfPresent([UUID].self, forKey: .changedVersionIDs) ?? []
        changedCardIDs = try c.decodeIfPresent([UUID].self, forKey: .changedCardIDs) ?? []
        undone = try c.decodeIfPresent(Bool.self, forKey: .undone) ?? false
        removedNote = try c.decodeIfPresent(String.self, forKey: .removedNote)
        proposals = (try? c.decodeIfPresent([ChatProposal].self, forKey: .proposals)) ?? []
    }

    var changeCount: Int { changedCardIDs.count }
}
