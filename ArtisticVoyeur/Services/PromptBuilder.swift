import Foundation

/// Builds the instructions sent alongside the image.
///
/// The prompt has two parts:
/// - **Guidance** (editable in Settings → Analysis Prompt): what to look for and how detailed to be.
/// - **Locked section** (added automatically): Tasteful line, image size, the targets with their
///   style rules, and the strict JSON reply format. Kept out of the editor so edits can't break parsing.
enum PromptBuilder {
    static let defaultGuidance = """
    You are an expert prompt engineer for AI image generators. Study the attached image closely and write \
    prompts detailed enough for someone to recreate it as faithfully as possible.

    First, observe carefully (do not output this step):
    - Subject(s): who or what, appearance, clothing, pose, expression, action, count and placement.
    - Composition and framing: shot type, camera angle and height, subject placement, negative space, foreground and background layers.
    - Lens and camera feel: approximate focal length, depth of field, perspective, motion blur, grain.
    - Lighting: source, direction, quality (hard or soft), color temperature, contrast, shadows and highlights.
    - Color palette: name the specific dominant and accent colors, saturation and overall grade.
    - Mood and atmosphere.
    - Style and medium: photograph, 3D render, oil painting, anime, etc., including era and any recognizable aesthetic.
    - Textures and materials.
    - Background and environment.
    - Notable small details, and any visible text (transcribe it exactly).
    """

    static let tastefulRule = """
    Tasteful wording: describe everything in full detail (pose, body language, lighting, composition, style, \
    setting, wardrobe, props). If the image contains nudity, never describe it explicitly: word it as implied, \
    covered or tastefully obscured (for example by fabric, shadow, hair, framing or a strategically placed object), \
    in the manner of a fine-art or editorial photograph. Keep every other detail as precise as usual.
    """

    /// The full text sent to the provider.
    static func analysisInstructions(
        targets: [GeneratorTarget],
        image: LoadedImage?,
        tasteful: Bool = false,
        guidance: String = defaultGuidance
    ) -> String {
        let trimmed = guidance.trimmingCharacters(in: .whitespacesAndNewlines)
        let intro = trimmed.isEmpty ? defaultGuidance : trimmed
        return intro + "\n\n" + lockedSection(targets: targets, image: image, tasteful: tasteful)
    }

    /// The part the app always adds after the guidance.
    static func lockedSection(targets: [GeneratorTarget], image: LoadedImage?, tasteful: Bool) -> String {
        let sizeLine: String
        if let image {
            let ratio = image.aspectRatio
            sizeLine = "The image is \(image.pixelWidth)×\(image.pixelHeight) pixels, aspect ratio \(ratio) (\(ratio.orientation))."
        } else {
            sizeLine = "The image is [width]×[height] pixels, aspect ratio [ratio] (filled in from your image)."
        }

        let targetList = targets.isEmpty
            ? "(No targets selected.)"
            : targets.enumerated().map { index, target in
                """
                \(index + 1). Target name: "\(target.name)"
                   Negative prompt: \(target.usesNegativePrompt ? "yes, write one" : "no, use null")
                   Style rules: \(target.styleRules.trimmingCharacters(in: .whitespacesAndNewlines))
                """
            }.joined(separator: "\n\n")

        var parts: [String] = []
        if tasteful { parts.append(tastefulRule) }
        parts.append(sizeLine)
        parts.append("""
        Then write one prompt for each target below, following that target's style rules exactly. Each prompt must \
        stand on its own and carry all the important visual information.

        Targets:

        \(targetList)
        """)
        parts.append(jsonFormat)
        return parts.joined(separator: "\n\n")
    }

    static let jsonFormat = """
    Reply with ONLY a JSON array and nothing else: no markdown, no code fences, no commentary. Use this shape, \
    one object per target, in the same order, with "target" copied exactly from the target name:
    [{"target": "<target name>", "prompt": "<the prompt>", "negative_prompt": "<negative prompt or null>"}]
    """

    // MARK: Quick mods

    /// Text-only instructions that rewrite existing prompts so a mod fits naturally.
    static func modRewriteInstructions(
        prompts: [(result: PromptResult, target: GeneratorTarget)],
        mod: QuickMod,
        tasteful: Bool
    ) -> String {
        let list = prompts.enumerated().map { index, item in
            var block = """
            \(index + 1). Target name: "\(item.target.name)"
               Style rules: \(item.target.styleRules.trimmingCharacters(in: .whitespacesAndNewlines))
               Current prompt: \(item.result.prompt)
            """
            if let negative = item.result.negativePrompt, !negative.isEmpty {
                block += "\n   Current negative prompt: \(negative)"
            } else {
                block += "\n   Current negative prompt: none"
            }
            return block
        }.joined(separator: "\n\n")

        return """
        You are an expert prompt engineer for AI image generators. Rewrite each prompt below by applying the \
        modifier "\(mod.name)".

        Modifier rules:
        \(mod.rules.trimmingCharacters(in: .whitespacesAndNewlines))

        How to apply it:
        - Weave the modifier in naturally. Do not just append words to the end.
        - Remove or replace anything that conflicts with the modifier (for example, color words under a black \
        and white modifier, or daylight under a night modifier).
        - Keep everything else exactly as described: subject, pose, composition, details and level of detail.
        - Keep each prompt in its target's format and style rules, including parameters such as --ar, weights, \
        and the negative prompt where one exists (update the negative prompt too if the modifier calls for it).
        \(tasteful ? "\n" + tastefulRule + "\n" : "")
        Prompts:

        \(list)

        Reply with ONLY a JSON array and nothing else: no markdown, no code fences, no commentary. One object per \
        prompt, in the same order, with "target" copied exactly from the target name:
        [{"target": "<target name>", "prompt": "<rewritten prompt>", "negative_prompt": "<negative prompt or null>"}]
        """
    }

    /// Text-only instructions that draft a new mod from a plain-language idea.
    static func modDraftInstructions(idea: String) -> String {
        """
        You help people create "quick modifiers" for an app that writes prompts for AI image generators. A \
        modifier is a reusable set of rules that another AI follows to rewrite an existing image prompt, for \
        example "Black & White: replace every color description with monochrome tones, remove color words, \
        emphasize contrast, texture and light, add 'black and white photograph'".

        The user wants a modifier for: \(idea.trimmingCharacters(in: .whitespacesAndNewlines))

        Write:
        - name: short and catchy, 1 to 3 words.
        - icon: one SF Symbol name that fits (for example film, sunset, camera.aperture, snowflake, sparkles, \
        paintbrush.pointed, moon.stars, leaf, flame, bolt), or a single emoji if no symbol fits.
        - color: one of purple, indigo, blue, teal, green, yellow, orange, red, pink, gray.
        - summary: one short sentence describing the effect.
        - category: one word such as Look, Light, Color, Style, Setting, Mood or Subject.
        - rules: detailed, specific instructions (3 to 6 sentences) for rewriting a prompt: what to add, what \
        to replace or remove because it conflicts, concrete visual vocabulary to use, and what to keep unchanged.

        Reply with ONLY a JSON object and nothing else: no markdown, no code fences, no commentary:
        {"name": "...", "icon": "...", "color": "...", "summary": "...", "category": "...", "rules": "..."}
        """
    }

    // MARK: Assistant chat

    static func chatInstructions(
        assistantName: String,
        prompts: [(result: PromptResult, target: GeneratorTarget)],
        history: [ChatMessage],
        request: String,
        seesImage: Bool,
        tasteful: Bool
    ) -> String {
        let list = prompts.enumerated().map { index, item in
            var block = """
            \(index + 1). Target name: "\(item.target.name)"
               Style rules: \(item.target.styleRules.trimmingCharacters(in: .whitespacesAndNewlines))
               Current prompt: \(item.result.prompt)
            """
            if let negative = item.result.negativePrompt, !negative.isEmpty {
                block += "\n   Current negative prompt: \(negative)"
            }
            return block
        }.joined(separator: "\n\n")

        let recent = history.suffix(8).map { message in
            "\(message.role == .user ? "User" : assistantName): \(message.text)"
        }.joined(separator: "\n")

        return """
        You are \(assistantName), a friendly, concise assistant inside an app that writes prompts for AI image \
        generators. The user is refining prompts that recreate an image\(seesImage ? " (the image is attached)" : "").

        Prompts you may change:

        \(list)
        \(recent.isEmpty ? "" : "\nConversation so far:\n" + recent + "\n")
        The user's new message: \(request.trimmingCharacters(in: .whitespacesAndNewlines))

        If the message asks for a change to the picture or the prompts, rewrite the affected prompts:
        - Apply the change naturally and completely, and remove or replace anything that conflicts with it.
        - Keep everything else as it is, including the level of detail.
        - Keep each prompt in its target's format and style rules (parameters such as --ar, weights, negative prompts).
        If the message is a question or small talk, answer it and change nothing.
        \(tasteful ? "\n" + tastefulRule + "\n" : "")
        Reply with ONLY a JSON object and nothing else: no markdown, no code fences:
        {"reply": "<one or two short, friendly sentences saying what you changed, or your answer>", \
        "changes": [{"target": "<target name>", "prompt": "<full new prompt>", "negative_prompt": "<full negative prompt or null>"}]}
        Include only prompts you actually changed, with "target" copied exactly. Use an empty array when nothing changes.
        """
    }

    // MARK: Starting from text

    /// Rewrites a typed prompt (or short idea) into each target's format.
    static func textAdaptInstructions(text: String, targets: [GeneratorTarget], expand: Bool, tasteful: Bool) -> String {
        let targetList = targets.enumerated().map { index, target in
            """
            \(index + 1). Target name: "\(target.name)"
               Negative prompt: \(target.usesNegativePrompt ? "yes, write one" : "no, use null")
               Style rules: \(target.styleRules.trimmingCharacters(in: .whitespacesAndNewlines))
            """
        }.joined(separator: "\n\n")

        let howTo = expand
            ? """
            The text may be a short idea. First flesh it out into a rich, specific description of one image: subject, \
            setting, composition and camera angle, lens feel, lighting, color palette, mood, style and medium, and \
            notable details. Stay true to the idea; don't change its subject or add a different story. Then write the prompts.
            """
            : """
            Keep the meaning and every detail of the text. Don't invent a new subject or add content it doesn't imply; \
            only restructure and phrase it for each generator, adding generator-appropriate structure and parameters.
            """

        return """
        You are an expert prompt engineer for AI image generators. Rewrite the user's text into one prompt for each \
        target below, following that target's style rules exactly.

        The user's text:
        \"\"\"
        \(text.trimmingCharacters(in: .whitespacesAndNewlines))
        \"\"\"

        \(howTo)
        If the text mentions an aspect ratio, use it; otherwise choose one that suits the image.
        \(tasteful ? "\n" + tastefulRule + "\n" : "")
        Targets:

        \(targetList)

        \(jsonFormat)
        """
    }
}
