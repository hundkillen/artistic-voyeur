import Foundation

/// An image generator the prompts can be tailored to (Midjourney, Flux, …).
/// Targets are plain data so people can add, edit and remove them in Settings.
struct GeneratorTarget: Identifiable, Codable, Hashable, Sendable {
    var id: UUID = UUID()
    var name: String
    var isEnabled: Bool = true
    /// How prompts for this generator should be written. Sent to the model verbatim.
    var styleRules: String
    /// Whether the model should also write a separate negative prompt.
    var usesNegativePrompt: Bool = false
    /// Soft length limit in words (nil = use the known default for this generator, 0 = no limit).
    var wordLimit: Int?

    init(id: UUID = UUID(), name: String, isEnabled: Bool = true, styleRules: String, usesNegativePrompt: Bool = false) {
        self.id = id
        self.name = name
        self.isEnabled = isEnabled
        self.styleRules = styleRules
        self.usesNegativePrompt = usesNegativePrompt
    }

    // Tolerant decoding so older saved files keep loading when fields are added later.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? "Untitled"
        isEnabled = try c.decodeIfPresent(Bool.self, forKey: .isEnabled) ?? true
        styleRules = try c.decodeIfPresent(String.self, forKey: .styleRules) ?? ""
        usesNegativePrompt = try c.decodeIfPresent(Bool.self, forKey: .usesNegativePrompt) ?? false
        wordLimit = try c.decodeIfPresent(Int.self, forKey: .wordLimit)
    }
}

extension GeneratorTarget {
    /// Rough word budgets where a generator's text encoder cuts off: Stable Diffusion's CLIP reads 77 tokens
    /// (about 60 words) per chunk; Flux's T5 encoder reads up to 512 tokens (about 350 words).
    static func knownWordLimit(for name: String) -> Int? {
        let n = name.lowercased()
        if n.contains("stable diffusion") || n.contains("sdxl") { return 60 }
        if n.contains("flux") { return 350 }
        return nil
    }

    /// The limit to warn about, if any.
    var effectiveWordLimit: Int? {
        if let wordLimit { return wordLimit > 0 ? wordLimit : nil }
        return Self.knownWordLimit(for: name)
    }

    static var defaults: [GeneratorTarget] {
        [
            GeneratorTarget(
                name: "Midjourney",
                styleRules: """
                Write one line of comma-separated descriptive phrases, most important first: subject, setting, \
                composition and camera angle, lighting, color palette, mood, style or medium, lens feel. Use vivid, \
                concrete nouns and adjectives rather than full sentences. End with parameters: --ar W:H matching the \
                image's aspect ratio, and --style raw when the image is photographic. If something must be excluded, \
                add --no followed by a short comma-separated list.
                """
            ),
            GeneratorTarget(
                name: "Flux",
                styleRules: """
                Write a natural-language descriptive paragraph (about 80–200 words) in plain prose. Lead with the main \
                subject and action, then the setting, composition and camera angle, lens and depth of field, lighting, \
                color palette, textures and style. Be literal and specific. No keyword lists, weights, negative prompt \
                or parameters.
                """
            ),
            GeneratorTarget(
                name: "Stable Diffusion",
                styleRules: """
                Write comma-separated keyword tags, most important first. Weight the 2–4 most essential elements with \
                (tag:1.2) syntax, using weights between 1.1 and 1.4. Include medium and style tags, subject, \
                composition, lighting, color, camera and lens tags, and quality tags such as "highly detailed, sharp \
                focus". Also write a separate negative prompt listing artifacts, wrong styles and unwanted elements.
                """,
                usesNegativePrompt: true
            ),
            GeneratorTarget(
                name: "Seedream",
                styleRules: """
                Write a clear natural-language description in one or two paragraphs: subject and action first, then \
                environment, composition and camera, lighting, colors, style and medium. Quote any visible text exactly \
                in double quotes and say where it appears. No weights or parameters.
                """
            ),
            GeneratorTarget(
                name: "Grok Imagine",
                styleRules: """
                Write a vivid natural-language paragraph, as if briefing a photographer or illustrator: subject, \
                setting, composition, camera angle, lighting, palette, mood and style. Keep it under about 150 words. \
                No weights, tags or parameters.
                """
            ),
            GeneratorTarget(
                name: "ChatGPT (GPT Image)",
                styleRules: """
                Write a detailed natural-language paragraph, ordered roughly as: scene and background, main subject, \
                key details, then style, composition, camera and lighting. State the orientation and aspect ratio \
                (for example "a wide 16:9 landscape image"). Quote any text that should appear exactly, in double \
                quotes. No weights or parameters.
                """
            ),
            GeneratorTarget(
                name: "Nano Banana / Imagen",
                styleRules: """
                Write a descriptive natural-language paragraph, not a keyword list. Start with the style or medium and \
                the subject, then the setting, composition, camera angle and lens (for example "35mm, shallow depth of \
                field"), lighting and color palette. Use photography terms for photos and art terms for illustrations. \
                Quote any visible text exactly.
                """
            ),
            GeneratorTarget(
                name: "Ideogram",
                styleRules: """
                Write natural language describing the image. Quote any text visible in the image exactly, in double \
                quotes, and describe its placement, typeface style and color. Describe the layout, subject, style, \
                colors and lighting, and mention the aspect ratio. Optionally add a short negative prompt.
                """,
                usesNegativePrompt: true
            ),
        ]
    }
}
