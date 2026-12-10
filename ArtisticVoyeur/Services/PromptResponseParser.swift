import Foundation

/// Turns the model's reply into prompt results, tolerating code fences, extra prose,
/// a wrapping object, and small naming differences.
enum PromptResponseParser {
    static func parse(_ text: String, targets: [GeneratorTarget]) throws -> [PromptResult] {
        guard let items = jsonItems(in: text) else {
            // A plain-text reply is still usable when only one target was asked for.
            let plain = stripFences(text)
            if targets.count == 1, !plain.isEmpty, !plain.hasPrefix("[") && !plain.hasPrefix("{") {
                return [PromptResult(targetName: targets[0].name, prompt: plain)]
            }
            throw unreadable(text)
        }

        var results: [PromptResult] = []
        for (index, item) in items.enumerated() {
            guard let prompt = string(item, ["prompt", "positive_prompt", "text"]), !prompt.isEmpty else { continue }
            let rawName = string(item, ["target", "name", "generator", "model"])
            let name = canonicalName(rawName, targets: targets)
                ?? (index < targets.count ? targets[index].name : rawName ?? "Prompt \(index + 1)")
            let negative = string(item, ["negative_prompt", "negativePrompt", "negative"])
            results.append(PromptResult(targetName: name, prompt: prompt, negativePrompt: negative?.isEmpty == false ? negative : nil))
        }
        guard !results.isEmpty else { throw unreadable(text) }
        // Negative prompts list what to avoid, so only the prompts themselves are checked.
        try ContentGuard.check(results.map(\.prompt))

        // Keep the order of the targets list.
        let order = Dictionary(targets.enumerated().map { ($1.name, $0) }, uniquingKeysWith: { a, _ in a })
        return results.sorted { (order[$0.targetName] ?? .max) < (order[$1.targetName] ?? .max) }
    }

    /// Reads an assistant chat reply: {"reply", "changes": [...]}. Plain text counts as a reply with no changes.
    static func parseChat(_ text: String, targets: [GeneratorTarget]) -> (reply: String, changes: [PromptResult]) {
        let cleaned = stripFences(text)
        var candidates = [cleaned]
        if let start = cleaned.firstIndex(of: "{"), let end = cleaned.lastIndex(of: "}"), start < end {
            candidates.append(String(cleaned[start...end]))
        }
        for candidate in candidates {
            guard let data = candidate.data(using: .utf8),
                  let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
            else { continue }
            let reply = string(object, ["reply", "message", "answer"]) ?? ""
            var changes: [PromptResult] = []
            var stopped: String?
            for item in object["changes"] as? [[String: Any]] ?? [] {
                guard let prompt = string(item, ["prompt"]), !prompt.isEmpty,
                      let name = canonicalName(string(item, ["target", "name"]), targets: targets)
                else { continue }
                let negative = string(item, ["negative_prompt", "negativePrompt", "negative"])
                if let reason = ContentGuard.problem(in: prompt) {
                    stopped = reason
                    continue
                }
                changes.append(PromptResult(targetName: name, prompt: prompt, negativePrompt: negative?.isEmpty == false ? negative : nil))
            }
            if !reply.isEmpty || !changes.isEmpty || stopped != nil {
                let note = stopped.map { "\n\n(A change was stopped on this Mac: \($0). Sexual or nude prompts may only show adults, 21+.)" } ?? ""
                return ((reply.isEmpty ? "Done." : reply) + note, changes)
            }
        }
        return (cleaned.isEmpty ? "Sorry, I didn't get an answer. Try again?" : cleaned, [])
    }

    /// A JSON object from a reply (tolerating fences and surrounding text).
    static func jsonObject(in text: String) -> [String: Any]? {
        let cleaned = stripFences(text)
        var candidates = [cleaned]
        if let start = cleaned.firstIndex(of: "{"), let end = cleaned.lastIndex(of: "}"), start < end {
            candidates.append(String(cleaned[start...end]))
        }
        for candidate in candidates {
            if let data = candidate.data(using: .utf8),
               let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] {
                return object
            }
        }
        return nil
    }

    /// Throws `CardRefusal` when the model declined because the subject may be a minor.
    static func checkCardRefusal(_ object: [String: Any]) throws {
        if let refusal = object["refusal"] as? String, !refusal.isEmpty { throw CardRefusal() }
    }

    static func stringArray(_ value: Any?) -> [String] {
        (value as? [Any] ?? []).compactMap { ($0 as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    }

    /// Reads a drafted mod: {"name", "icon", "color", "summary", "category", "rules"}.
    static func parseModDraft(_ text: String) throws -> QuickMod {
        let cleaned = stripFences(text)
        var candidates = [cleaned]
        if let start = cleaned.firstIndex(of: "{"), let end = cleaned.lastIndex(of: "}"), start < end {
            candidates.append(String(cleaned[start...end]))
        }
        for candidate in candidates {
            guard let data = candidate.data(using: .utf8),
                  let json = try? JSONSerialization.jsonObject(with: data)
            else { continue }
            let object = (json as? [String: Any]) ?? (json as? [[String: Any]])?.first ?? [:]
            guard let rules = string(object, ["rules", "instructions"]), !rules.isEmpty else { continue }
            let color = string(object, ["color", "colour"])?.lowercased() ?? "purple"
            var mod = QuickMod(
                name: string(object, ["name", "title"]).flatMap { $0.isEmpty ? nil : $0 } ?? "New Mod",
                icon: string(object, ["icon", "symbol", "emoji"]).flatMap { $0.isEmpty ? nil : $0 } ?? "wand.and.stars",
                colorName: QuickMod.colorChoices.contains { $0.name == color } ? color : "purple",
                rules: rules,
                summary: string(object, ["summary", "description"]) ?? "",
                category: string(object, ["category"]) ?? ""
            )
            // Variants to pick from: a mod with options asks each time.
            mod.options = options(in: object["options"] ?? object["variants"])
            if mod.hasOptions { mod.askMode = .always }
            try ContentGuard.check([mod.name + "\n" + mod.summary + "\n" + mod.rules + "\n" + mod.options.joined(separator: "\n")])
            return mod
        }
        throw unreadable(text)
    }

    /// A revised mod: {"mod": {...}, "note": "..."} (or the mod object alone). Fields left out keep `base`'s
    /// values; the id, rating and use count always stay.
    static func parseModRevision(_ text: String, base: QuickMod) throws -> (mod: QuickMod, note: String?) {
        guard let outer = jsonObject(in: text) else { throw unreadable(text) }
        let object = (outer["mod"] as? [String: Any]) ?? outer
        let note = (outer["note"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        var mod = base
        if let value = string(object, ["name", "title"]), !value.isEmpty { mod.name = value }
        if let value = string(object, ["icon", "symbol", "emoji"]), !value.isEmpty { mod.icon = value }
        if let value = string(object, ["color", "colour"])?.lowercased(), QuickMod.colorChoices.contains(where: { $0.name == value }) {
            mod.colorName = value
        }
        if let value = string(object, ["summary", "description"]) { mod.summary = value }
        if let value = string(object, ["rules", "instructions"]), !value.isEmpty { mod.rules = value }
        if object["options"] != nil || object["variants"] != nil { mod.options = options(in: object["options"] ?? object["variants"]) }
        if let value = object["allowCustomOption"] as? Bool { mod.allowCustomOption = value }
        if let value = object["allowsMultiple"] as? Bool { mod.allowsMultiple = value }
        if let value = object["changesPose"] as? Bool { mod.changesPose = value }
        if let value = object["aspects"] as? [String] {
            mod.aspects = value.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        }
        if let value = string(object, ["askMode"]).flatMap({ ModAskMode(rawValue: $0.lowercased()) }) { mod.askMode = value }
        if let value = (object["strength"] as? NSNumber)?.intValue ?? string(object, ["strength"]).flatMap({ Int($0) }) {
            mod.strength = min(max(value, 1), 5)
        }
        if let value = string(object, ["speed"])?.lowercased() {
            mod.speed = ResponseSpeed(rawValue: value)
        }
        if mod.options.isEmpty, mod.askMode == .always, !mod.allowCustomOption { mod.askMode = .auto }
        guard mod.rules.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false else { throw unreadable(text) }
        try ContentGuard.check([mod.name + "\n" + mod.summary + "\n" + mod.rules + "\n" + mod.options.joined(separator: "\n")])
        return (mod, note?.isEmpty == true ? nil : note)
    }

    // MARK: Mod questions

    /// A mod run that asks first: {"question": "...", "options": [...]}. Nil for a normal reply (prompts).
    static func modQuestion(in text: String) -> (question: String, options: [String])? {
        let cleaned = stripFences(text)
        guard !cleaned.hasPrefix("["), let object = jsonObject(in: cleaned),
              let question = (object["question"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !question.isEmpty, object["prompt"] == nil
        else { return nil }
        return (question, options(in: object["options"]))
    }

    /// Short, unique, non-empty option strings (at most 12).
    static func options(in value: Any?) -> [String] {
        var seen = Set<String>()
        return ((value as? [Any]) ?? []).compactMap { item -> String? in
            let text = ((item as? String) ?? (item as? [String: Any])?["label"] as? String ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty, text.count <= 80, seen.insert(text.lowercased()).inserted else { return nil }
            return text
        }.prefix(12).map { $0 }
    }

    // MARK: Helpers

    private static func stripFences(_ text: String) -> String {
        var t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.hasPrefix("```") {
            if let firstNewline = t.firstIndex(of: "\n") { t = String(t[t.index(after: firstNewline)...]) }
            if t.hasSuffix("```") { t = String(t.dropLast(3)) }
        }
        return t.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func jsonItems(in text: String) -> [[String: Any]]? {
        let cleaned = stripFences(text)
        var candidates = [cleaned]
        if let start = cleaned.firstIndex(of: "["), let end = cleaned.lastIndex(of: "]"), start < end {
            candidates.append(String(cleaned[start...end]))
        }
        if let start = cleaned.firstIndex(of: "{"), let end = cleaned.lastIndex(of: "}"), start < end {
            candidates.append(String(cleaned[start...end]))
        }
        for candidate in candidates {
            guard let data = candidate.data(using: .utf8),
                  let json = try? JSONSerialization.jsonObject(with: data)
            else { continue }
            if let items = items(from: json) { return items }
        }
        return nil
    }

    private static func items(from json: Any) -> [[String: Any]]? {
        if let array = json as? [[String: Any]] { return array }
        if let object = json as? [String: Any] {
            if object["prompt"] != nil { return [object] }
            for key in ["prompts", "results", "outputs", "data"] {
                if let array = object[key] as? [[String: Any]] { return array }
            }
            if let array = object.values.first(where: { $0 is [[String: Any]] }) as? [[String: Any]] { return array }
        }
        return nil
    }

    private static func string(_ item: [String: Any], _ keys: [String]) -> String? {
        for key in keys {
            if let value = item[key] as? String {
                return value.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            // Some models return rules or prompts as a list of sentences.
            if let list = item[key] as? [Any] {
                let joined = list.compactMap { $0 as? String }.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { !$0.isEmpty }.joined(separator: " ")
                if !joined.isEmpty { return joined }
            }
        }
        return nil
    }

    /// The error for a reply that couldn't be parsed. A prose reply (no JSON at all, or a {"refusal": …} object)
    /// is shown as the provider declining, with its short reason, instead of a parse error.
    /// The raw reply is kept on this Mac (last-unreadable-reply.txt) to help diagnose.
    static func unreadable(_ text: String) -> ProviderError {
        AppFiles.saveText(text, to: "last-unreadable-reply.txt")
        let cleaned = stripFences(text)
        if let object = jsonObject(in: cleaned), let reason = object["refusal"] as? String ?? object["error"] as? String {
            return .declinedWithReason(shortReason(reason))
        }
        guard !cleaned.isEmpty, !cleaned.contains("{"), !cleaned.contains("[") else { return .unreadableResponse }
        return .declinedWithReason(shortReason(cleaned))
    }

    private static func shortReason(_ text: String) -> String {
        let flat = text.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        return flat.count > 220 ? String(flat.prefix(220)) + "…" : flat
    }

    private static func canonicalName(_ name: String?, targets: [GeneratorTarget]) -> String? {
        guard let name = name?.lowercased(), !name.isEmpty else { return nil }
        if let exact = targets.first(where: { $0.name.lowercased() == name }) { return exact.name }
        return targets.first { $0.name.lowercased().contains(name) || name.contains($0.name.lowercased()) }?.name
    }
}

/// The model won't make this character (the subject may be under 18).
struct CardRefusal: LocalizedError {
    var errorDescription: String? { "This character can't be made" }
    var recoverySuggestion: String? { "Character cards are only for adult characters. Try a different image." }
}
