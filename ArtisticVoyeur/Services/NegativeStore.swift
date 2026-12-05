import Foundation
import Observation

/// A saved set of negative-prompt terms ("blurry, watermark, extra fingers").
struct NegativePreset: Identifiable, Codable, Hashable, Sendable {
    var id: UUID = UUID()
    var name: String
    var terms: String
    /// Added automatically to every new negative prompt (targets that use one).
    var autoAdd: Bool = false
}

/// The negative-prompt library, saved to negatives.json.
@MainActor
@Observable
final class NegativeStore {
    static let shared = NegativeStore()
    private static let fileName = "negatives.json"

    static let starters: [NegativePreset] = [
        NegativePreset(name: "Quality fixes",
                       terms: "blurry, lowres, jpeg artifacts, noise, oversaturated, overexposed, watermark, signature, deformed, bad anatomy, extra fingers, missing fingers, fused fingers, extra limbs, distorted face, cross-eyed",
                       autoAdd: true),
        NegativePreset(name: "No text or logos", terms: "text, letters, caption, logo, watermark, signature, username"),
        NegativePreset(name: "Keep it photographic", terms: "cartoon, anime, illustration, painting, drawing, 3d render, cgi, plastic skin, doll-like"),
        NegativePreset(name: "Clean frame", terms: "border, frame, collage, split screen, multiple panels, duplicate subject, cropped head"),
    ]

    var presets: [NegativePreset] {
        didSet { AppFiles.save(presets, to: Self.fileName) }
    }

    private init() {
        presets = AppFiles.load([NegativePreset].self, from: Self.fileName) ?? Self.starters
    }

    var autoTerms: String {
        presets.filter(\.autoAdd).map(\.terms).joined(separator: ", ")
    }

    func add() -> NegativePreset {
        let preset = NegativePreset(name: "New Preset", terms: "")
        presets.append(preset)
        return preset
    }

    func delete(_ id: NegativePreset.ID) { presets.removeAll { $0.id == id } }

    func restoreStarters() {
        for starter in Self.starters where !presets.contains(where: { $0.name == starter.name }) {
            presets.append(starter)
        }
    }

    /// Adds comma-separated terms to a negative prompt, skipping ones already in it (case-insensitive).
    static func merge(_ existing: String?, adding terms: String) -> String {
        let base = (existing ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let have = Set(split(base).map { $0.lowercased() })
        var seen = have
        var extra: [String] = []
        for term in split(terms) where !seen.contains(term.lowercased()) {
            seen.insert(term.lowercased())
            extra.append(term)
        }
        guard !extra.isEmpty else { return base }
        let joined = extra.joined(separator: ", ")
        if base.isEmpty { return joined }
        return base.hasSuffix(",") ? base + " " + joined : base + ", " + joined
    }

    private static func split(_ text: String) -> [String] {
        text.split(whereSeparator: { $0 == "," || $0 == "\n" })
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }
}
