import Foundation

/// Builds the instructions sent alongside the image.
enum PromptBuilder {
    static func analysisInstructions(targets: [GeneratorTarget], image: LoadedImage, tasteful: Bool = false) -> String {
        let ratio = image.aspectRatio
        let targetList = targets.enumerated().map { index, target in
            """
            \(index + 1). Target name: "\(target.name)"
               Negative prompt: \(target.usesNegativePrompt ? "yes, write one" : "no, use null")
               Style rules: \(target.styleRules.trimmingCharacters(in: .whitespacesAndNewlines))
            """
        }.joined(separator: "\n\n")

        let tastefulRule = tasteful ? """

        Tasteful wording: describe everything in full detail (pose, body language, lighting, composition, style, \
        setting, wardrobe, props). If the image contains nudity, never describe it explicitly: word it as implied, \
        covered or tastefully obscured (for example by fabric, shadow, hair, framing or a strategically placed object), \
        in the manner of a fine-art or editorial photograph. Keep every other detail as precise as usual.

        """ : ""

        return """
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

        \(tastefulRule)The image is \(image.pixelWidth)×\(image.pixelHeight) pixels, aspect ratio \(ratio) (\(ratio.orientation)).

        Then write one prompt for each target below, following that target's style rules exactly. Each prompt must \
        stand on its own and carry all the important visual information.

        Targets:

        \(targetList)

        Reply with ONLY a JSON array and nothing else: no markdown, no code fences, no commentary. Use this shape, \
        one object per target, in the same order, with "target" copied exactly from the target name:
        [{"target": "<target name>", "prompt": "<the prompt>", "negative_prompt": "<negative prompt or null>"}]
        """
    }
}
