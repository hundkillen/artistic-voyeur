import Foundation

/// Your default Midjourney parameters for "Copy as /imagine" (saved in UserDefaults; empty = leave out).
struct MidjourneyParams: Codable, Equatable {
    var version: String = ""
    var stylize: Int?
    var chaos: Int?
    var weird: Int?
    var raw: Bool = false
    var extra: String = ""

    private static let key = "midjourneyParams"

    static func load() -> MidjourneyParams {
        guard let data = UserDefaults.standard.data(forKey: key),
              let params = try? JSONDecoder().decode(MidjourneyParams.self, from: data) else { return MidjourneyParams() }
        return params
    }

    func save() {
        if let data = try? JSONEncoder().encode(self) { UserDefaults.standard.set(data, forKey: Self.key) }
    }
}

enum MidjourneyCommand {
    /// "/imagine prompt: <prompt> --ar 3:2 --v … --no …". Parameters already in the prompt win; the
    /// negative prompt becomes --no when the prompt has none.
    static func build(prompt: String, negative: String?, aspect: String?, params: MidjourneyParams) -> String {
        var text = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.lowercased().hasPrefix("/imagine") {
            text = String(text.drop { $0 != ":" }.dropFirst()).trimmingCharacters(in: .whitespaces)
        }
        let lower = text.lowercased()
        func has(_ flags: String...) -> Bool { flags.contains { lower.contains("--\($0) ") || lower.hasSuffix("--\($0)") } }

        var add: [String] = []
        if let aspect, !has("ar", "aspect") { add.append("--ar \(aspect)") }
        let version = params.version.trimmingCharacters(in: .whitespaces)
        if !version.isEmpty, !has("v", "version", "niji") { add.append("--v \(version)") }
        if let s = params.stylize, !has("s", "stylize") { add.append("--stylize \(s)") }
        if let c = params.chaos, c > 0, !has("c", "chaos") { add.append("--chaos \(c)") }
        if let w = params.weird, w > 0, !has("w", "weird") { add.append("--weird \(w)") }
        if params.raw, !has("raw"), !lower.contains("--style raw") { add.append("--style raw") }
        if let negative = negative?.trimmingCharacters(in: .whitespacesAndNewlines), !negative.isEmpty, !has("no") {
            add.append("--no \(negative)")
        }
        let extra = params.extra.trimmingCharacters(in: .whitespaces)
        if !extra.isEmpty { add.append(extra) }

        // Parameters go after the prompt text, so put new ones at the very end.
        return (["/imagine prompt: " + text] + add).joined(separator: " ")
    }
}
