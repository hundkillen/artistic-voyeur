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
    /// How hard the mod is applied, 1 (a hint) to 5 (all the way). 3 = as written.
    var strength: Int = 3
    /// The mod's own speed; nil follows the speed picked under Analyze.
    var speed: ResponseSpeed?
    /// Variants to pick from each time (e.g. cartoon styles). Empty = an ordinary mod.
    var options: [String] = []
    /// Offer a free-text field next to the options.
    var allowCustomOption = true
    /// When to ask which variant (or anything else the AI needs to know).
    var askMode: ModAskMode = .auto
    /// The variant picked last time, offered first.
    var lastChoice: String?
    /// Several variants can be picked at once (checkboxes) and are applied together.
    var allowsMultiple = false
    /// The variants picked last time in a multi-pick, offered pre-ticked.
    var lastChoices: [String] = []
    /// Which prompts the mod is for: image prompts (Mods tab), video prompts (Video tab) or both.
    var kind: ModKind = .image
    /// The mod may replace the subject's pose and action (otherwise rewrites keep the pose as it is).
    var changesPose = false
    /// The aspects the mod changes ("Changes only"); everything else in a prompt is locked. Empty = no lock
    /// (mods written by hand or made before this existed).
    var aspects: [String] = []
    /// Set for photographer and style mods: what was researched, with sources.
    var profile: StyleProfile?

    /// A profile mod that hasn't been researched or written yet.
    var needsResearch: Bool {
        profile != nil && rules.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// The name used in rewrite instructions: never a photographer's or style's name.
    var promptLabel: String {
        guard let profile else { return name }
        return profile.kind == .photographer ? "Photographer look" : "Visual style"
    }

    /// The rules as sent to the rewriting AI (profiles: technique and aesthetics only).
    var promptRules: String {
        let text = rules.trimmingCharacters(in: .whitespacesAndNewlines)
        return profile == nil ? text : StyleProfile.technicalOnly(text)
    }

    init(
        id: UUID = UUID(), name: String, icon: String = "wand.and.stars", colorName: String = "purple",
        rules: String, summary: String = "", category: String = "", kind: ModKind = .image
    ) {
        self.kind = kind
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
        strength = min(max(try c.decodeIfPresent(Int.self, forKey: .strength) ?? 3, 1), 5)
        speed = try? c.decodeIfPresent(ResponseSpeed.self, forKey: .speed)
        options = (try? c.decodeIfPresent([String].self, forKey: .options)) ?? []
        allowCustomOption = (try? c.decodeIfPresent(Bool.self, forKey: .allowCustomOption)) ?? true
        askMode = (try? c.decodeIfPresent(ModAskMode.self, forKey: .askMode)) ?? .auto
        lastChoice = try? c.decodeIfPresent(String.self, forKey: .lastChoice)
        allowsMultiple = (try? c.decodeIfPresent(Bool.self, forKey: .allowsMultiple)) ?? false
        lastChoices = (try? c.decodeIfPresent([String].self, forKey: .lastChoices)) ?? []
        // Mods saved before video mods existed are image mods.
        kind = (try? c.decodeIfPresent(ModKind.self, forKey: .kind)) ?? .image
        changesPose = (try? c.decodeIfPresent(Bool.self, forKey: .changesPose)) ?? false
        aspects = (try? c.decodeIfPresent([String].self, forKey: .aspects)) ?? []
        profile = try? c.decodeIfPresent(StyleProfile.self, forKey: .profile)
    }
}

// MARK: Kind

/// Whether a mod is for still-image prompts, video prompts or both.
enum ModKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case image, video, both

    var id: String { rawValue }
    var title: String {
        switch self {
        case .image: "Images"
        case .video: "Video"
        case .both: "Both"
        }
    }
    var symbol: String {
        switch self {
        case .image: "photo"
        case .video: "film"
        case .both: "photo.on.rectangle"
        }
    }

    /// Shown for (and applied to) prompts of this kind.
    func fits(_ cards: AnalysisController.CardKind) -> Bool {
        switch self {
        case .both: true
        case .image: cards == .image
        case .video: cards == .video
        }
    }
}

// MARK: Choices

/// When a mod asks which variant to use.
enum ModAskMode: String, Codable, CaseIterable, Identifiable, Sendable {
    /// Always ask before applying (needs options).
    case always
    /// The AI asks only when the answer really changes the result and can't be inferred.
    case auto
    /// Never ask; the AI picks.
    case never

    var id: String { rawValue }
    var title: String {
        switch self {
        case .always: "Always"
        case .auto: "When Needed"
        case .never: "Never"
        }
    }
}

extension QuickMod {
    var hasOptions: Bool { !options.isEmpty }

    /// Asks before applying: an "Always" mod with options.
    var asksFirst: Bool { askMode == .always && (hasOptions || allowCustomOption) }

    /// A copy with several variants decided (multi-pick). Empty = let the AI choose; one = like `with(choice:)`.
    func with(choices: [String]) -> QuickMod {
        var seen = Set<String>()
        let picked = choices.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }
        guard picked.count > 1 else { return with(choice: picked.first) }
        var copy = self
        copy.askMode = .never
        copy.rules += "\n\nSelected variants: \(picked.joined(separator: "; ")). Apply ALL of them together in one result, "
            + "woven in naturally. If two of them truly contradict each other, keep the one that fits the image best."
        copy.options = []
        copy.name = "\(name) (\(picked.joined(separator: " + ")))"
        return copy
    }

    /// A copy with the variant decided: `choice` nil means "let the AI choose". It won't ask again.
    func with(choice: String?) -> QuickMod {
        var copy = self
        copy.askMode = .never
        if let choice = choice?.trimmingCharacters(in: .whitespacesAndNewlines), !choice.isEmpty {
            copy.rules += "\n\nSelected variant: \(choice). Apply the rules using exactly this variant."
            copy.options = []
            copy.name = "\(name) (\(choice))"
        }
        return copy
    }
}

// MARK: Strength

extension QuickMod {
    static func strengthName(_ value: Int) -> String {
        switch value {
        case 1: "Hint"
        case 2: "Light"
        case 4: "Strong"
        case 5: "Max"
        default: "Normal"
        }
    }

    /// Tiny marker for the chip ("−−" … "++"); empty at normal strength.
    var strengthMark: String {
        switch strength {
        case 1: "−−"
        case 2: "−"
        case 4: "+"
        case 5: "++"
        default: ""
        }
    }

    /// How the AI should dose the mod.
    var strengthInstruction: String {
        switch strength {
        case 1: "Strength 1 of 5 (hint): apply it very lightly, a subtle touch; change as little as possible."
        case 2: "Strength 2 of 5 (light): apply it gently; keep most of the original character."
        case 4: "Strength 4 of 5 (strong): apply it strongly and clearly; let it dominate where it applies."
        case 5: "Strength 5 of 5 (max): apply it to the fullest, as intensely and completely as possible."
        default: "Strength 3 of 5 (normal): apply it as written."
        }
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
    /// A fixed size for a thumbnail; nil = text size (also works in menus).
    var size: CGFloat?

    var body: some View {
        if let thumbnail = ModThumbnails.shared.image(for: mod.id) {
            if let size {
                Image(nsImage: thumbnail)
                    .resizable()
                    .scaledToFill()
                    .frame(width: size, height: size)
                    .clipShape(.circle)
            } else {
                Image(nsImage: ModThumbnails.round(thumbnail, points: 18))
            }
        } else if mod.iconIsSymbol {
            Image(systemName: mod.icon)
        } else {
            Text(mod.icon.isEmpty ? "✨" : String(mod.icon.prefix(2)))
        }
    }
}

// MARK: Starter mods

extension QuickMod {
    /// Starter mods for video prompts (camera moves and pacing), in a "Video" tab.
    static var videoStarters: [QuickMod] {
        [
            QuickMod(
                name: "Slow Motion", icon: "tortoise", colorName: "blue",
                rules: """
                Play the action in smooth slow motion (a high-frame-rate look, roughly 4× slower): describe every \
                movement as slow, fluid and detailed, with hair, fabric, liquid or particles drifting. Keep the \
                subject, all their actions, the setting and the camera.
                """,
                summary: "High-frame-rate slow motion.", category: "Video", kind: .video
            ),
            QuickMod(
                name: "Slow Push In", icon: "arrow.up.forward.and.arrow.down.backward", colorName: "indigo",
                rules: """
                Camera: one slow, steady dolly push-in toward the subject over the whole clip, ending noticeably \
                closer. Replace any other camera movement. Keep the subject, actions, setting and look.
                """,
                summary: "A slow dolly move toward the subject.", category: "Video", kind: .video
            ),
            QuickMod(
                name: "Orbit", icon: "arrow.trianglehead.2.clockwise.rotate.90", colorName: "teal",
                rules: """
                Camera: a smooth orbit of about 90 degrees around the subject at a constant distance and height, \
                keeping them centered. Replace any other camera movement. Keep the subject, actions and setting.
                """,
                summary: "The camera circles the subject.", category: "Video", kind: .video
            ),
            QuickMod(
                name: "Handheld", icon: "hand.raised", colorName: "orange",
                rules: """
                Camera: handheld, like a documentary: subtle natural shake, small reframing and a little focus \
                breathing, never jerky. Replace any locked-off or rig movement. Keep everything else.
                """,
                summary: "Documentary-style handheld camera.", category: "Video", kind: .video
            ),
            QuickMod(
                name: "Locked Off", icon: "camera.metering.center.weighted", colorName: "gray",
                rules: """
                Camera: completely static, locked off on a tripod for the whole clip; only the subject and the \
                scene move. Remove every camera movement. Keep everything else.
                """,
                summary: "A static camera; only the scene moves.", category: "Video", kind: .video
            ),
            QuickMod(
                name: "Faster Pacing", icon: "hare", colorName: "red",
                rules: """
                Raise the pacing: quicker, more energetic movement and snappier timing, so the actions land sooner \
                and the clip feels lively. Keep the same actions in the same order, the subject, setting and camera.
                """,
                summary: "Snappier, more energetic timing.", category: "Video", kind: .video
            ),
        ]
    }

    static var defaults: [QuickMod] {
        imageStarters + videoStarters
    }

    static var imageStarters: [QuickMod] {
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
