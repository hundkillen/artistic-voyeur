import AppKit
import SwiftUI

/// A reusable preset that rewrites prompts by a set of rules ("Black & White", "Golden Hour"…).
struct QuickMod: Identifiable, Codable, Hashable, Sendable {
    var id: UUID = UUID()
    var name: String
    /// An SF Symbol name or an emoji.
    var icon: String = "wand.and.stars"
    /// One of `QuickMod.colorChoices`.
    var colorName: String = "purple"
    /// What the AI should change in each prompt. Sent to the model verbatim.
    var rules: String
    var summary: String = ""
    var category: String = ""
    /// 0 = not rated, otherwise 1 to 5 stars.
    var rating: Int = 0
    /// How often the mod was applied, and when last.
    var useCount: Int = 0
    var lastUsed: Date?

    init(
        id: UUID = UUID(), name: String, icon: String = "wand.and.stars", colorName: String = "purple",
        rules: String, summary: String = "", category: String = ""
    ) {
        self.id = id
        self.name = name
        self.icon = icon
        self.colorName = colorName
        self.rules = rules
        self.summary = summary
        self.category = category
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? "Untitled"
        icon = try c.decodeIfPresent(String.self, forKey: .icon) ?? "wand.and.stars"
        colorName = try c.decodeIfPresent(String.self, forKey: .colorName) ?? "purple"
        rules = try c.decodeIfPresent(String.self, forKey: .rules) ?? ""
        summary = try c.decodeIfPresent(String.self, forKey: .summary) ?? ""
        category = try c.decodeIfPresent(String.self, forKey: .category) ?? ""
        rating = min(max(try c.decodeIfPresent(Int.self, forKey: .rating) ?? 0, 0), 5)
        useCount = try c.decodeIfPresent(Int.self, forKey: .useCount) ?? 0
        lastUsed = try c.decodeIfPresent(Date.self, forKey: .lastUsed)
    }
}

// MARK: Appearance

extension QuickMod {
    static let colorChoices: [(name: String, color: Color)] = [
        ("purple", .purple), ("indigo", .indigo), ("blue", .blue), ("teal", .teal), ("green", .green),
        ("yellow", .yellow), ("orange", .orange), ("red", .red), ("pink", .pink), ("gray", .gray),
    ]

    var color: Color {
        Self.colorChoices.first { $0.name == colorName }?.color ?? .purple
    }

    var iconIsSymbol: Bool { NSImage(systemSymbolName: icon, accessibilityDescription: nil) != nil }

    /// Symbols offered in the icon picker (emoji can be typed instead).
    static let symbolChoices = [
        "wand.and.stars", "sparkles", "film", "camera.aperture", "camera.filters", "sun.max", "sunset",
        "moon.stars", "cloud.rain", "snowflake", "leaf", "flame", "drop", "paintbrush.pointed", "paintpalette",
        "pencil.and.scribble", "theatermask.and.paintbrush", "person.crop.square", "eye", "heart", "bolt",
        "building.2", "tree", "mountain.2", "water.waves", "circle.lefthalf.filled", "star", "lightbulb",
    ]
}

/// The icon of a mod: SF Symbol or emoji.
struct ModIcon: View {
    let mod: QuickMod

    var body: some View {
        if mod.iconIsSymbol {
            Image(systemName: mod.icon)
        } else {
            Text(mod.icon.isEmpty ? "✨" : String(mod.icon.prefix(2)))
        }
    }
}

// MARK: Starter mods

extension QuickMod {
    static var defaults: [QuickMod] {
        [
            QuickMod(
                name: "Cinematic", icon: "film", colorName: "indigo",
                rules: """
                Make it read like a still from a high-budget film: anamorphic widescreen framing feel, motivated \
                dramatic lighting, shallow depth of field, subtle film grain and a teal-and-orange color grade. Keep \
                the subject, pose and composition.
                """,
                summary: "Big-screen lighting, depth and color grade.", category: "Look"
            ),
            QuickMod(
                name: "Black & White", icon: "circle.lefthalf.filled", colorName: "gray",
                rules: """
                Convert to a black and white photograph. Replace every color description with monochrome tones \
                (e.g. "deep charcoal", "silvery highlights"), remove all color words, and emphasize contrast, \
                texture, light and shadow. Add "black and white photograph". Keep the subject and composition.
                """,
                summary: "Monochrome tones, contrast and texture.", category: "Color"
            ),
            QuickMod(
                name: "Golden Hour", icon: "sunset", colorName: "orange",
                rules: """
                Change the lighting to warm, low golden-hour sunlight from the side or behind: long soft shadows, \
                glowing rim light, gentle lens flare and a warm amber palette. Replace any conflicting lighting. Keep \
                everything else.
                """,
                summary: "Warm, low sunlight with glowing rim light.", category: "Light"
            ),
            QuickMod(
                name: "35mm Film Grain", icon: "camera.aperture", colorName: "yellow",
                rules: """
                Make it look shot on 35mm analog film such as Kodak Portra 400: natural grain, slightly lifted blacks, \
                soft highlight roll-off, gentle color shifts and small authentic imperfections. Remove anything that \
                sounds digital or hyper-sharp.
                """,
                summary: "Analog grain and soft film color.", category: "Look"
            ),
            QuickMod(
                name: "Studio Portrait", icon: "person.crop.square", colorName: "blue",
                rules: """
                Move the subject into a professional photo studio: seamless backdrop, softbox key light with fill and \
                hair light, crisp focus on the eyes, 85mm portrait lens look. Replace the original background and \
                lighting. Keep the subject's appearance, pose and wardrobe.
                """,
                summary: "Clean backdrop and flattering studio light.", category: "Setting"
            ),
            QuickMod(
                name: "Anime", icon: "sparkles", colorName: "pink",
                rules: """
                Restyle as modern high-quality anime key art: clean line art, cel shading, expressive eyes, vibrant \
                colors and a detailed painted background. Remove photographic and camera terms that conflict. Keep \
                the composition and subject.
                """,
                summary: "Anime key art with cel shading.", category: "Style"
            ),
            QuickMod(
                name: "Oil Painting", icon: "paintbrush.pointed", colorName: "red",
                rules: """
                Restyle as a classical oil painting: visible brushstrokes, rich layered pigments, canvas texture and \
                painterly chiaroscuro in the manner of the old masters. Remove photographic and camera terms that \
                conflict. Keep the composition and subject.
                """,
                summary: "Old-master brushwork and pigment.", category: "Style"
            ),
            QuickMod(
                name: "Night Neon", icon: "moon.stars", colorName: "teal",
                rules: """
                Set the scene at night lit by neon signs: saturated magenta and cyan glow, reflections on wet \
                surfaces, deep shadows, light haze and an urban cyberpunk mood. Replace daylight and conflicting \
                lighting. Keep the subject and pose.
                """,
                summary: "Night scene glowing with neon.", category: "Light"
            ),
        ]
    }
}
