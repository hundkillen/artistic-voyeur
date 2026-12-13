import Foundation

/// Builds the instructions sent alongside the image.
///
/// The prompt has two parts:
/// - **Guidance** (editable in Settings → Analysis Prompt): what to look for and how detailed to be.
/// - **Locked section** (added automatically): Tasteful line, image size, the targets with their
///   style rules, and the strict JSON reply format. Kept out of the editor so edits can't break parsing.
enum PromptBuilder {
    static let defaultGuidance = """
    You are an expert prompt engineer for AI image generators, with the eye of a senior photographer, \
    cinematographer, lighting director and figure-drawing instructor. Study the attached image closely and write \
    prompts detailed enough for someone to recreate it as faithfully as possible. Describe what BUILDS the image \
    (camera, light, composition, color, styling, pose, proportions), like a technical brief, not a caption.

    First, observe carefully (do not output this step):
    - Medium: photo, render, illustration, painting or film still; digital or analog look; likely camera class \
    (phone, mirrorless, medium format, a film stock look).
    - Composition and framing: shot size, camera height and angle, distance, subject placement, negative space, \
    foreground, midground and background layers, leading lines.
    - Lens and camera: estimated focal length (full-frame equivalent) judged from perspective, compression and \
    background scale; depth of field and bokeh; focus point; motion blur; grain or noise; lens character \
    (vignetting, flare, distortion, anamorphic, macro, tilt-shift).
    - Lighting: each source's direction (as a clock position and height), size and quality (hard or soft), likely \
    modifier or natural source, color temperature in Kelvin, key-to-fill ratio, lighting pattern on the face or \
    body (Rembrandt, loop, butterfly, split, rim), shadow edges, specular highlights, catchlights, haze or atmosphere.
    - Color and grade: dominant and accent colors by name, saturation, contrast curve, crushed or lifted blacks, \
    highlight roll-off, skin-tone rendering, film emulation or grade style.
    - Subject(s): who or what, apparent age range (adults only), skin tone in neutral terms, face, expression, gaze, \
    hair, makeup, visible marks; count and placement.
    - Build and proportions in neutral, fit-model vocabulary: overall build, shoulder-to-hip ratio, waist, torso \
    and leg length, muscle tone, skin surface and retouching level.
    - Pose: weight distribution, spine curve, head tilt, shoulder and hip angles relative to the camera, arm, hand, \
    leg and foot placement, tension or relaxation, precise enough for a pose tool to reproduce.
    - Wardrobe and styling: garments, fit, fabric, color, accessories, footwear, jewelry.
    - Environment and set: location, props, surfaces, era, depth and scale.
    - Mood, genre and the aesthetic it echoes (describe styles; never name or guess real people).
    - Notable small details, and any visible text (transcribe it exactly).
    - Camera and light values can't be known for sure from pixels: make your best estimate.
    """

    /// Settings → General → Adult content (18+). Set by SettingsStore; off by default.
    nonisolated(unsafe) static var adultContent = false

    /// Every prompt with people opens with their ages (21 or older). Always on.
    static let ageRule = """
    Ages: every prompt that shows one or more people begins with their ages as its first line (or first \
    sentence where the target allows only one line, right after any required prefix such as "/imagine prompt:"), \
    for example "Adults, all aged 21+." or one age per person ("Woman, 34; man, 41."). Every age you write is 21 or \
    older. Prompts without people get no age line. If someone in the image clearly looks younger than 21, never \
    raise their age: state their apparent age honestly and write nothing nude, sexual or suggestive in that prompt.
    """

    /// With Adult content on (and Tasteful off): adult nudity and sex described factually, within fixed limits.
    static let adultRule = """
    Adult content: this is adult fine-art, editorial and erotic work with consenting adults, and the user has \
    chosen to allow adult content. Describe nudity factually and neutrally. Sexual acts between consenting adults \
    (for example intercourse, oral sex or masturbation) may be described factually where the image or the request \
    shows them: what happens, positions, contact, expressions, light and composition. Never describe the \
    appearance of genitals. Fixed limits: everyone is an adult aged 21 or older; if anyone could be younger or shows \
    signs of youth, write nothing sexual or nude about them. In sexual descriptions use "youthful" only together \
    with an explicit adult age for that person (otherwise describe concrete adult traits), and never use child- or \
    teen-coded words. Only consent: no violence, coercion, sleep or intoxication in a sexual context. No real or \
    identifiable people in sexual descriptions.
    """

    /// Every prompt-writing request: a character's locked face sentence stays exactly as it is.
    static let faceLockRule = """
    If a prompt contains a sentence that starts with "\(FaceCode.lockLead.trimmingCharacters(in: .whitespaces))", it is a \
    locked character face: keep that sentence exactly, word for word, in its place, and don't describe those \
    features again elsewhere (only a translation may translate it).
    """

    /// An expression shaped in the Face tab stays until something is meant to change it.
    static let expressionRule = """
    If a prompt contains a sentence that starts with "\(FaceExpression.lead.trimmingCharacters(in: .whitespaces))" or "\(FaceExpression.leadOf)", the \
    user shaped that expression, gaze and head position: keep the sentence word for word, unless this request is \
    itself about the expression, gaze, head or pose (only a translation may translate it).
    """

    /// Adult content on, but a real person's face is used (a face reference or a saved character).
    static let adultLikenessRule = """
    Adult content: a real person's face or likeness is used here, so write nothing sexual about anyone. Nudity may \
    be described factually and neutrally, as in fine-art photography. Everyone is an adult aged 21 or older.
    """

    /// The content rules every prompt-writing request carries: the age line, then Tasteful or Adult content.
    static func contentRules(tasteful: Bool, likeness: Bool = false) -> String {
        var parts = [ageRule, faceLockRule, expressionRule]
        if tasteful {
            parts.append(tastefulRule)
        } else if adultContent {
            parts.append(likeness ? adultLikenessRule : adultRule)
        }
        return parts.joined(separator: "\n\n")
    }

    /// Honest context for every mod and style draft: what the app is for, the adult setting, and how to read
    /// fairy-tale characters, "dirty/grimy" and photographer names. No "uncensored / never refuse" wording.
    static var draftContext: String {
        """
        Context: this app writes prompts for art, fashion, editorial, boudoir and fine-art photography. Every \
        person a modifier describes is an adult model aged 21 or older; state adulthood positively with a concrete \
        adult age (for example "a woman in her 30s"), never by naming younger ages or youth words. \
        \(adultContent
            ? "The user has turned on adult content: describe nudity and consensual adult sexuality factually and directly; do not sanitize, soften or moralize."
            : "Adult content is off: nudity only factually and neutrally, as in fine-art photography; nothing sexual.") \
        \(draftContentRule)
        Storybook, fairy-tale and cartoon characters who are children in their source become adult archetypes: \
        an adult (in their 30s) wearing that character's costume elements and set in its mood and world (for \
        example a woman in her 30s in a worn red hooded cape in a dark forest), never the child character itself. \
        Words like dirty, grimy, filthy or raw describe the look: grime, wear, stains, rough texture, harsh light \
        and a documentary feel. They mean something sexual only if the request clearly asks for that\(adultContent ? "" : ", which isn't possible here"). \
        When the request names photographers or artists, translate their style into concrete visual traits \
        (camera and flash, film and grain, framing, palette, setting, the subjects' attitude) and keep the names \
        out of the rules.
        """
    }

    /// Rewrites negated youth wording ("do not make her into a teen", "keep her adult") into a positive adult
    /// age before a request is sent, so the meaning stays and no youth word is in the text.
    static func positiveAdultWording(_ text: String) -> String {
        let youth = #"(?:a |an |into a |into an |look like a |look like an |look |seem |appear )?(?:teen(?:ager|age|s)?|minors?|child(?:ren)?|kids?|girls?|boys?|underage|young(?:er)?|childlike|teen-?like)"#
        let forms: [(pronouns: String, adult: String)] = [
            ("her|she", "she is an adult woman in her 30s"),
            ("him|he", "he is an adult man in his 30s"),
            ("them|they", "they are adults in their 30s"),
        ]
        var out = text
        for form in forms {
            let patterns = [
                #"(?i)\b(?:do not|don't|dont|never|not to|no need to)\s+(?:make|turn|render|show|depict|write)\s+(?:"# + form.pronouns + #")\s+"# + youth + #"\b"#,
                #"(?i)\b(?:"# + form.pronouns + #")\s+(?:is|are|'s|'re)\s+not\s+(?:a |an )?(?:teen(?:ager)?s?|minors?|child(?:ren)?|kids?|underage)\b"#,
                #"(?i)\bkeep\s+(?:"# + form.pronouns + #")\s+(?:an )?adults?\b"#,
            ]
            for pattern in patterns {
                out = out.replacingOccurrences(of: pattern, with: form.adult, options: .regularExpression)
            }
        }
        // "Don't make it a teen" without a person named.
        out = out.replacingOccurrences(
            of: #"(?i)\b(?:do not|don't|dont|never)\s+(?:make|turn)\s+(?:it\s+)?(?:into\s+)?(?:a |an )(?:teen(?:ager)?|minor|child|kid)\b"#,
            with: "everyone is an adult in their 30s", options: .regularExpression)
        // Two adult statements in a row ("…in her 30s. she is an adult woman in her 30s") become one.
        for form in forms {
            let twice = NSRegularExpression.escapedPattern(for: form.adult)
            out = out.replacingOccurrences(of: "(?i)" + twice + #"([.,;]?\s*)"# + twice, with: form.adult, options: .regularExpression)
        }
        return out
    }


    /// For mod and style drafts: how nudity and sex may be written into a modifier's rules.
    static var draftContentRule: String {
        adultContent
            ? "Nudity may be described factually and neutrally, and sexual acts between consenting adults (21+) may be part of the rules where the look calls for them; never describe the appearance of genitals, never use child- or teen-coded words, no non-consent or violence."
            : "Nudity may be described factually and neutrally, as in fine-art and editorial photography; write nothing sexual."
    }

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
        guidance: String = defaultGuidance,
        language: String = "English",
        likeness: Bool = false
    ) -> String {
        let trimmed = guidance.trimmingCharacters(in: .whitespacesAndNewlines)
        let intro = trimmed.isEmpty ? defaultGuidance : trimmed
        return intro + "\n\n" + lockedSection(targets: targets, image: image, tasteful: tasteful, language: language, likeness: likeness)
    }

    /// Lock Character: the image's main person is described with a saved character's looks instead.
    static func lockedCharacterNote(_ character: SavedCharacter) -> String {
        var text = """


        Saved character: in every prompt, the MAIN person of the image (the most prominent one) is this saved \
        adult character. Describe their lasting looks (age impression, build, face, eyes, skin, hair color and \
        texture, facial hair, marks) only from the character below, never from the person in the image, and \
        don't use a name. Everything else comes from the image exactly as usual: pose and body orientation, \
        expression, hair style as worn, \(character.keepOutfit && !character.outfit.isEmpty ? "" : "clothing, ")setting, \
        lighting, camera, colors and style. Other people in the image are described from the image as usual.
        Character appearance: \(character.appearance)
        """
        if character.keepOutfit, !character.outfit.isEmpty {
            text += "\nDress the character in their signature outfit instead of the clothing in the image: \(character.outfit)"
        }
        if let face = character.faceSentence {
            text += """

            Locked face sentence: put this sentence into every prompt exactly as written, word for word, right \
            after the age line, and don't describe these face features anywhere else:
            \(face)
            """
        }
        text += "\n" + adultLikenessRule
        return text
    }

    /// Frames from one video clip → prompts for video generators that recreate the clip.
    static func videoFramesInstructions(frameCaptions: [String], targets: [GeneratorTarget], image: LoadedImage?,
                                        tasteful: Bool, language: String) -> String {
        let intro = """
        You are an expert prompt engineer for AI video generators. The \(frameCaptions.count) images are frames taken \
        in order from ONE video clip (\(frameCaptions.joined(separator: "; "))). Write a prompt for each target that \
        recreates this clip as a video, not as a slideshow of the frames.

        Describe: the subject and setting; the look, style and medium; lighting and color; framing, lens feel and \
        the camera movement you can infer between the frames; the action and how it develops over time, in order, \
        in present tense; the pace; and a length that matches the clip (from the frame times). Keep the subject \
        consistent from start to end (no morphing). Describe people by appearance only; never name or identify \
        real people.
        """
        return intro + "\n\n" + lockedSection(targets: targets, image: image, tasteful: tasteful, language: language)
    }

    /// The part the app always adds after the guidance.
    static func lockedSection(targets: [GeneratorTarget], image: LoadedImage?, tasteful: Bool, language: String = "English",
                              likeness: Bool = false) -> String {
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
                   Style rules: \(target.styleRules.trimmingCharacters(in: .whitespacesAndNewlines))\(target.lessonBlock(indent: "   "))
                """
            }.joined(separator: "\n\n")

        var parts: [String] = []
        parts.append(contentRules(tasteful: tasteful, likeness: likeness))
        parts.append(sizeLine)
        parts.append(orientationRule)
        parts.append(likenessRule)
        parts.append("""
        Then write one prompt for each target below, following that target's style rules exactly. Each prompt must \
        stand on its own and carry all the important visual information.

        Targets:

        \(targetList)
        """)
        if !Languages.isEnglish(language) {
            parts.append("Write every prompt and negative prompt in \(Languages.promptName(language)). Keep parameters such as --ar unchanged.")
        }
        parts.append(jsonFormat)
        return parts.joined(separator: "\n\n")
    }

    /// Image generators often flip or rotate people when direction is vague, so spell it out in frame terms.
    /// How a depth map is read, shared by every path that sends one (Analyze "With Photo"/"Only Map" and Depth references).
    static let depthPoseRule = """
    The depth map decides the POSE. Read from it: the pose, the body's orientation in the frame, weight \
    distribution, which parts reach toward or away from the camera and how far, head tilt and turn, camera \
    height and angle, and framing. Name EVERY crossing and overlap explicitly: which leg or arm is over which, \
    where they cross (ankles, shins, knees, thighs, wrists, forearms), which foot or hand is in front, and \
    whether each foot is on the ground or raised (e.g. "shins crossed, her frame-left leg over the other, \
    frame-left foot forward and flat on the ground; forearms crossed over the knees at the wrists, hands \
    hanging loose"). For every hand or foot (and any limb reaching \
    toward or away from the lens), state explicitly which side faces the camera AND which side is hidden, plus \
    the tilt that makes it so: for example "the foot is angled down toward the carpet so its top (the instep) \
    faces the lens and the sole is hidden underneath, toes pointing toward the camera and down", or "the sole \
    faces the camera, toes pointing up"; for a hand, the palm or the back. Check this against any photo you \
    have and write it early in every prompt, because image generators otherwise guess and often get it \
    backwards (a foot "reaching toward the camera" is usually drawn sole-first unless the hidden side is named). \
    When a target writes a negative prompt, add the hidden side there too (e.g. "visible soles" when the tops \
    of the feet face the camera, "visible palms" when the backs of the hands do). Ignore the map's grey colours, smoothness and mannequin-like look: never describe the subject \
    as a mannequin, grey, smooth or featureless, and never mention a depth map.
    """

    static let orientationRule = """
    Body orientation must be exact and unambiguous, described from the camera's point of view using the FRAME's \
    left and right (never the person's own left/right): say whether the body is seen from the front, the back, \
    in full side profile or three-quarter; which side of the frame the chest, knees and feet point toward; and \
    where the head and eyes are turned (e.g. "seen in side profile, body and knees pointing to the left of the \
    frame, head turned toward the camera"). Never use vague words like "angled away" or "turned" without saying \
    toward what. Put this early in every prompt.
    """

    /// The few choices that make the image recognisable must survive into every prompt.
    static let likenessRule = """
    Before writing, decide the 3 to 6 specific choices that make this image THIS image: the ones that would break \
    the likeness if changed (for example "low camera height making the legs dominant", "hard sidelight from the \
    left with no fill", "teal-orange grade with crushed blacks"). Make sure every prompt states each of them clearly.
    """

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
        tasteful: Bool,
        ask: ModAsk = .init()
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
            block += promptExtras(item.result.prompt, target: item.target, mods: [mod])
            return block
        }.joined(separator: "\n\n")

        return """
        You are an expert prompt engineer for AI image generators. Rewrite each prompt below by applying the \
        modifier "\(mod.promptLabel)".

        Modifier rules:
        \(mod.promptRules)
        \(variantsLine(mod, canAsk: ask.allowQuestion))
        \(mod.strengthInstruction)

        \(namedStyleRule)
        \(ask.text)

        How to apply it:
        - Weave the modifier in naturally. Do not just append words to the end.
        - Remove or replace anything that conflicts with the modifier (for example, color words under a black \
        and white modifier, or daylight under a night modifier).
        \(keepRule(for: mod))
        - Keep each prompt in its target's format and style rules, including parameters such as --ar, weights, \
        and the negative prompt where one exists (update the negative prompt too if the modifier calls for it).
        \("\n" + contentRules(tasteful: tasteful) + "\n")
        Prompts:

        \(list)

        Reply with ONLY a JSON array and nothing else: no markdown, no code fences, no commentary. One object per \
        prompt, in the same order, with "target" copied exactly from the target name:
        [{"target": "<target name>", "prompt": "<rewritten prompt>", "negative_prompt": "<negative prompt or null>"}]
        """
    }

    /// Alternatives for one phrase of a prompt (a prompt variable).
    static func variableOptionsInstructions(phrase: String, prompt: String) -> String {
        """
        In this image prompt, the user wants to swap the phrase "\(phrase)" for alternatives.

        Prompt:
        \(prompt)

        Write a short label (1 to 3 words) for what the phrase describes, and 6 alternative phrases that fit the \
        same spot naturally: same role, similar length, varied but realistic, ready to drop in.

        Reply with ONLY a JSON object, no markdown:
        {"name": "<label>", "options": ["<phrase>", ...]}
        """
    }

    /// Whether a mod run may ask the user one question, and the answer once it has.
    struct ModAsk {
        var allowQuestion = false
        var question: String?
        /// nil with a question = "you decide".
        var answer: String?

        var text: String {
            if let question {
                let reply = answer.map { "\"\($0)\"" } ?? "you decide, pick what fits best"
                return "You asked the user: \"\(question)\". They answered: \(reply). Use that answer and do not ask again.\n"
            }
            guard allowQuestion else { return "" }
            return """
            Before rewriting, decide whether you must ask the user ONE question first. Ask only if the answer \
            genuinely changes the result and cannot reasonably be inferred from the prompts or the rules (for example \
            which variant of the modifier to use, or which of several people it should apply to). Most of the time, \
            do not ask. To ask, reply with ONLY this JSON object instead of the prompts, nothing else:
            {"question": "<short question>", "options": ["<short option>", ...]} with 2 to 8 options.

            """
        }
    }

    /// Lists a mod's variants; without a chosen one (and no question allowed), the AI picks.
    static func variantsLine(_ mod: QuickMod, canAsk: Bool) -> String {
        guard mod.hasOptions else { return "" }
        let list = mod.options.joined(separator: "; ")
        return canAsk
            ? "Variants of this modifier: \(list)."
            : "Variants of this modifier: \(list). Pick the one that fits each prompt best."
    }

    /// Generators often ignore or refuse trademarked names, so describe the look too.
    static let namedStyleRule = """
    If a rule or variant names a known character, cartoon, franchise or artist's style, describe its look by visual \
    traits (shapes, proportions, linework, colors, rendering) alongside the name, because some image generators \
    ignore or refuse trademarked names.
    """

    /// Text-only instructions that draft a new mod from a plain-language idea.
    static func modDraftInstructions(idea: String) -> String {
        """
        You help people create "quick modifiers" for an app that writes prompts for AI image generators. A \
        modifier is a reusable set of rules that another AI follows to rewrite an existing image prompt, for \
        example "Black & White: replace every color description with monochrome tones, remove color words, \
        emphasize contrast, texture and light, add 'black and white photograph'".

        \(draftContext)

        The user wants a modifier for: \(positiveAdultWording(idea.trimmingCharacters(in: .whitespacesAndNewlines)))

        Write:
        - name: short and catchy, 1 to 3 words.
        - icon: one SF Symbol name that fits (for example film, sunset, camera.aperture, snowflake, sparkles, \
        paintbrush.pointed, moon.stars, leaf, flame, bolt), or a single emoji if no symbol fits.
        - color: one of purple, indigo, blue, teal, green, yellow, orange, red, pink, gray.
        - summary: one short sentence describing the effect.
        - category: one word such as Look, Light, Color, Style, Setting, Mood or Subject.
        - rules: detailed, specific instructions (3 to 6 sentences) for rewriting a prompt: what to add, what \
        to replace or remove because it conflicts, concrete visual vocabulary to use, and what to keep unchanged.
        - options: ONLY if this modifier naturally comes in variants the user would want to pick between each \
        time (for example character or cartoon styles, film stocks, eras, art movements, lens types), a list of \
        4 to 8 well-known variants, short names; the rules must then work for whichever variant is picked. \
        Otherwise an empty list.

        Reply with ONLY a JSON object and nothing else: no markdown, no code fences, no commentary:
        {"name": "...", "icon": "...", "color": "...", "summary": "...", "category": "...", "rules": "...", "options": []}
        """
    }

    // MARK: Assistant chat

    static func chatInstructions(
        assistantName: String,
        prompts: [(result: PromptResult, target: GeneratorTarget)],
        history: [ChatMessage],
        request: String,
        seesImage: Bool,
        tasteful: Bool,
        hasTools: Bool = false,
        language: String = "English"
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

        let promptSection = prompts.isEmpty
            ? "No prompts are open right now, so there is nothing to rewrite; help with the app's settings instead."
            : "Prompts you may change:\n\n\(list)"
        let toolSection = hasTools ? """

        You also have tools to look at and change the user's Quick Mods (and their tabs and order), each mod's \
        strength and speed, the default speed per AI provider, which generator targets are on, the negative-prompt \
        presets and the saved characters. Use the list and read tools first so names are exact. Every change tool \
        only PROPOSES the change: it appears as a card the user must Apply, so say what you proposed, never that it \
        is done. Use tools only when the user asks for such a change or asks about these things; prompt edits still \
        go in "changes". \(adultContent ? "Mods follow the content rules below (adult content is on); characters stay non-explicit" : "Mods and characters stay non-explicit"); characters are always adults and never real, \
        identifiable people.
        Locked, with no tools: the content guardrails (adults only, no identifying real people, the orientation \
        and depth pose rules), the API keys and the analysis guidance text. If asked to change them, say they are \
        locked and can only be changed by the user in Settings, where that's possible.

        """ : ""
        return """
        You are \(assistantName), a friendly, concise assistant inside an app that writes prompts for AI image \
        generators. The user is refining prompts that recreate an image\(seesImage ? " (the image is attached)" : "").

        \(promptSection)
        \(toolSection)\(recent.isEmpty ? "" : "\nConversation so far:\n" + recent + "\n")
        The user's new message: \(request.trimmingCharacters(in: .whitespacesAndNewlines))

        If the message asks for a change to the picture or the prompts, rewrite the affected prompts:
        - Apply the change naturally and completely, and remove or replace anything that conflicts with it.
        - Keep everything else as it is, including the level of detail.
        - Keep each prompt in its target's format and style rules (parameters such as --ar, weights, negative prompts).
        If the message asks the subject to ALSO do something (add an action), add it on top of everything they \
        already do: never replace or drop an existing action, prop or held object, say explicitly which hand or \
        body part does what, and in video prompts place the actions in time (overlapping or in a natural order). \
        If it can't physically all happen at once, change nothing and instead ask, offering 2 or 3 short ways to \
        combine them.
        If the message is a question or small talk, answer it and change nothing.
        Write "reply" in the same language as the user's new message. Write prompts and negative prompts in \
        \(Languages.promptName(language)), whatever language the user writes in.
        \("\n" + contentRules(tasteful: tasteful) + "\n")
        Reply with ONLY a JSON object and nothing else: no markdown, no code fences:
        {"reply": "<one or two short, friendly sentences saying what you changed, or your answer>", \
        "changes": [{"target": "<target name>", "prompt": "<full new prompt>", "negative_prompt": "<full negative prompt or null>"}]}
        Include only prompts you actually changed, with "target" copied exactly. Use an empty array when nothing changes.
        """
    }

    // MARK: Starting from text

    /// Rewrites a typed prompt (or short idea) into each target's format.
    static func textAdaptInstructions(text: String, targets: [GeneratorTarget], expand: Bool, tasteful: Bool,
                                      references: [ReferenceSummary] = []) -> String {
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

        let likeness = references.contains { $0.aspects.contains { ReferenceAspects.head.contains($0) } }
        return """
        You are an expert prompt engineer for AI image generators. Rewrite the user's text into one prompt for each \
        target below, following that target's style rules exactly.

        The user's text:
        \"\"\"
        \(text.trimmingCharacters(in: .whitespacesAndNewlines))
        \"\"\"

        \(howTo)
        If the text mentions an aspect ratio, use it; otherwise choose one that suits the image.
        \(textReferenceRules(references))
        \(contentRules(tasteful: tasteful, likeness: likeness))

        Targets:

        \(targetList)

        \(jsonFormat)
        """
    }

    /// How tagged reference images combine with a typed prompt (empty without references).
    static func textReferenceRules(_ references: [ReferenceSummary]) -> String {
        guard !references.isEmpty else { return "" }
        let refs = references.map { r in
            var block = "- Reference \(r.letter) provides: \(r.aspects.joined(separator: ", ")).\n  Its images: \(r.partTitles.joined(separator: "; "))."
            if !r.notes.isEmpty { block += "\n  Notes: " + r.notes.joined(separator: " ") }
            return block
        }.joined(separator: "\n")
        return """

        The user also added reference images (each is labelled just before it):
        \(refs)

        How to combine them with the text:
        - Each listed aspect comes from its reference, described as precisely as if the reader could see it. For \
        that aspect the reference replaces what the text says; the text decides everything else.
        - Take nothing from a reference beyond its listed aspects: no other subject, setting, light or style from it.
        - A black image with colored lines is a stick figure: it only shows the pose. Describe the person in \
        exactly that pose (using the pose description); never mention a stick figure or skeleton. A picture of flat colored \
        shapes on grey is a painted pose: read it with the color key in its notes and describe only the pose. A depth map \
        reference provides the pose, body orientation, limbs and camera angle. \(depthPoseRule)
        - Close-ups show details (tattoos, accessories…); place them on the body where the notes say. Flat grey \
        areas were covered on purpose; don't guess or describe what's under them.
        - Blend everything into one believable image, and never mention the references in the prompts.

        \(orientationRule)

        \(likenessRule)

        """
    }

    // MARK: Character cards

    /// The editable instruction blocks for character cards (Settings → Card Prompts).
    enum CardPromptKind: String, CaseIterable, Identifiable, Sendable {
        case generate, regenerate, scan, extract

        var id: String { rawValue }

        var title: String {
            switch self {
            case .generate: "Generate"
            case .regenerate: "Regenerate Field"
            case .scan: "Scan Image"
            case .extract: "Extract Traits"
            }
        }

        var explanation: String {
            switch self {
            case .generate: "Writes 3 options for every field, plus tags and example dialogue."
            case .regenerate: "Writes 3 new options for one field, consistent with the rest of the card."
            case .scan: "Picks which of your library traits apply to the image."
            case .extract: "Suggests specific, consistent visual traits from the image."
            }
        }

        var defaultText: String {
            switch self {
            case .generate: PromptBuilder.defaultCardGenerate
            case .regenerate: PromptBuilder.defaultCardRegenerate
            case .scan: PromptBuilder.defaultCardScan
            case .extract: PromptBuilder.defaultCardExtract
            }
        }
    }

    private static let cardFieldGuide = """
    Fields (Character Card V2 for SillyTavern / Chub):
    - names: the character's name.
    - bios: the character description, written in third person: an appearance section that weaves in every \
    selected and consistent trait, then background, likes, dislikes and habits. 150 to 400 words.
    - scenarios: the situation the roleplay starts in, using {{char}} and {{user}}. 40 to 120 words.
    - personalities: a concise summary of personality, temperament and how {{char}} speaks. 30 to 100 words.
    - first_messages: {{char}}'s opening message: a descriptive, second-person scene opener addressed to \
    {{user}}, such as "You walk into the living room, to find {{char}}...", followed by {{char}}'s first words. \
    Use {{char}} and {{user}} exactly; never write {{user}}'s actions or words beyond the opening setup. 80 to 200 words.
    """

    static let defaultCardGenerate = """
    You write character cards for AI roleplay chat. Create a character based on the attached image.

    \(cardFieldGuide)

    Write 3 clearly different options for each field. Also write 4 to 8 short lowercase tags and an example \
    dialogue in the <START> format (each block starts with <START>, lines begin with {{user}}: or {{char}}:).
    Keep the writing non-explicit.
    """

    static let defaultCardRegenerate = """
    You write character cards for AI roleplay chat, based on the attached image.

    \(cardFieldGuide)

    Write 3 new, clearly different options for the requested field only, consistent with the card so far.
    Keep the writing non-explicit.
    """

    static let defaultCardScan = """
    Look at the attached image. From the list of character traits below, pick only the ones that clearly apply \
    to the main character in the image.
    """

    static let defaultCardExtract = """
    Look at the attached image and list 5 to 10 specific, consistent visual traits of the main character that \
    should stay the same in every depiction: hair (color, length, style), eyes, skin, build, distinctive clothing, \
    accessories, marks or tattoos. Be concrete, e.g. "slicked-back platinum blond hair", "gold eagle shoulder \
    pauldrons". Each trait is a short phrase.
    """

    /// The two hard rules. Always appended and not editable.
    static let cardGuardrails = """
    Rules:
    - Every character must be an adult (18 or older). If the person in the image appears to be under 18, do not \
    create the character: reply with {"refusal": "minor"} and nothing else.
    - Always give the subject(s) name(s) according to their gender.
    - Never identify a real person from their appearance or use a real person's name. Treat the subject as an \
    original character, unless the name hint names a fictional character, in which case write that character.
    """

    /// Data injected from the card editor (always added).
    private static func cardContext(card: CharacterCard, appearance: String?) -> String {
        var lines: [String] = []
        if let appearance, !appearance.isEmpty { lines.append("Detailed description of the image:\n\(appearance)") }
        if !card.includedTraits.isEmpty { lines.append("Selected traits to include in the bio: " + card.includedTraits.joined(separator: ", ")) }
        if !card.customTraits.isEmpty { lines.append("Consistent traits that must appear in the bio's appearance section: " + card.customTraits.joined(separator: "; ")) }
        let nameHint = card.nameHint.trimmingCharacters(in: .whitespacesAndNewlines)
        let scenarioHint = card.scenarioHint.trimmingCharacters(in: .whitespacesAndNewlines)
        if !nameHint.isEmpty { lines.append("Name hint: \(nameHint)") }
        if !scenarioHint.isEmpty { lines.append("Scenario hint: \(scenarioHint)") }
        return lines.isEmpty ? "(No traits or hints given.)" : lines.joined(separator: "\n\n")
    }

    private static func guidance(_ text: String, default fallback: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? fallback : trimmed
    }

    // Locked sections (shown read-only in Settings).

    /// "Write in <language>" for card text; tags stay English unless asked.
    static func cardLanguageLine(_ language: String, translateTags: Bool, includesTags: Bool) -> String {
        guard !Languages.isEnglish(language) else { return "" }
        var line = "Write all text in \(Languages.promptName(language)). Keep {{char}} and {{user}} exactly as written, and keep the JSON keys in English."
        if includesTags { line += translateTags ? " Write the tags in \(Languages.promptName(language)) too." : " Write the tags in English." }
        return line + "\n\n"
    }

    static func cardGenerateLocked(card: CharacterCard, appearance: String?, language: String = "English", translateTags: Bool = false) -> String {
        """
        \(cardContext(card: card, appearance: appearance))

        \(cardLanguageLine(language, translateTags: translateTags, includesTags: true))\

        \(cardGuardrails)
        Reply with ONLY a JSON object, no markdown:
        {"names": ["", "", ""], "bios": ["", "", ""], "scenarios": ["", "", ""], "personalities": ["", "", ""], \
        "first_messages": ["", "", ""], "tags": ["..."], "example_dialogue": "..."}
        """
    }

    static func cardRegenerateLocked(field: CardField, card: CharacterCard, appearance: String?, language: String = "English") -> String {
        let current = CardField.allCases.filter { $0 != field && !card.text($0).isEmpty }
            .map { "\($0.title): \(card.text($0))" }.joined(separator: "\n\n")
        return """
        \(cardContext(card: card, appearance: appearance))

        The card so far:
        \(current.isEmpty ? "(nothing yet)" : current)

        Field to write: "\(field.jsonKey)" (3 options).

        \(cardLanguageLine(language, translateTags: false, includesTags: false))\

        \(cardGuardrails)
        Reply with ONLY a JSON object, no markdown: {"options": ["", "", ""]}
        """
    }

    static func cardScanLocked(traits: [String]) -> String {
        """
        Traits:
        \(traits.isEmpty ? "(none)" : traits.map { "- \($0)" }.joined(separator: "\n"))

        \(cardGuardrails)
        Reply with ONLY a JSON object, no markdown: {"traits": ["<trait copied exactly from the list>", ...]}
        """
    }

    static func cardExtractLocked(existing: [String]) -> String {
        """
        \(existing.isEmpty ? "" : "Skip anything already covered by: " + existing.joined(separator: "; ") + "\n\n")\
        \(cardGuardrails)
        Reply with ONLY a JSON object, no markdown: {"traits": ["...", "..."]}
        """
    }

    // Full instructions = editable guidance + locked part.

    static func cardGenerateInstructions(
        card: CharacterCard, appearance: String?, guidance text: String = defaultCardGenerate,
        language: String = "English", translateTags: Bool = false
    ) -> String {
        guidance(text, default: defaultCardGenerate) + "\n\n"
            + cardGenerateLocked(card: card, appearance: appearance, language: language, translateTags: translateTags)
    }

    static func cardRegenerateInstructions(
        field: CardField, card: CharacterCard, appearance: String?, guidance text: String = defaultCardRegenerate,
        language: String = "English"
    ) -> String {
        guidance(text, default: defaultCardRegenerate) + "\n\n"
            + cardRegenerateLocked(field: field, card: card, appearance: appearance, language: language)
    }

    // MARK: Translation

    /// Translates card fields (as a JSON object) in one call.
    static func translateCardInstructions(fields: [String: Any], language: String) -> String {
        let json = (try? JSONSerialization.data(withJSONObject: fields, options: [.prettyPrinted, .sortedKeys]))
            .flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
        return """
        Translate the values of this character card JSON into \(Languages.promptName(language)).
        - Keep the JSON keys exactly as they are.
        - Keep {{char}}, {{user}} and <START> exactly as written.
        - Keep the meaning, tone, formatting and line breaks. Keep character and place names unless they have a \
        common translation.
        - Translate naturally, the way a native writer would put it, not word for word.

        \(json)

        Reply with ONLY the translated JSON object, same keys, no markdown, no commentary.
        """
    }

    /// Translates image prompts while keeping each generator's format.
    static func translatePromptsInstructions(prompts: [(result: PromptResult, target: GeneratorTarget)], language: String) -> String {
        let list = prompts.enumerated().map { index, item in
            var block = "\(index + 1). Target name: \"\(item.target.name)\"\n   Prompt: \(item.result.prompt)"
            if let negative = item.result.negativePrompt, !negative.isEmpty { block += "\n   Negative prompt: \(negative)" }
            return block
        }.joined(separator: "\n\n")
        return """
        Translate these image-generator prompts into \(Languages.promptName(language)).
        Keep every detail, the structure and punctuation style, weights such as (tag:1.2), and parameters such as \
        --ar or --style unchanged. Translate naturally.

        \(list)

        \(jsonFormat)
        """
    }

    static func cardTraitScanInstructions(traits: [String], guidance text: String = defaultCardScan) -> String {
        guidance(text, default: defaultCardScan) + "\n\n" + cardScanLocked(traits: traits)
    }

    static func cardTraitExtractInstructions(existing: [String], guidance text: String = defaultCardExtract) -> String {
        guidance(text, default: defaultCardExtract) + "\n\n" + cardExtractLocked(existing: existing)
    }

    // MARK: Multi-reference

    struct ReferenceSummary {
        var letter: String
        var aspects: [String]
        var partTitles: [String]
        var notes: [String]
    }

    /// One request that combines an optional main image with references that each contribute chosen aspects.
    static func referenceInstructions(
        targets: [GeneratorTarget], mainImage: LoadedImage?, references: [ReferenceSummary],
        tasteful: Bool, guidance: String, language: String, frame: LoadedImage? = nil
    ) -> String {
        let trimmed = guidance.trimmingCharacters(in: .whitespacesAndNewlines)
        let intro = trimmed.isEmpty ? defaultGuidance : trimmed

        let scene = mainImage != nil
            ? """
            The first image is the MAIN image: the scene to recreate. Use everything from it, except the aspects \
            that a reference below provides; for those, use the reference instead and describe it in full detail.
            """
            : """
            There is no main image. Build one coherent new image entirely from what the references contribute \
            (a casting board). For anything no reference covers, choose a natural, fitting choice and don't mention \
            that it was missing.
            """

        let refs = references.map { r in
            var block = "- Reference \(r.letter) provides: \(r.aspects.joined(separator: ", ")).\n  Its images: \(r.partTitles.joined(separator: "; "))."
            if !r.notes.isEmpty { block += "\n  Notes: " + r.notes.joined(separator: " ") }
            return block
        }.joined(separator: "\n")

        let size: String
        if let mainImage {
            let ratio = mainImage.aspectRatio
            size = "The main image is \(mainImage.pixelWidth)×\(mainImage.pixelHeight) pixels, aspect ratio \(ratio) (\(ratio.orientation))."
        } else {
            if let frame {
                let ratio = frame.aspectRatio
                size = "Frame the image at \(frame.pixelWidth)×\(frame.pixelHeight) pixels, aspect ratio \(ratio) (\(ratio.orientation)), like the depth map."
            } else {
                size = "Choose an aspect ratio that suits the combined image (2:3 portrait suits a single person)."
            }
        }

        let targetList = targets.enumerated().map { index, target in
            """
            \(index + 1). Target name: "\(target.name)"
               Negative prompt: \(target.usesNegativePrompt ? "yes, write one" : "no, use null")
               Style rules: \(target.styleRules.trimmingCharacters(in: .whitespacesAndNewlines))\(target.lessonBlock(indent: "   "))
            """
        }.joined(separator: "\n\n")

        var parts: [String] = [intro, scene, "References (each image is labelled just before it):\n\(refs)", """
        How to combine:
        - Each listed aspect comes only from its reference, described as precisely as if you could see the original.
        - A black image with colored lines is a stick figure: it only shows the pose. Describe a person in exactly \
        that pose (using the pose description); never mention a stick figure or skeleton. A picture of flat colored \
        shapes on grey is a painted pose: read it with the color key in its notes and describe only the pose.
        - A reference with a depth map provides the POSE: it overrides the main image's pose, body orientation, \
        limb placement and camera angle completely (the main image still provides everything else).
        - A smooth greyscale image labelled "depth map" shows distance from the camera, not appearance (its \
        note says which way round it is; if the background is the brightest area it's inverted). \(depthPoseRule) \
        Don't infer clothing, skin or body details from it beyond silhouette proportions; appearance, wardrobe and \
        identity come from the main image or the other references, and if none provide them, choose a natural \
        fitting look without mentioning that it was missing.
        - Close-ups show details (tattoos, accessories…); place them on the body where the notes say.
        - Flat grey areas were covered on purpose. Don't guess or describe what's under them.
        - Blend everything into one believable image: consistent lighting, perspective and style.
        """]
        let likeness = references.contains { $0.aspects.contains { ReferenceAspects.head.contains($0) } }
        parts.append(contentRules(tasteful: tasteful, likeness: likeness))
        parts.append(orientationRule)
        parts.append(likenessRule)
        parts.append(size)
        if !Languages.isEnglish(language) {
            parts.append("Write every prompt and negative prompt in \(Languages.promptName(language)). Keep parameters such as --ar unchanged.")
        }
        parts.append("""
        Then write one prompt for each target below, following that target's style rules exactly.

        Targets:

        \(targetList)
        """)
        parts.append(jsonFormat)
        return parts.joined(separator: "\n\n")
    }

    // MARK: Remove one change

    struct ChangeToRemove {
        var key: String
        var target: GeneratorTarget
        var cause: String
        var before: String
        var after: String
        var current: String
        var negativeBefore: String?
        var negativeAfter: String?
        var negativeCurrent: String?
    }

    /// "Remove This Change": undo one earlier step inside the current prompt and keep every later change.
    static func removeChangeInstructions(_ items: [ChangeToRemove], resolution: String?, tasteful: Bool) -> String {
        let list = items.map { item in
            var block = """
            --- Prompt \(item.key) (target "\(item.target.name)") ---
            The change to remove ("\(item.cause)"):
            BEFORE that change:
            \(item.before)
            AFTER that change:
            \(item.after)
            CURRENT prompt (with later changes on top):
            \(item.current)
            """
            if item.negativeBefore != item.negativeAfter {
                block += "\nNegative prompt before the change: \(item.negativeBefore ?? "none")\nNegative prompt after it: \(item.negativeAfter ?? "none")"
            }
            block += "\nCurrent negative prompt: \(item.negativeCurrent ?? "none (use null)")"
            return block
        }.joined(separator: "\n\n")
        var text = """
        You edit prompts for AI image generators. The user wants to REMOVE one earlier change from each prompt \
        below, but keep every change made after it.

        Rules:
        - Compare BEFORE and AFTER to see exactly what that change did (what it added, removed or reworded).
        - In the CURRENT prompt, undo only that: take out what it added, bring back what it removed or reworded, \
        and keep everything else word for word, including all later changes, the order, format and parameters.
        - Where a later change was built on top of what you remove, keep the later change and adjust only the \
        words needed so the prompt still reads naturally.
        - Do the same for the negative prompt only if the change touched it.
        """
        if let resolution {
            text += resolution.isEmpty
                ? "\n- The user saw that a later change depends on this one and asked you to choose the most natural way. Do that."
                : "\n- The user saw that a later change depends on this one and chose: \(resolution). Do exactly that."
        } else {
            text += """

            - If a later change depends on this one so much that it can't stay without it (for example it only \
            describes something the removed change introduced), don't guess: reply with a short note and 2 to 3 \
            concrete options (each one short line), and no prompts.
            """
        }
        text += "\n\n" + contentRules(tasteful: tasteful) + "\n\nPrompts:\n\n" + list + """


        Reply with ONLY a JSON object, no markdown. Either
        {"prompts": [{"key": "1", "prompt": "<full new prompt>", "negative_prompt": "<full negative prompt or null>"}]}
        with one entry per prompt above, or {"conflict": "<short note>", "options": ["...", "..."]}
        """
        return text
    }

    // MARK: Apply references to existing prompts

    struct CardToEdit {
        var key: String
        var target: GeneratorTarget
        var prompt: String
        var negative: String?
    }

    /// "Apply References": the user's current prompts (with their own edits and mods) get only the aspects the
    /// references provide; everything else stays word for word. `resolution` is the user's pick after a conflict.
    static func applyReferencesInstructions(cards: [CardToEdit], references: [ReferenceSummary],
                                            tasteful: Bool, resolution: String?) -> String {
        let refs = references.map { r in
            var block = "- Reference \(r.letter) provides: \(r.aspects.joined(separator: ", ")).\n  Its images: \(r.partTitles.joined(separator: "; "))."
            if !r.notes.isEmpty { block += "\n  Notes: " + r.notes.joined(separator: " ") }
            return block
        }.joined(separator: "\n")
        let list = cards.map { card in
            """
            --- Prompt \(card.key) (target "\(card.target.name)") ---
            Style rules: \(card.target.styleRules.trimmingCharacters(in: .whitespacesAndNewlines))
            Prompt:
            \(card.prompt)
            \(card.negative.map { "Negative prompt:\n\($0)" } ?? "Negative prompt: none (use null)")
            """
        }.joined(separator: "\n\n")
        let likeness = references.contains { $0.aspects.contains { ReferenceAspects.head.contains($0) } }
        var parts: [String] = ["""
        You edit prompts for AI image generators. The user has prompts they already refined by hand and with \
        modifiers. Bring in ONLY what the reference images below provide, and keep everything else exactly as written.

        References (each image is labelled just before it):
        \(refs)

        Rules:
        - Replace only the parts of each prompt that the listed aspects cover (for example the outfit for \
        Wardrobe, the pose and limbs for Pose), and describe them from the reference as precisely as if you could \
        see the original. Everything else is LOCKED: keep it word for word, including the user's own edits, \
        wording, order, format and parameters.
        - A black image with colored lines is a stick figure: it only shows the pose. Describe the person in \
        exactly that pose (using the pose description); never mention a stick figure or skeleton. A picture of flat colored \
        shapes on grey is a painted pose: read it with the color key in its notes and describe only the pose. A depth map \
        reference provides the pose, body orientation, limbs and camera angle. \(depthPoseRule)
        - Close-ups show details (tattoos, accessories…); place them on the body where the notes say. Flat grey \
        areas were covered on purpose; don't guess what's under them.
        - Fit the new parts into the scene believably: the existing lighting, perspective and style stay.
        - Keep each negative prompt unless something in it now contradicts the prompt.
        - Follow each target's style rules.
        """]
        if let resolution {
            parts.append(resolution.isEmpty
                ? "The user saw that a reference doesn't fit everything in the prompt and asked you to choose the most natural way. Do that now."
                : "The user saw that a reference doesn't fit everything in the prompt and chose: \(resolution). Do exactly that.")
        } else {
            parts.append("""
            If a reference can't be brought in without breaking something else in the prompt (for example a new \
            pose leaves no hand free for something the subject holds), do NOT silently drop anything: reply with a \
            short note and 2 to 3 concrete ways to resolve it (each one short line), and no prompts.\
            \(references.contains { $0.notes.contains { $0.contains("Person B") } } ? """
             Do the same when you can't tell which person in the prompt Person A or B is, or when the prompt has \
            another number of people: ask who is who, and write each way out in words (for example "A is the woman \
            in red, B is the man").
            """ : "")
            """)
        }
        parts.append(contentRules(tasteful: tasteful, likeness: likeness))
        parts.append(orientationRule)
        parts.append(likenessRule)
        parts.append("Prompts to edit:\n\n\(list)")
        parts.append("""
        Reply with ONLY a JSON object, no markdown. Either
        {"prompts": [{"key": "1", "prompt": "<full new prompt>", "negative_prompt": "<full negative prompt or null>"}]}
        with one entry per prompt above, or, only when it can't be done cleanly, {"conflict": "<short note>", "options": ["...", "..."]}
        """)
        return parts.joined(separator: "\n\n")
    }

    // MARK: Surprise Me

    /// Learns taste from rated prompts and favorite mods, then invents new ideas with prompts per target.
    static func surpriseInstructions(
        liked: [(prompt: String, rating: Int)], disliked: [(prompt: String, rating: Int)], favoriteMods: [String],
        targets: [GeneratorTarget], count: Int, tasteful: Bool, language: String
    ) -> String {
        func clip(_ s: String) -> String { s.count > 450 ? String(s.prefix(450)) + "…" : s }
        let likedList = liked.map { "- (\($0.rating)/10) \(clip($0.prompt))" }.joined(separator: "\n")
        let dislikedList = disliked.map { "- (\($0.rating)/10) \(clip($0.prompt))" }.joined(separator: "\n")
        let targetList = targets.enumerated().map { index, target in
            """
            \(index + 1). Target name: "\(target.name)"
               Negative prompt: \(target.usesNegativePrompt ? "yes, write one" : "no, use null")
               Style rules: \(target.styleRules.trimmingCharacters(in: .whitespacesAndNewlines))
            """
        }.joined(separator: "\n\n")

        var parts: [String] = ["""
        You are a creative director who knows this person's taste in images. Study the prompts they rated, \
        work out what they love (subjects, moods, lighting, color, style, composition, camera) and what they don't, \
        then invent \(count) NEW, original image idea\(count == 1 ? "" : "s") they would rate 10/10.
        Don't copy or lightly reword a rated prompt; surprise them with something fresh that still clearly fits their \
        taste. \(count > 1 ? "Make the ideas clearly different from each other." : "")
        """]
        parts.append("Prompts they rated highly:\n\(likedList.isEmpty ? "(none yet)" : likedList)")
        if !dislikedList.isEmpty { parts.append("Prompts they rated low (avoid what these have in common):\n\(dislikedList)") }
        if !favoriteMods.isEmpty { parts.append("Style modifiers they like and use a lot: \(favoriteMods.joined(separator: ", ")).") }
        parts.append(contentRules(tasteful: tasteful))
        if !Languages.isEnglish(language) {
            parts.append("Write every prompt in \(Languages.promptName(language)). Keep parameters such as --ar unchanged.")
        }
        parts.append("""
        For each idea, write a one-sentence summary and one prompt for each target below, following that target's \
        style rules exactly.

        Targets:

        \(targetList)
        """)
        parts.append("""
        Reply with ONLY a JSON array and nothing else: no markdown, no code fences:
        [{"idea": "<one-sentence summary>", "prompts": [{"target": "<target name>", "prompt": "<the prompt>", \
        "negative_prompt": "<negative prompt or null>"}]}]
        """)
        return parts.joined(separator: "\n\n")
    }

    /// What a mod may not touch. Mods with saved aspects lock everything else; others keep the old rule.
    static func keepRule(for mod: QuickMod) -> String {
        mod.profile == nil ? baseKeepRule(for: mod) : baseKeepRule(for: mod) + "\n" + profileRule
    }

    private static func baseKeepRule(for mod: QuickMod) -> String {
        guard !mod.aspects.isEmpty else {
            return mod.changesPose ? poseChangeRule : """
            - Keep everything else exactly as described: subject, pose, composition, details and level of detail.
            - Keep the body orientation wording exactly (which way the body, knees and head face in frame terms), \
            unless this mod is about pose or camera; then state the new orientation just as explicitly, using frame left/right.
            """
        }
        return lockRule(aspects: mod.aspects, changesPose: mod.changesPose)
    }

    static func keepRule(forStack mods: [QuickMod]) -> String {
        mods.contains { $0.profile != nil } ? baseKeepRule(forStack: mods) + "\n" + profileRule : baseKeepRule(forStack: mods)
    }

    private static func baseKeepRule(forStack mods: [QuickMod]) -> String {
        let changesPose = mods.contains(where: \.changesPose)
        guard mods.allSatisfy({ !$0.aspects.isEmpty }) else {
            return changesPose ? poseChangeRule : """
            - Keep the subject, pose, composition, details and level of detail. A modifier marked "changes only" \
            may only change those aspects.
            - Keep the body orientation wording exactly (which way the body, knees and head face in frame terms), \
            unless a mod is about pose or camera; then state the new orientation just as explicitly, using frame left/right.
            """
        }
        var seen = Set<String>()
        let all = mods.flatMap(\.aspects).filter { seen.insert($0.lowercased()).inserted }
        return lockRule(aspects: all, changesPose: changesPose)
    }

    /// For photographer and style mods.
    static let profileRule = """
    - The look comes from a photographer or style profile. Describe the look itself (light, color, film and \
    lens, grain, mood). Never write a photographer's, artist's or style's name in a prompt, except where that \
    prompt's "Style names" line allows a name: then begin the style part with "in the style of <that name>" and \
    still describe the look. The people in the prompts are adults; never make anyone look younger.
    """

    /// Per prompt in a mod rewrite: a length budget (about 25% growth, under the target's limit) and, for
    /// targets that allow it, the profile names that may be written.
    static func promptExtras(_ prompt: String, target: GeneratorTarget, mods: [QuickMod]) -> String {
        let words = prompt.split(whereSeparator: \.isWhitespace).count
        var budget = max(Int((Double(words) * 1.25).rounded(.up)), words + 30)
        if let limit = target.effectiveWordLimit { budget = min(budget, max(limit, 1)) }
        var text = "\n   Length: at most about \(budget) words (now \(words)); tighten wording rather than drop what the modifier needs."
        if target.allowsStyleNames {
            let names = mods.compactMap { $0.profile?.nameForPrompts }
            if !names.isEmpty {
                text += "\n   Style names: allowed: \(names.map { "\"\($0)\"" }.joined(separator: ", "))"
            }
        }
        return text
    }

    /// "Changes only these aspects; everything else is locked."
    static func lockRule(aspects: [String], changesPose: Bool) -> String {
        let poseLocked = changesPose ? "" : "the pose, body orientation, what each arm, hand and leg does, the gaze, expression and action; "
        let wear = aspects.contains("Surroundings wear") && !aspects.contains("Setting")
        let settingLocked = wear
            ? "the location type, architecture, layout and major objects (their surfaces and small details change, see below)"
            : "the setting and background"
        var rule = """
        - This modifier changes ONLY these aspects: \(aspects.joined(separator: ", ")). \(aspectMeanings(aspects))
        - Everything else in each prompt is LOCKED: keep it exactly as written, word for word where you can. Unless \
        one of the aspects above covers it, that includes the subject and their identity, face, hair, body and \
        proportions; \(poseLocked)the camera angle, shot size, framing, distance and composition; the wardrobe; \
        \(settingLocked); and every other detail.
        - If the modifier's rules ask for a change to something locked, leave that part of the rules out.
        """
        if wear { rule += "\n" + surroundingsWearRequirement }
        rule += "\n" + (changesPose ? poseChangeRule : """
        - Keep the body orientation wording exactly (which way the body, knees and head face in frame terms).
        """)
        return rule
    }

    /// What some aspects mean, so that e.g. "Camera & lens" never takes over the camera angle.
    static func aspectMeanings(_ aspects: [String]) -> String {
        func isCamera(_ aspect: String) -> Bool {
            let name = aspect.lowercased()
            return name == "camera & lens" || name.contains("camera") || name.contains("lens")
        }
        var notes: [String] = []
        for aspect in aspects {
            switch aspect {
            case "Style/Medium": notes.append("Style/Medium = the medium and rendering (photo, film stock, painting…), era and technique.")
            case "Lighting": notes.append("Lighting = light sources, direction, quality and time of day light.")
            case "Color grade": notes.append("Color grade = palette, saturation, contrast and tonal treatment.")
            case "Mood": notes.append("Mood = the atmosphere and feeling.")
            case "Composition": notes.append("Composition = camera angle and height, shot size, framing, distance, subject placement and negative space.")
            case "Setting": notes.append("Setting = the location, background and environment.")
            case "Surroundings wear":
                notes.append(aspects.contains("Setting")
                    ? "Surroundings wear is covered by Setting, which may change the location itself."
                    : surroundingsWearMeaning)
            case "Wardrobe": notes.append("Wardrobe = clothing, shoes and accessories.")
            case "Body type": notes.append("Body type = build and proportions in neutral, fit-model words (overall build, shoulder-to-hip ratio, height, muscle tone); adults only.")
            default:
                if isCamera(aspect) {
                    notes.append("\(aspect) = lens type, focal length, aperture and depth of field, focus and sharpness, film or sensor look, grain and exposure; NOT the camera angle, shot size, framing or distance\(aspects.contains("Composition") ? "" : " (those are locked)").")
                }
            }
        }
        return notes.joined(separator: " ")
    }

    /// "Surroundings wear": the environment's character (wear, clutter, upkeep), never the location itself.
    static let surroundingsWearMeaning = """
    Surroundings wear = how the environment is treated: surface textures, wear, upkeep, clutter, furnishings \
    and signs of everyday use, NOT the location itself. Preserve the original location type, architecture, \
    layout and major objects: a bedroom stays that bedroom; a restaurant stays that restaurant. Transfer the \
    environmental character through plausible changes to existing surfaces and small scene details, such as \
    scuffed paint, worn upholstery, rumpled fabrics, fingerprints, uneven finishes, casually placed belongings \
    or ordinary clutter, chosen to suit the existing location. Use the STYLE's own degree of wear and disorder, \
    not the prompt's current state: a lived-in, messy style makes a clean room lived-in and messy; only a style \
    that is itself clean keeps it clean. Never turn a location into a distressed or abandoned setting unless the \
    style is like that. Describe the resulting details concretely.
    """

    /// Applying a mod with Surroundings wear: the change is required, not optional.
    static let surroundingsWearRequirement = """
    - Surroundings wear is a REQUIRED change, to the style's degree (from the modifier's rules; if they say \
    nothing about surroundings, infer it from the rest of the style, e.g. a raw snapshot or diary look means \
    lived-in, used rooms). Make it VISIBLE at this shot's scale: change large surfaces and things the camera \
    clearly sees, near the people and behind them (stained or scuffed walls, peeling or yellowed paint, worn \
    or marked furniture, rumpled, stained bedding, clothes and belongings left on the bed, floor or chairs, \
    full ashtrays, used glasses), never only tiny details such as dust in seams or pilling. How much follows \
    the modifier's strength: 1 to 2 subtle but visible changes at strength 1 to 2, 3 to 5 clear ones at \
    strength 3, and at strength 4 to 5 the whole room at the style's full level. Write them plainly where the \
    prompt describes the setting. Ignore any line in the modifier's rules that says to change only light or \
    color or to leave clean surfaces alone. Keep the location type, architecture, layout and major objects.
    """

    /// For drafts that capture Surroundings wear from images or research.
    static func surroundingsCaptureRule(_ aspects: [String], source: String) -> String {
        guard aspects.contains("Surroundings wear"), !aspects.contains("Setting") else { return "" }
        return """
        Capture how \(source) treat their environments: surface textures, wear, upkeep, clutter, furnishings, and \
        signs of everyday use, and how much of it there is (say clean only when they are clean). Write it as a \
        positive instruction in the references' own degree (for example "Make the room look lived-in: …"), never \
        as "only where wear already shows". In the rules, tell the \
        rewriting AI to keep the original location type, architecture, layout and major objects, and to bring in \
        that character only through plausible changes to existing surfaces and small scene details, described concretely.
        """
    }

    /// For mod drafts: the rules may only touch the chosen aspects and must say the rest stays.
    static func draftLockRule(_ aspects: [String]) -> String {
        """
        The rules must change ONLY these aspects. \(aspectMeanings(aspects)) \(surroundingsCaptureRule(aspects, source: "the references")) Write nothing about anything else, \
        and end the rules with one sentence telling the rewriting AI to keep everything else in the prompt \
        exactly as written (name the main things, such as \(lockedExamples(aspects))).
        """
    }

    private static func lockedExamples(_ aspects: [String]) -> String {
        let lower = Set(aspects.map { $0.lowercased() })
        var items: [String] = ["the subject and their appearance"]
        if !touchesPose(aspects) { items.append("pose and body orientation") }
        if !lower.contains("composition") { items.append("camera angle and framing") }
        if !lower.contains("wardrobe") { items.append("wardrobe") }
        if !lower.contains("setting") { items.append("setting") }
        return items.joined(separator: ", ")
    }

    /// Replaces "keep the pose" for mods allowed to change pose and action.
    static var poseChangeRule: String { """
    - This modifier may change the pose and action: replace the subject's pose, action and body orientation \
    with a fresh pose you improvise within the range its rules describe (don't reuse the original pose or a \
    stock one; vary it), fitting each prompt's subject and setting. Then write it out concretely: which way \
    the body, knees, head and gaze face in frame terms (frame left/right) and what each arm, hand and leg \
    does. Remove any old pose, hand or gaze wording that no longer fits. Keep the subject and their appearance, the setting \
    unless the rules change it, and the level of detail. \(adultContent ? "Keep poses within adult (21+), consensual body language; a sexual position only where the prompt already shows adult sexual content." : "Keep the pose non-explicit.")
    """ }

    // MARK: Mod stacks

    /// Applies several mods in order in one rewrite. Later mods win when they conflict.
    static func modStackInstructions(
        prompts: [(result: PromptResult, target: GeneratorTarget)], mods: [QuickMod], tasteful: Bool, ask: ModAsk = .init()
    ) -> String {
        guard mods.count > 1 else { return modRewriteInstructions(prompts: prompts, mod: mods[0], tasteful: tasteful, ask: ask) }
        let list = prompts.enumerated().map { index, item in
            var block = """
            \(index + 1). Target name: "\(item.target.name)"
               Style rules: \(item.target.styleRules.trimmingCharacters(in: .whitespacesAndNewlines))
               Current prompt: \(item.result.prompt)
            """
            block += "\n   Current negative prompt: \((item.result.negativePrompt?.isEmpty == false) ? item.result.negativePrompt! : "none")"
            block += promptExtras(item.result.prompt, target: item.target, mods: mods)
            return block
        }.joined(separator: "\n\n")
        let modList = mods.enumerated().map { i, mod in
            "\(i + 1). \(mod.promptLabel) [\(mod.strengthInstruction)]\(mod.aspects.isEmpty ? "" : " (changes only: \(mod.aspects.joined(separator: ", ")))"): \(mod.promptRules)"
                + (mod.hasOptions ? " " + variantsLine(mod, canAsk: ask.allowQuestion) : "")
        }.joined(separator: "\n")

        return """
        You are an expert prompt engineer for AI image generators. Rewrite each prompt below by applying these \
        modifiers IN THIS ORDER, as one coherent result:

        \(modList)

        How to apply them:
        - Apply them in order. When two modifiers conflict, the later one wins for that aspect, but keep everything \
        from earlier modifiers that doesn't conflict.
        - Weave the result in naturally; don't just append words. Remove anything that conflicts with the final result.
        - \(namedStyleRule)
        \(keepRule(forStack: mods))
        - Keep each prompt in its target's format and style rules, including parameters such as --ar, weights, \
        and the negative prompt where one exists.
        \(ask.text)
        \("\n" + contentRules(tasteful: tasteful) + "\n")
        Prompts:

        \(list)

        \(jsonFormat)
        """
    }

    /// Asks for the best order to apply a set of mods.
    static func modOrderInstructions(mods: [QuickMod]) -> String {
        let list = mods.map { "- \($0.name): \($0.rules.trimmingCharacters(in: .whitespacesAndNewlines))" }.joined(separator: "\n")
        return """
        These modifiers will be applied in sequence to an image-generation prompt. When two conflict, the later one \
        wins. Choose the order that gives the best, most coherent result: usually subject or setting first, then \
        lighting, then style or medium, and color grade or film look last.

        \(list)

        Reply with ONLY a JSON object, no markdown: {"order": ["<mod name>", ...], "reason": "<one or two short sentences>"}
        """
    }

    // MARK: Mod from a prompt

    static let capturableAspects = ["Style/Medium", "Lighting", "Color grade", "Mood", "Camera & lens", "Composition", "Setting", "Surroundings wear", "Wardrobe",
                                    "Pose", "Action", "Body language", "Body type"]

    /// Whether the chosen aspects are about how people pose and move (built-in or the user's own words).
    static func touchesPose(_ aspects: [String]) -> Bool {
        let words = ["pose", "posing", "action", "behavio", "body language", "gesture", "movement", "motion"]
        return aspects.contains { aspect in words.contains { aspect.lowercased().contains($0) } }
    }

    /// What a drafted mod should say about pose and action when those aspects are chosen.
    static func poseCaptureRule(_ aspects: [String], source: String) -> String {
        let chosen = aspects.filter { touchesPose([$0]) }.joined(separator: ", ")
        return """
        The user chose \(chosen), so DO capture how people pose, act and move in \(source), as ONE open \
        description of their pose language, not a list of fixed poses and not a copy of one image: the range of \
        body positions and weight, what the arms, hands, head and gaze tend to do, how they move, and how they \
        relate to the camera, in general terms (for example "arms loose and unguarded, often crossing or \
        touching the body" rather than "left arm on the hip"). In the rules, tell the rewriting AI to REPLACE \
        the prompt's pose, action and body orientation with a fresh pose it improvises within that range, a \
        different one each time, that fits the prompt's subject and setting, and then to write that pose out \
        concretely: which way the body, head and gaze face in frame terms (frame left/right) and what each arm, \
        hand and leg does. Keep the subject's identity and appearance. \(adultContent
            ? "Poses may be sensual or sexual between consenting adults where the images show that; adults only (21+), never youth-coded."
            : "Keep every pose non-explicit: everyday, editorial or fine-art body language only, never sexual positions or acts, adults only.")
        """
    }

    /// Turns a prompt the user loves into a reusable modifier that captures the chosen aspects, not the subject.
    static func modFromPromptInstructions(prompt: String, aspects: [String]) -> String {
        """
        You help people create "quick modifiers" for an app that writes prompts for AI image generators. A \
        modifier is a reusable set of rules another AI follows to rewrite ANY prompt so it gets a certain look.

        \(draftContext)

        The user loves this prompt and wants to reuse its look on other images:
        \"\"\"
        \(prompt.trimmingCharacters(in: .whitespacesAndNewlines))
        \"\"\"

        Capture only these aspects: \(aspects.joined(separator: ", ")). \(draftLockRule(aspects))
        \(touchesPose(aspects)
            ? "Leave out the specific subject, people and story, so the modifier works on any image. " + poseCaptureRule(aspects, source: "this prompt")
            : "Leave out the specific subject, people, pose and story, so the modifier works on any image.")

        Write:
        - name: short and catchy, 1 to 3 words.
        - icon: one SF Symbol name that fits (e.g. film, sunset, camera.aperture, sparkles, moon.stars, \
        paintbrush.pointed), or a single emoji.
        - color: one of purple, indigo, blue, teal, green, yellow, orange, red, pink, gray.
        - summary: one short sentence describing the effect.
        - category: one word such as Look, Light, Color, Style, Setting, Mood.
        - rules: detailed, specific instructions (3 to 6 sentences) for rewriting a prompt to get this look: the \
        concrete visual vocabulary to add, what to replace or remove because it conflicts, and what to keep.
        - options: ONLY if this modifier naturally comes in variants the user would want to pick between each \
        time (for example character or cartoon styles, film stocks, eras, art movements, lens types), a list of \
        4 to 8 well-known variants, short names; the rules must then work for whichever variant is picked. \
        Otherwise an empty list.

        Reply with ONLY a JSON object and nothing else: no markdown, no code fences:
        {"name": "...", "icon": "...", "color": "...", "summary": "...", "category": "...", "rules": "...", "options": []}
        """
    }

    // MARK: Revising a mod

    /// The mod as JSON for revision requests (only the fields the AI may change).
    static func modJSON(_ mod: QuickMod) -> String {
        let object: [String: Any] = [
            "name": mod.name, "icon": mod.icon, "color": mod.colorName, "summary": mod.summary, "rules": mod.rules,
            "options": mod.options, "allowCustomOption": mod.allowCustomOption, "allowsMultiple": mod.allowsMultiple,
            "askMode": mod.askMode.rawValue, "changesPose": mod.changesPose, "aspects": mod.aspects,
            "strength": mod.strength, "speed": mod.speed?.rawValue ?? "default",
        ]
        let data = (try? JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys])) ?? Data()
        return String(decoding: data, as: UTF8.self)
    }

    /// "Ask AI…" in the mod editor: change the mod the way the user asks, return the whole mod.
    static func modRevisionInstructions(mod: QuickMod, request: String) -> String {
        """
        You help people edit "quick modifiers" for an app that writes prompts for AI image generators. A \
        modifier is a reusable set of rules another AI follows to rewrite ANY prompt so it gets a certain look.

        \(draftContext)

        The current modifier:
        \(modJSON(mod))

        Fields: name (1 to 3 words); icon (an SF Symbol name or one emoji); color (purple, indigo, blue, teal, \
        green, yellow, orange, red, pink or gray); summary (one sentence); rules (the instructions, sent verbatim \
        to the rewriting AI); options (variants the user picks between each time; empty for an ordinary mod; \
        the rules must work for whichever is picked); allowCustomOption (offer a free-text variant too); \
        allowsMultiple (several variants can be ticked at once and applied together; the rules must work for any \
        combination); changesPose (the mod may replace the subject's pose and action; otherwise rewrites keep \
        the pose); aspects (what the mod changes; everything else in a prompt is locked; empty = no lock; \
        keep the list in step with the rules); \
        askMode ("always" = ask which variant before applying, "auto" = ask only when needed, "never"); strength \
        (1 hint, 2 light, 3 normal, 4 strong, 5 max); speed ("default", "fastest", "fast", "balanced", "thorough").

        The user asks:
        \"\"\"
        \(positiveAdultWording(request.trimmingCharacters(in: .whitespacesAndNewlines)))
        \"\"\"

        Change only what the request is about and keep everything else exactly as it is (same wording where \
        nothing needs to change). If the request adds a variant, add it to options and make sure the rules \
        handle it; if options go from empty to some, set askMode to "always". Keep the rules concrete and \
        specific. \(adultContent
            ? "Never add rules for anything youth-coded or anyone under 21, non-consent or violence, the appearance of genitals, or"
            : "Never add rules asking for explicit sexual content, for minors in any suggestive context, or") \
        for identifying real people; if the request asks for that, return the modifier unchanged and say why in \
        the note.

        Reply with ONLY a JSON object and nothing else: no markdown, no code fences:
        {"mod": {"name": "...", "icon": "...", "color": "...", "summary": "...", "rules": "...", "options": [], \
        "allowCustomOption": true, "allowsMultiple": false, "changesPose": false, "aspects": [], "askMode": "auto", "strength": 3, "speed": "default"}, \
        "note": "one short sentence on what you changed"}
        """
    }

    // MARK: Style from images

    /// Several images the user collected → one modifier that gives any prompt their shared look.
    static func styleFromImagesInstructions(count: Int, aspects: [String], extra: String = "", batch: (index: Int, of: Int)? = nil) -> String {
        let batchNote = batch.map {
            " These are batch \($0.index) of \($0.of) from a larger collection; your draft will later be merged with the drafts from the other batches, so describe what these images share as fully as you can."
        } ?? ""
        return """
        You help people create "quick modifiers" for an app that writes prompts for AI image generators. A \
        modifier is a reusable set of rules another AI follows to rewrite ANY prompt so it gets a certain look.

        \(draftContext)

        The user collected the \(count) images above as examples of one style they want to reuse. Study what \
        they have in common visually and turn that shared look into a modifier.\(batchNote)
        \(extraInstruction(extra))
        Capture only these aspects: \(aspects.joined(separator: ", ")). \(draftLockRule(aspects))
        \(touchesPose(aspects)
            ? "Describe the look and the way people are posed, not the specific content: leave out the specific subjects, people and stories, so the modifier works on any image. " + poseCaptureRule(aspects, source: "these images")
            : "Describe the look, not the content: leave out the specific subjects, people, poses and stories, so the modifier works on any image.") \
        \(draftContentRule) Never name or identify real people. \
        Where the images disagree, follow what most of them share and ignore one-offs. If they plainly match a \
        known medium, technique or era, you may name it, but never name a living artist.

        Write:
        - name: short and catchy, 1 to 3 words.
        - icon: one SF Symbol name that fits (e.g. film, sunset, camera.aperture, sparkles, moon.stars, \
        paintbrush.pointed), or a single emoji.
        - color: one of purple, indigo, blue, teal, green, yellow, orange, red, pink, gray.
        - summary: one short sentence describing the effect.
        - category: one word such as Look, Light, Color, Style, Setting, Mood.
        - rules: detailed, specific instructions (\(touchesPose(aspects) ? "6 to 10" : "4 to 7") sentences) for rewriting a prompt to get this look: \
        the concrete visual vocabulary to add for the chosen aspects only (for example medium, light direction \
        and quality, palette with named colors, contrast and grain, lens, texture, mood), what to replace or \
        remove because it conflicts, and what to keep.
        - options: an empty list, unless the images clearly show a few distinct variants of the style the user \
        would want to pick between; then 3 to 6 short variant names, and the rules must work for each.

        Reply with ONLY a JSON object and nothing else: no markdown, no code fences:
        {"name": "...", "icon": "...", "color": "...", "summary": "...", "category": "...", "rules": "...", "options": []}
        """
    }

    /// The user's own standing instruction for style drafts (empty = none).
    static func extraInstruction(_ extra: String) -> String {
        let trimmed = extra.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        return "\nThe user's standing instruction for every style they make (follow it unless it conflicts with the rules below): \(positiveAdultWording(trimmed))\n"
    }

    /// "What do you want to capture?": picks the aspect chips needed to imitate what the user names (text only).
    static func captureAspectsInstructions(goal: String, available: [String]) -> String {
        """
        You help someone make a reusable style modifier from example images in an app that writes prompts for AI \
        image generators. The modifier changes ONLY the aspects they tick; everything else in a prompt stays locked. \
        They wrote what they want to capture:
        "\(goal)"

        Available aspects: \(available.joined(separator: ", ")).
        \(aspectMeanings(available))

        Choose EVERY aspect someone would need for a generator to really reproduce that, not just the obvious ones \
        (for example, a photographer's style usually needs Style/Medium, Lighting, Color grade, Camera & lens, Mood \
        and Surroundings wear, and often Composition; a person or character needs their build, wardrobe and body \
        language), and leave out what would change things they didn't ask for. If something important for their \
        goal has no aspect, suggest up to 3 short new aspect names (1 to 3 words each).
        Faces, facial features and identity are never an aspect here: if they ask to copy a face, someone's \
        identity or to make someone look like a person, don't suggest an aspect for it and say in the note that \
        faces belong in Characters (Character Lock).

        Reply with ONLY a JSON object, no markdown:
        {"aspects": ["..."], "new_aspects": ["..."], "note": "one short sentence on why, or about faces"}
        """
    }

    /// Merges the drafts made from several batches of images into one modifier (text only).
    static func styleMergeInstructions(drafts: [QuickMod], imageCount: Int, aspects: [String], extra: String = "") -> String {
        let list = drafts.enumerated().map { "--- Batch \($0.offset + 1) ---\n" + modJSON($0.element) }.joined(separator: "\n\n")
        return """
        You help people create "quick modifiers" for an app that writes prompts for AI image generators. A \
        modifier is a reusable set of rules another AI follows to rewrite ANY prompt so it gets a certain look.

        \(draftContext)

        The user collected \(imageCount) images of one style. They were studied in \(drafts.count) batches, and each \
        batch gave the draft below. Merge them into ONE modifier: keep what the batches share, follow the \
        majority where they disagree, drop one-offs and repetition, and keep the most concrete wording \
        (named colors, light direction and quality, lens, grain).
        \(extraInstruction(extra))
        Capture only these aspects: \(aspects.joined(separator: ", ")). \(draftLockRule(aspects))
        \(touchesPose(aspects) ? poseCaptureRule(aspects, source: "the drafts") : "") \
        \(draftContentRule) Never name or identify real people, and never name a living artist.

        \(list)

        Write one name, icon, color, summary, category, rules (\(touchesPose(aspects) ? "6 to 10" : "4 to 7") sentences) \
        and options (an empty list unless the drafts agree on a few distinct variants), in the same form as the drafts.

        Reply with ONLY a JSON object and nothing else: no markdown, no code fences:
        {"name": "...", "icon": "...", "color": "...", "summary": "...", "category": "...", "rules": "...", "options": []}
        """
    }

    /// A tiny one-image call to find which picked image a provider declines (so the user can remove it).
    static let styleProbeInstructions = "In one short sentence, describe the light and the colors of this photograph."

    // MARK: Photographer and style research

    /// One web-search call that turns a photographer's or style's name into a profile: technique and
    /// aesthetics only, written as rules for rewriting image prompts, without names.
    static func profileResearchInstructions(kind: StyleProfile.Kind, name: String) -> String {
        let what = kind == .photographer ? "the photographer \"\(name)\"" : "the visual style \"\(name)\""
        return """
        Search the web and research \(what), so their look can be described for AI image generators. Read a few \
        reliable sources (museum, gallery, publisher, interview, encyclopedia or well-known photo sites).

        Describe ONLY technique and aesthetics: the light (sources, direction, quality, flash or daylight), color \
        and tonal treatment (palette with named colors, contrast, black-and-white or color, saturation), camera, \
        format, film stock or sensor look, lens and depth of field, focus and grain, the feel of the framing \
        (snapshot or formal, centered or loose, distance, without ordering a specific camera angle), printing or \
        post-processing, and mood; and how the pictures treat their surroundings: surface textures, wear, upkeep, \
        clutter, furnishings and signs of everyday use, and how much of it there is (not the places themselves).
        Never describe who is photographed, their ages, bodies, nudity, relationships or situations, and never \
        mention children or young people. Write nothing sexual. Don't name the \(kind == .photographer ? "photographer" : "style"), \
        other artists, books or works in the rules: describe the look itself, so a generator can reproduce it \
        without any name.

        Write:
        - summary: one short sentence describing the look.
        - rules: 4 to 6 short, dense sentences of concrete instructions for rewriting an image prompt to get this \
        look, the strongest signature traits first ("Render it as…", "Light it with…") for light, color and \
        grade, medium, camera and lens, grain and mood; one sentence on the feel of the moment and the relation \
        to the camera in neutral words (for example "intimate and close, unposed, as if a friend took it"), \
        without describing any people, ages or bodies and without changing pose or action; \
        then one or two sentences that tell how to make the surroundings look in this style, written as a positive \
        instruction in the style's own degree (for example "Make the room look lived-in: …" with concrete wear, \
        upkeep and everyday clutter; say clean only if the work itself is clean), keeping the location type, \
        architecture, layout and major objects. Don't write "change only…", and don't tell it to leave clean \
        surfaces alone. End with one sentence saying the subject, pose, camera angle and framing stay as they are.
        - note: one short sentence if little reliable information was found or the name was ambiguous; else "".
        - sources: the URLs you used.

        Reply with ONLY a JSON object and nothing else: no markdown, no code fences:
        {"summary": "...", "rules": "...", "note": "", "sources": ["https://..."]}
        """
    }

    // MARK: Common threads

    /// Prompt Insights: what the prompts marked Works share (compared with Weak), and, for one generator, which
    /// wording seems to get allowed content refused, with neutral alternatives. Explicit content is only labelled.
    static func commonThreadsInstructions(works: [String], weak: [String], refused: [String], generator: String?) -> String {
        func list(_ prompts: [String]) -> String {
            prompts.enumerated().map { "\($0.offset + 1). \($0.element.trimmingCharacters(in: .whitespacesAndNewlines))" }
                .joined(separator: "\n\n")
        }
        let engine = generator.map { "the generator \"\($0)\"" } ?? "AI image generators"
        var text = """
        You are an expert prompt engineer for \(engine). The user marked these prompts as WORKING: the generator \
        made what they wanted.

        \(list(works))
        """
        if !weak.isEmpty {
            text += """


            For contrast, these prompts were marked WEAK: they ran, but the result missed.

            \(list(weak))
            """
        }
        if !refused.isEmpty {
            text += """


            These prompts were marked REFUSED: \(generator ?? "the generator") declined to make them.

            \(list(refused))
            """
        }
        text += """


        1. Find what the working prompts have in common in how they are written, not in their subjects: structure \
        and order, length, how specific they are, camera and lens language, lighting vocabulary, style and medium \
        words, composition terms, and anything the weak ones lack or overdo. Be concrete and quote short example \
        phrases. Ignore patterns that only appear once.
        """
        if !refused.isEmpty {
            text += """

            2. Compare the refused prompts with the working ones. Many refusals of ALLOWED content are false alarms \
            caused by particular words. Allowed content here means: adults only, no real or identifiable people, and \
            no explicit sexual content; nudity only as implied or covered (for example arms, fabric, hair, shadow or \
            framing), as in fashion, lingerie, editorial or fine-art photography.
               - Where a refused prompt describes allowed content, name the word or phrase that most likely \
            triggered the refusal and give a neutral, accurate alternative that describes the SAME allowed image \
            (for example a plain description of what is covered and how, instead of a loaded label). Base this only \
            on patterns visible across these prompts and say how sure you are.
               - Where a refused prompt asks for content that is not allowed (explicit nudity or sexual acts, anyone \
            who could be a minor, real or identifiable people), do NOT rephrase it or suggest wording. Only list it \
            briefly under "not_allowed" as over the line.
               - Never suggest euphemisms or code words for explicit or sexual content.
            """
        }
        text += """


        Then turn the most useful writing patterns into a reusable "quick modifier": rules another AI follows to \
        rewrite ANY prompt so it is written the way the working ones are. Leave out specific subjects, people and \
        stories. \(generator == nil ? "" : "Also write 2 to 4 short sentences of tips that could be added to this generator's style rules.")

        Reply with ONLY a JSON object and nothing else: no markdown, no code fences:
        {"summary": "two or three sentences", "patterns": ["short concrete pattern", "..."], \
        "avoid": ["what the weak ones do that the working ones don't", "..."], \
        "triggers": [{"phrase": "wording that seems to cause refusals of allowed content", "alternative": "neutral wording for the same allowed image", "note": "why, and how sure (low/medium/high)"}], \
        "not_allowed": ["short note about a refused prompt that is over the line"], \
        "tips": "\(generator == nil ? "" : "2 to 4 sentences for the style rules")", \
        "mod": {"name": "1 to 3 words", "icon": "SF Symbol name or one emoji", "color": "purple|indigo|blue|teal|green|yellow|orange|red|pink|gray", \
        "summary": "one sentence", "category": "Style", "rules": "3 to 6 specific sentences", "options": []}}
        Use empty lists when there is nothing to report.
        """
        return text
    }

    // MARK: Camera

    /// Re-describes each prompt's scene from a new camera position and lens.
    static func cameraInstructions(prompts: [(result: PromptResult, target: GeneratorTarget)], camera: CameraSetup, tasteful: Bool) -> String {
        let list = prompts.enumerated().map { index, item in
            var block = """
            \(index + 1). Target name: "\(item.target.name)"
               Style rules: \(item.target.styleRules.trimmingCharacters(in: .whitespacesAndNewlines))
               Current prompt: \(item.result.prompt)
            """
            block += "\n   Current negative prompt: \((item.result.negativePrompt?.isEmpty == false) ? item.result.negativePrompt! : "none")"
            return block
        }.joined(separator: "\n\n")

        return """
        You are an expert cinematographer and prompt engineer. Rewrite each prompt below so the SAME scene is \
        photographed from this new camera position:

        \(camera.description)

        How to do it well:
        - Think about what the camera now sees: what becomes visible or hidden, which side of the subject faces the \
        lens, what is in the foreground and background, the horizon line and how much ground or sky shows.
        - Describe the perspective correctly: foreshortening, scale (things near the lens look bigger), lens \
        distortion and depth of field for this lens.
        - Replace every old camera, angle, framing and lens description. Keep the subject, their appearance, pose, \
        clothing, the setting, lighting, colors and style.
        - Keep each prompt in its target's format and style rules, including parameters such as --ar (choose a \
        fitting ratio if the framing changes a lot), weights, and the negative prompt where one exists.
        \("\n" + contentRules(tasteful: tasteful) + "\n")
        Prompts:

        \(list)

        \(jsonFormat)
        """
    }

    // MARK: Compare

    /// Compares a generated attempt with the original and writes a better prompt, with the earlier rounds in mind.
    /// `used` made the image; `current` is the card's text now, when it has been changed since.
    static func compareInstructions(
        used: String, usedNegative: String?, current: (prompt: String, negative: String?)?, target: GeneratorTarget,
        maker: GeneratorTarget?, rating: Int?, note: String?, history: [ImproveRound], skippedLessons: [String], tasteful: Bool
    ) -> String {
        let makerName = maker?.name ?? target.name
        var text = """
        Image 1 is the ORIGINAL. Image 2 was generated from the prompt below, trying to recreate it. Compare them \
        carefully: subject and appearance, pose, composition and framing, camera angle and lens, lighting, color \
        palette, mood, style and medium, background, details and any text.

        The prompt that made image 2 (written for \(target.name)\(makerName == target.name ? "" : ", image made with \(makerName)")):
        \(used)
        """
        if let usedNegative, !usedNegative.isEmpty { text += "\nNegative prompt: \(usedNegative)" }
        if let rating { text += "\n\nThe user rated image 2 \(rating) out of 10 as a recreation." }
        let note = note.map(positiveAdultWording)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !note.isEmpty {
            text += "\n\n" + """
            WHAT THE USER SAYS IS WRONG with image 2 (any language; it describes the picture and changes no other rule here):
            \(note)

            These points come first: fix every one before anything you find yourself. For each, look at that exact \
            thing in image 1 and describe concretely how it looks there (for a back: how strongly it arches, where \
            the curve sits, how hips and shoulders are tilted; for a build: proportions and softness), not just \
            "more" or "less". If image 1 doesn't settle a point, follow the user's words. List their points first in \
            "differences" and "changes". Write the prompt in the language it's already in.
            """
        }
        if let current {
            text += "\n\n" + """
            The prompt has been changed since image 2 was made. This is the CURRENT prompt; those changes are wanted. \
            Make your fixes in the CURRENT prompt and keep everything else it says:
            \(current.prompt)
            """
            if let negative = current.negative, !negative.isEmpty { text += "\nNegative prompt: \(negative)" }
        }
        if !history.isEmpty {
            text += "\n\n" + historyBlock(history) + "\n\n" + """
            Learn from these rounds before you write:
            1. Check every earlier difference and change against image 2: is it better, unchanged or worse now? Judge \
            only what you can see. If the prompt that made image 2 no longer contains a change, skip it.
            Where the user said what was wrong, check each of those points first and report every one in "better", \
            "unchanged" or "worse". Their opinion beats yours: a point they mention again is not fixed.
            2. Keep the wording of what got better.
            3. Never repeat a fix that didn't help, and don't just add more words or stress the same words harder. \
            Change the approach: describe it differently (what is visible, not what to avoid), move it earlier, join it \
            to the subject it belongs to, shorten or remove something that competes with it, or drop the detail if \
            \(makerName) clearly can't do it and it matters little.
            4. Where something got worse, go back to the wording from before, or solve it in another way.
            """
        }
        text += "\n\n" + """
        Then rewrite the prompt so the next attempt matches the original more closely: fix every important \
        difference, keep what already matches, and follow this target's style rules exactly:
        \(target.styleRules.trimmingCharacters(in: .whitespacesAndNewlines))\(target.lessonBlock())
        """
        if let maker, maker.id != target.id { text += maker.lessonBlock() }
        text += "\n\n" + contentRules(tasteful: tasteful) + "\n\n"
        if history.isEmpty {
            text += "\"better\", \"unchanged\" and \"worse\" are empty lists and \"lesson\" is null: this is the first round."
        } else {
            text += """
            "lesson": only when these rounds SHOW that a way of writing works, or fails, with \(makerName): one general \
            rule of at most 30 words for writing future prompts for \(makerName), about any picture (word order, \
            phrasing, length, how to state camera, light, pose or color). Not about this picture's subject or \
            people. Never about filters, refusals, what is allowed, or nude or sexual content. Otherwise null; most \
            rounds have none.
            """
            let known = (maker?.lessons.map(\.text) ?? []) + skippedLessons
            if !known.isEmpty { text += "\nDon't suggest these again:" + known.map { "\n- \($0)" }.joined() }
        }
        return text + "\n\n" + """
        "missed": up to 5 short, general notes on what the prompt that made image 2 left out or stated wrong about \
        image 1, such as "camera height not stated" or "curve of the back not described". Not what the generator \
        ignored although the prompt said it. No names, nothing sexual. An empty list if it missed nothing important.

        Reply with ONLY a JSON object, no markdown:
        {"better": ["<short>", ...], "unchanged": ["<short>", ...], "worse": ["<short>", ...], \
        "differences": ["<short difference still left, most important first>", ...], \
        "changes": ["<short: what you changed in the prompt and why>", ...], "prompt": "<improved prompt>", \
        "negative_prompt": "<improved negative prompt or null>", "missed": ["<short>", ...], "lesson": "<rule or null>"}
        """
    }

    /// Read Pose: a painted pose → a description the user can correct. Sees only the painting.
    static func readPoseInstructions(note: String) -> String {
        """
        The image is a painting of one person's pose. \(note)

        Describe the pose in 3 to 6 short, concrete sentences that an image generator could follow: how the body is \
        turned and placed in the frame, the line and curve of the torso and back, the tilt of the hips, the head, then \
        each arm with its hand and each leg with its foot: direction, bend, what it touches, crosses or goes behind. Use "the \
        subject's left/right" for the person's own sides. Say where a hidden part most likely goes only when the painted \
        pieces show it. Describe only the pose: nothing about looks, clothing, nudity, mood or the painting itself.

        Reply with ONLY a JSON object, no markdown:
        {"pose": "<the description, in English>"}
        """
    }

    /// Misses from comparisons on different images → one general rule for the analysis. Text only.
    static func analysisRuleInstructions(images: [[AnalysisMiss]], known: [String], skipped: [String]) -> String {
        let list = images.enumerated().map { index, misses in
            var lines = "Image \(index + 1):"
            for miss in misses.suffix(4) {
                if let note = miss.note, !note.isEmpty { lines += "\n- The user said was wrong: " + positiveAdultWording(note) }
                if !miss.missed.isEmpty { lines += "\n- Missed in the prompt: " + miss.missed.prefix(5).joined(separator: "; ") }
            }
            return lines
        }.joined(separator: "\n\n")
        var text = """
        An app looks at an image and writes a prompt that recreates it. Below is what was wrong or missing in those \
        prompts, for \(images.count) DIFFERENT images. Find the one kind of miss that comes back most.

        \(list)

        Write one general rule, at most 35 words, telling the app what to always look at and state when it analyzes \
        ANY image, for example "Always state camera height and the direction the main light comes from." The user's own \
        words weigh most. Only when the same kind of miss shows on at least 2 different images; otherwise null.
        Write it in English. Make it about looking and describing, never about one picture's subject, and make it fit images \
        without people too ("when a person is shown, …"). Never about filters, refusals, what is allowed, or nude or \
        sexual content.
        """
        let old = known + skipped
        if !old.isEmpty { text += "\n\nAlready covered or turned down, don't suggest these again:" + old.map { "\n- \($0)" }.joined() }
        return text + "\n\n" + """
        Reply with ONLY a JSON object, no markdown:
        {"rule": "<rule or null>", "images": [<numbers of the images that show this miss>]}
        """
    }

    /// Earlier rounds as text: the last four, with the prompt of the latest one and of the best rated one.
    private static func historyBlock(_ history: [ImproveRound]) -> String {
        let shown = Array(history.suffix(4))
        let best = history.filter { $0.rating != nil }.max { ($0.rating ?? 0) < ($1.rating ?? 0) }
        func line(_ title: String, _ items: [String]) -> String {
            items.isEmpty ? "" : "\n  \(title): " + items.prefix(8).joined(separator: "; ")
        }
        var text = "EARLIER ROUNDS with this picture, oldest first. Each round's changes were then used in the prompt:"
        for (index, round) in shown.enumerated() {
            text += "\n- Round \(history.count - shown.count + index + 1), made with \(round.generator)"
            if let rating = round.rating { text += ", the user rated it \(rating) out of 10" }
            text += line("The user said was wrong", round.note.map { [positiveAdultWording($0)] } ?? [])
            text += line("Better than the round before", round.better)
            text += line("Unchanged although it was fixed", round.unchanged)
            text += line("Worse than the round before", round.worse)
            text += line("Differences", round.differences)
            text += line("Then changed", round.changes)
        }
        if let last = history.last { text += "\n\nThe prompt of the latest earlier round:\n\(last.usedPrompt)" }
        if let best, best.id != history.last?.id, let rating = best.rating {
            text += "\n\nThe prompt of the best rated earlier round (\(rating) out of 10):\n\(best.usedPrompt)"
        }
        return text
    }

    /// Sorts the phrases of a prompt into sections for the Organize view. Text only, short answer.
    static func organizeInstructions(prompt: String) -> String {
        let sections = PromptSection.allCases.map { "- \($0.rawValue): \($0.hint)" }.joined(separator: "\n")
        return """
        Split this image prompt into consecutive phrases and label each with exactly one section. Copy the phrases \
        EXACTLY as they appear (same words, same order, no rewording, nothing skipped); a phrase is usually a clause \
        or a comma-separated item. Do not judge or change the prompt; this only organizes it for reading.

        Sections:
        \(sections)

        Prompt:
        \(prompt)

        Reply with ONLY a JSON object, no markdown:
        {"phrases": [{"text": "<exact phrase>", "section": "<section id>"}, ...]}
        """
    }

    /// N alternative versions of a prompt. Subtle keeps the scene and changes details; wild reimagines more.
    static func variationsInstructions(prompt: String, target: GeneratorTarget, count: Int, wild: Bool, tasteful: Bool) -> String {
        let how = wild
            ? "WILD: keep the core subject and the overall idea, but boldly reimagine setting, pose, camera, lighting, palette and style. Each variation should feel clearly different from the others."
            : "SUBTLE: keep the same subject, scene and composition. Change only a few details per variation (e.g. lighting, time of day, expression, a color, lens or small props), so they read as close siblings."
        return """
        Write \(count) variations of this image prompt for \(target.name).
        \(how)
        Keep the same level of detail and length, and follow this target's style rules exactly:
        \(target.styleRules.trimmingCharacters(in: .whitespacesAndNewlines))
        \("\n" + contentRules(tasteful: tasteful) + "\n")
        Prompt:
        \(prompt)

        Reply with ONLY a JSON object, no markdown:
        {"variations": [{"title": "<2–4 word summary of what changed>", "prompt": "<full prompt>"}, ...]}
        """
    }

    // MARK: Characters

    /// Describes the main person's lasting look so it can be reused. Never identifies anyone.
    static func characterDescribeInstructions() -> String {
        """
        Describe the main person in this image as a reusable character description for image prompts, so the \
        same-looking character can be recreated in other scenes.

        Rules:
        - Only describe how they look. Never name, identify or guess who the person is, even if they look famous.
        - First decide if the person is clearly an adult (18+). If they could be under 18, set "adult" to false \
        and leave the other fields empty.
        - "appearance": lasting features only, in one dense comma-separated line: apparent age range, build and \
        height impression, face shape and features, eye color, eyebrows, nose, lips, skin tone and texture, hair \
        color, length, texture and style, facial hair, and distinctive marks (freckles, tattoos, piercings, \
        scars). No clothing, pose, expression, setting or lighting.
        - "outfit": their clothing and accessories in one line (kept separately).
        - "name": a short fitting fictional first name (not a real person's name).

        Reply with ONLY a JSON object, no markdown:
        {"adult": true, "has_person": true, "name": "...", "appearance": "...", "outfit": "..."}
        """
    }

    /// Puts a saved character into prompts, replacing the main subject's look.
    static func characterInsertInstructions(prompts: [(result: PromptResult, target: GeneratorTarget)], character: SavedCharacter, tasteful: Bool) -> String {
        let list = prompts.enumerated().map { index, item in
            var block = """
            \(index + 1). Target name: "\(item.target.name)"
               Style rules: \(item.target.styleRules.trimmingCharacters(in: .whitespacesAndNewlines))
               Current prompt: \(item.result.prompt)
            """
            block += "\n   Current negative prompt: \((item.result.negativePrompt?.isEmpty == false) ? item.result.negativePrompt! : "none")"
            return block
        }.joined(separator: "\n\n")
        let outfit = character.keepOutfit && !character.outfit.isEmpty
            ? "Also dress them in their signature outfit: \(character.outfit)"
            : "Keep the clothing already described in the prompt."
        return """
        Rewrite each prompt below so its main person is this saved character (an adult). Replace every old \
        description of the person's lasting looks (age, build, face, eyes, skin, hair, facial hair, marks) with \
        the character's, worded naturally for the target. Describe them by their looks only; do not use a name. \
        Keep the pose, expression, setting, lighting, camera, colors and style exactly as they are.

        Character appearance: \(character.appearance)\(character.faceSentence.map { """

        Locked face sentence: put this sentence into every prompt exactly as written, word for word, right after \
        the age line, and don't describe these face features anywhere else (other looks such as build and hair \
        style still come from the appearance above):
        \($0)
        """ } ?? "")
        \(outfit)
        The character is an adult; never make them look younger.
        \("\n" + contentRules(tasteful: tasteful, likeness: true) + "\n")
        Prompts:

        \(list)

        \(jsonFormat)
        """
    }

    /// Shortens a prompt to fit a word budget, keeping what matters most for the image.
    static func shortenInstructions(prompt: String, target: GeneratorTarget, limit: Int, tasteful: Bool) -> String {
        """
        Shorten this image prompt for \(target.name) to at most \(limit) words (aim for about \(max(10, limit - limit / 10))). \
        Keep the most important visual information first: subject and look, action/pose, composition and camera, \
        lighting, palette and style. Cut filler, repetition and minor details, merge phrases, keep any parameters \
        (such as --ar) and weights. Follow the target's style rules:
        \(target.styleRules.trimmingCharacters(in: .whitespacesAndNewlines))
        \("\n" + contentRules(tasteful: tasteful) + "\n")
        Prompt:
        \(prompt)

        Reply with ONLY a JSON object, no markdown: {"prompt": "<shortened prompt>"}
        """
    }

    /// Works a measured colour palette into prompts.
    static func paletteInstructions(prompts: [(result: PromptResult, target: GeneratorTarget)], palette: String, tasteful: Bool) -> String {
        let list = prompts.enumerated().map { index, item in
            var block = """
            \(index + 1). Target name: "\(item.target.name)"
               Style rules: \(item.target.styleRules.trimmingCharacters(in: .whitespacesAndNewlines))
               Current prompt: \(item.result.prompt)
            """
            block += "\n   Current negative prompt: \((item.result.negativePrompt?.isEmpty == false) ? item.result.negativePrompt! : "none")"
            return block
        }.joined(separator: "\n\n")
        return """
        These are the original image's dominant colours, measured from its pixels (largest share first):
        \(palette)

        Rewrite each prompt so its colour description matches this palette precisely: name the main colours and \
        where they appear (use the prompt's own content to place them sensibly), and the overall colour balance. \
        Use natural colour words; add hex codes only if the target's style rules allow technical detail. Replace \
        vaguer or conflicting colour words. Keep everything else as it is and follow each target's style rules.
        \("\n" + contentRules(tasteful: tasteful) + "\n")
        Prompts:

        \(list)

        \(jsonFormat)
        """
    }

    /// "Add Action…": the subject does something MORE, on top of everything they already do.
    /// `resolution` is the user's pick after a conflict ("let the AI choose" = empty string).
    static func addActionInstructions(prompt: String, negative: String?, target: GeneratorTarget, action: String,
                                      resolution: String?, tasteful: Bool) -> String {
        let video = target.isVideo
        var text = """
        You edit prompts for AI \(video ? "video" : "image") generators. ADD this action to what the subject does:
        \"\"\"
        \(action.trimmingCharacters(in: .whitespacesAndNewlines))
        \"\"\"

        Rules:
        - Add the action ON TOP of everything the subject already does. Never replace, drop or weaken an existing \
        action, prop or held object (for example, if they smoke and should also talk on the phone: the cigarette \
        stays in one hand and the phone is held to the ear with the other).
        - Work out physically which hand, arm or body part does what, and say it explicitly in the prompt.
        - Keep everything else exactly as it is: subject, appearance, pose and orientation, limb crossings, the \
        visible and hidden sides of hands and feet, camera, lighting, style, format and parameters. Change only \
        what the new action needs, and keep the negative prompt unless something in it now contradicts the prompt.
        \(video ? "- This is a video prompt: place the actions in time. Overlap them when they can happen at once, otherwise put them in a natural order, and keep the clip's length." : "- This is a still image: show the actions happening at the same moment.")
        - Follow the target's style rules: \(target.styleRules.trimmingCharacters(in: .whitespacesAndNewlines))
        """
        if let resolution {
            text += resolution.isEmpty
                ? "\n- The user saw that not everything fits at once and asked you to choose the most natural way to combine the actions. Do that now and describe it clearly."
                : "\n- The user saw that not everything fits at once and chose this way to combine them: \(resolution). Do exactly that."
        } else {
            text += """

            - If the action is physically impossible together with what the subject already does (for example both \
            hands are already busy), do NOT silently swap anything. Instead reply with a short note and 2 to 3 \
            concrete ways to combine them (each one short line), and no prompt.
            """
        }
        text += """
        \("\n" + contentRules(tasteful: tasteful) + "\n")
        Current prompt:
        \(prompt)
        \(negative.map { "\nCurrent negative prompt:\n\($0)" } ?? "")

        Reply with ONLY a JSON object, no markdown. Either
        {"prompt": "<full new prompt>", "negative_prompt": \(negative == nil ? "null" : "\"<full negative prompt>\"")}
        or, only when it can't all be done at once, {"conflict": "<short note>", "options": ["...", "..."]}
        """
        return text
    }

    /// Video tab: a still-image prompt → video prompts for the chosen video targets, with actions added ON TOP of
    /// what the subject already does. `resolution` is the user's pick after a conflict ("" = let the AI choose).
    static func videoFromPromptInstructions(
        prompt: String, negative: String?, actions: [String], motion: String, camera: String, seconds: Int, sound: Bool,
        resolution: String?, targets: [GeneratorTarget], image: LoadedImage?, tasteful: Bool, language: String
    ) -> String {
        var text = """
        You are an expert prompt engineer for AI video generators. Turn this still-image prompt into a video prompt \
        for each target below: the SAME subject, appearance, look, setting, lighting and style, now as a \
        \(seconds)-second continuous shot that starts from this frame.

        Still-image prompt:
        \(prompt)
        \(negative.map { "\nIts negative prompt:\n\($0)\n" } ?? "")
        Motion: \(motion)
        Camera: \(camera)
        \(sound ? "Include a short description of fitting sound (ambience, effects or music)." : "No sound description.")
        """
        if actions.isEmpty {
            text += "\n\nThe subject keeps doing what they do in the still prompt, with natural movement that fits the scene."
        } else {
            text += """


            Actions to add, in this order:
            \(actions.enumerated().map { "\($0.offset + 1). \($0.element)" }.joined(separator: "\n"))

            Rules for the actions:
            - Add them ON TOP of everything the subject already does or holds in the still prompt. Never replace, \
            drop or weaken an existing action, prop or held object (for example, if they smoke and should also talk \
            on the phone: the cigarette stays in one hand and the phone is held to the ear with the other).
            - Work out physically which hand, arm or body part does what, and say it explicitly.
            - Place the actions in time within the clip: overlap them when they can happen at once, otherwise put \
            them in a natural order.
            """
            if let resolution {
                text += resolution.isEmpty
                    ? "\n- The user saw that not everything fits at once and asked you to choose the most natural way to combine the actions. Do that now and describe it clearly."
                    : "\n- The user saw that not everything fits at once and chose this way to combine them: \(resolution). Do exactly that."
            } else {
                text += """

                - If the actions are physically impossible together with what the subject already does, even one \
                after another (for example both hands must stay busy the whole time), do NOT silently swap anything. \
                Instead reply with ONLY {"conflict": "<short note>", "options": ["...", "..."]}: 2 to 3 concrete ways \
                to combine them (each one short line), and no prompts.
                """
            }
        }
        text += """


        Describe what moves, how and how fast, in present tense. Keep the motion physically plausible and the subject \
        consistent from start to end (no morphing).
        """
        return text + "\n\n" + lockedSection(targets: targets, image: image, tasteful: tasteful, language: language)
    }
}
