# CLAUDE.md: working on Artistic Voyeur

A native macOS SwiftUI app (macOS 26+, Liquid Glass) that analyzes an image with an AI vision model and writes recreation prompts per image generator ("target"), with Quick Mods, History and per-prompt Timelines. See README.md for features.

## Build and run

- The project is generated with **XcodeGen** from `project.yml`. Run `xcodegen generate` after adding or removing files.
- Build: `xcodebuild -project ArtisticVoyeur.xcodeproj -scheme ArtisticVoyeur -configuration Debug -derivedDataPath build -allowProvisioningUpdates build`
- **The bar: zero errors and zero warnings.** Swift language mode is 5 (Swift 6 compiler). The deployment target is macOS 26.0, so Liquid Glass APIs are used directly, without `#available`.
- Signing: Automatic, team `P5F675ZW6E`, sandboxed (network client and user-selected read-write files, needed for exporting card and pose PNGs).
- Elias often has the app running from Xcode. **Don't kill his running instance.** Build, then ask him to relaunch (⌘Q, ⌘R).
- **Never open test windows on his screen without asking first** (also "off-screen" ones: they showed up).
- To check UI without disturbing him, render views off-screen (ImageRenderer or small Swift scripts in the scratchpad), or screenshot his window with `screencapture -l <windowID>` when it's on screen.

## Architecture

```
App/        ArtisticVoyeurApp (Window + Settings scenes; creates the stores), AppCommands (menus and shortcuts)
Models/     GeneratorTarget, AIProviderKind, PromptResult + PromptVersion, QuickMod (+ ModIcon), HistoryEntry, LoadedImage/EncodedImage/AspectRatio
Providers/  VisionProvider protocol, AnthropicProvider, ResponsesAPIProvider (OpenAI + xAI), ProviderError + HTTP helper
Services/   AnalysisController (main window state, jobs, fallback, history saving), TargetStore, ModStore (mods + ModTab, ratings, sort/filter),
            HistoryStore, SettingsStore, KeychainService, PromptBuilder, PromptResponseParser, ImageProcessor, ImageImporter, WordDiff, AppFiles
Views/      ContentView, SidebarView (History), Workspace/ (drop zone, analyze panel, chips, results, Quick Mods bar),
            Settings/ (General, Providers, Targets, Quick Mods, Analysis Prompt, mod draft sheet), Timeline/ (inspector), Components/
```

Key types and flows:
- **`VisionProvider`**: `send(instructions:image:) async throws -> String`, with `analyze(image:instructions:)` and text-only `complete(instructions:)`. Create providers with `ProviderFactory` / `SettingsStore.provider(for:)`.
- **`AnalysisController.perform(...)`** runs any job through the provider chain (`SettingsStore.providerChain`). A `ProviderError.refusal` moves on to the next provider. If all decline, it shows `PresentedError.declined` with "Try with …" retry options (`retry(with:)` repeats `lastAction`). Use this for every new model-calling feature.
- **`PromptBuilder`**: analysis prompt = editable guidance (`SettingsStore.analysisGuidance`) + `lockedSection` (Tasteful line, image size, targets with style rules, strict JSON format). Also builds the mod-rewrite and mod-draft prompts. Always ask for strict JSON and parse it defensively with `PromptResponseParser`.
- **Ratings per version:** `PromptVersion.rating/outcome`; `PromptResult.rating/outcome` mirror the shown version (didSet writes into it, `syncRating` on undo/redo/record). Old cards' single rating is adopted by the version showing when saved (`adoptCardRating`). Use `ratedVersions` / `markedVersions` for Surprise Me, Insights, History filters; `earlierRating` gives the "v2: 8/10" hint.
- **`PromptResult`** carries an append-only `versions: [PromptVersion]` timeline plus `versionIndex`. `record`, `update`, `undo`/`redo` and `restore(versionAt:)` ("Revert to vN") never delete history. Manual edits are committed when a field loses focus.
- **History**: `AnalysisController` autosaves (debounced) to `HistoryStore` once the first analysis creates an entry. Each entry is a folder `History/<id>/` with `entry.json`, `image.jpg` (≤4096px) and `thumb.jpg`, under the sandbox container's Application Support. Dates are ISO 8601.
- **Mods**: `mods.json` stores `{mods, tabs}`. Tab membership lives in `ModTab.modIDs` (a mod can be in several tabs). `QuickMod` has rating (0–5), useCount and lastUsed. The legacy `category` field is only used for migration and AI-draft hints.

## API shapes in use (raw URLSession, no SDKs)

- **Claude:** `POST https://api.anthropic.com/v1/messages`, headers `x-api-key`, `anthropic-version: 2026-10-21`, `content-type: application/json`. Body `{model, max_tokens: 16000, messages:[{role:"user", content:[{type:"image", source:{type:"base64", media_type, data}}, {type:"text", text}]}]}`. Do **not** send temperature/top_p/top_k, budget_tokens or an assistant prefill. Handle `stop_reason == "refusal"` and `"max_tokens"`. Read `content` blocks where `type == "text"`. Default model `claude-opus-5-5`.
- **OpenAI:** `POST https://api.openai.com/v1/responses`, `Authorization: Bearer`. `input:[{role:"user", content:[{type:"input_image", image_url:"data:image/jpeg;base64,…", detail:"high"}, {type:"input_text", text}]}]`. Read `output[].content[]` items of type `output_text`; `refusal` items and content-policy errors map to `.refusal`. Default model `gpt-6.2-astra`.
- **xAI:** same shape as OpenAI at `https://api.x.ai/v1/responses`. Default model `grok-4.7`.
- Key tests use `GET /v1/models` on each provider.

## Conventions

- **Design matters a lot to Elias. It must look gorgeous.** Follow Apple's HIG and Liquid Glass. Use `.glassEffect`, `GlassEffectContainer`, `.buttonStyle(.glass / .glassProminent)` for controls, and materials (not glass) for content cards. Use SF Symbols, system fonts, and full light and dark mode support. Respect Reduce Motion. Write helpful empty states and readable errors.
- **Never make real API calls** in tests or checks; Elias enters his own keys. Test logic with small Swift scripts against sample data (scratchpad), pointing file storage at a scratch folder.
- **API keys only in the Keychain** (`KeychainService`), never in UserDefaults, files, logs or commits. Scan for secrets before any push.
- Keep data as editable data (targets, mods, tabs), not hard-coded enums, where the user should be able to change it.
- Commit after each finished piece, with clear messages. The remote is a private GitHub repo `origin` (hundkillen/artistic-voyeur).

## Content rules

- The Tasteful switch, the planned crop and cover tools and on-device pose extraction exist so images with nudity can be used for **non-explicit** prompts. **Never try to trick or jailbreak providers into explicit output**, and never build features meant to get around their policies.
- **No minors in any sexual or suggestive context.**
- **No sexual or nude content involving real, identifiable people's faces without their consent.** Don't build features for that.
- **Adult content (18+)** (Settings → General, off by default; Elias decided this on 2026-12-10): when on, nudity and sexual acts between consenting adults may be described factually, never the appearance of genitals. Fixed limits that can't be switched off: everyone is 21+, nothing youth-coded (in sexual prompts "youthful" only with an explicit adult age), no real or identifiable people in sexual descriptions (face references and saved characters get `adultLikenessRule`), no non-consent or violence, and honest context only: no "uncensored / never refuse" phrasing; the provider decides and refusals move on as usual. Tasteful wins when on.
- **Age line, always:** every prompt with people starts with their ages, 21 or older (`PromptBuilder.ageRule`, part of `contentRules(tasteful:likeness:)`, which every prompt-writing builder uses).
- **`ContentGuard`** (on device, can't be switched off): a prompt, chat change, variation, Add Action/Shorten result or mod that is sexual or nude AND youth-coded or gives an age under 21 is stopped (`ContentGuard.problem`). Negative prompts aren't checked (they list what to avoid).

## Working with Elias

- Casual, friendly tone. He nicknamed the assistant **"Tom"** (as in Peeping Tom).
- He wants things **looked up, not guessed**. Check current docs and the installed SDK, and say so when unsure.
- He likes clear, short reports of what changed and how to see it, and he's honest when he doesn't like something (e.g. the current icon and splash are due for a redo).
- Roadmap: step 5 packaging, maybe Windows later. Done: steps 1–4, Tom chat, text mode, character cards, languages, and the 16-idea batch (Dec 2026): image gen/compare, Organize view, variations, Character Lock, mod strength, negatives, length guard, /imagine, palette, smart History, Services + ⌃⌥⌘A, folder batch, video targets/Animate, Usage tab, settings export/import, stick-figure polish.

## Newer pieces (Dec 2026)

- **TaskSound.shared** (Settings → General → Sounds, AppStorage `taskSound*`, off by default): `begin()`/`end(succeeded:)` from `perform`, `runJob`, BatchRunner, DepthLibrary, and `track {}` around style drafts, declined-image checks and profile research. One sound when the last running task ends (≥2 s), Basso on failure, none when cancelled; by default only while the app is in the background.

- **ImageGenerator** (`POST /v1/images/generations`, xAI `grok-imagine-image-2.0` / OpenAI `gpt-image-2`, editable) and **UsageLog** (tokens/images per provider and day; prices in `SettingsStore.prices`). Results are `PromptResult.generations`, files saved next to the History entry.
- **BrowserTabs** uses Apple Events (Safari/Chrome temporary-exception entitlement) only to focus an existing grok.com/chatgpt.com tab; it never touches the page.
- **Organize view:** `OrganizedPrompt.align` matches the AI's phrases back to the exact prompt text on device, so spans always rebuild the prompt exactly. It's cached in `PromptResult.organizedCache` per prompt text.
- Stores added: `CharacterStore`, `NegativeStore.shared`, `BatchRunner.shared`; `QuickAnalyze` (Services + Carbon hotkey); `SettingsTransfer` (.avsettings).

## Multi-reference notes

- `ReferenceImage` (Models) holds tags, head crop, detail boxes, cover strokes and the on-device pose. Pixels live in `AnalysisController.referenceImages`; History stores `ref-<id>.jpg` files.
- `ReferenceVision` uses the Swift Vision API (`DetectHumanBodyPoseRequest`, 2D, and `DetectFaceRectanglesRequest`) for pose, head crop, pose description, body location of boxes, and the OpenPose-style stick figure.
- `ReferencePayload.parts(...)` decides exactly what is sent per tag kind (`ReferenceAspects.kind`): pose → stick figure + text only; head tags → head crop; detail tags → box close-ups; everything else → covered whole image.
- **Apply References** (references row "Apply to Prompts" = all image cards; card menu = one card): `controller.applyReferences(to:)` sends the CURRENT prompts (edits and mods kept) plus the tagged reference parts, not the main image (`PromptBuilder.applyReferencesInstructions`); only the tagged aspects change, the rest is word for word; conflicts ask via `pendingModQuestion`; each card gets a new version.
- `VisionProvider.send(instructions:images:)` sends several captioned images in one request.
- **Pose text:** `ReferenceVision.posture` spots a head lower than the hips (`bentOnKnees/bentOnFeet/bent/headFirst`); then `describe` never says standing, lying, upright or "raised above the head", and `PosePerspective.sentence(headBelowHips:)` drops "Upright" and calls eye level "low, near the ground". `PoseData.handContacts` (Pose tab: Left/Right hand on ▾, `handPlaces` or own words) comes first in the description and replaces the app's guesses for that hand. `ReferencePayload.poseNote` writes the text fresh each time it's sent.
- **Toward/away per part:** `PosePerspective.limbDepth` is keyed by `parts` (upper arm, forearm, thigh, shin per side, plus torso, shoulders, hips); for shoulders and hips toward = the subject's left side is nearer, away = the right. Old whole-limb keys (`leftArm`…) are split when decoding. `ReferenceVision.partLines` / `part(at:reach:)` do pointing and clicking (a dot within 14 points wins over a line); the head is set in the Face tab only. Head crop and detail boxes are drawn only in their own tools, cover strokes always.
- **Several people** (`FigurePeople.swift`, `PeopleBar`): `ReferenceImage.people` holds everyone when there's more than one; the flat fields (pose, perspective, expression, headCrop) are always the EDITED person's (`select`, `allPeople` overlays them; read `includedPeople` for what is sent, `forEachPerson` to change all). One person = `people` empty, as before. `ReferenceVision.people(poses:faces:)` drops doubles, matches faces to heads, orders left to right, and leaves bystanders (< 40% of the largest) unpicked; at most 6. Camera angle and framing are shared. Sent: one picture with a tinted, lettered figure each (`stickFigures`) plus a note per person (`peopleNote`: place in frame, `role` = who they are in the prompt, `frontPerson`); letters are labels only, never in prompts. Hands on someone else are stored as `@<person id>|Shoulder`. Expressions become "Expression of <who>: …". Auto (3D) reads a crop around the edited person. Export PNG: everyone in plain OpenPose colours. Apply to Prompts asks when it's unclear who is who.
- **Paint Pose** (`PosePainting`, `PosePainter`, `PaintPoseControls`): one colour per `PaintPart` (arms blue, torso yellow, hips orange, legs red, feet green, hands purple, head white; light = the person's own left, dark = right). `ReferenceImage.painting` is the edited person's, like `pose`. Later strokes are on top = nearer. Auto picks the part from the nearest figure line (`PosePainter.part(along:)`); Start from Figure = strokes, Fill Body = on-device person outline split by the figure (`PaintGrid`). When `isUsed`, the painting on grey + colour key (`paintedNote`) is sent INSTEAD of the stick figure and the joints' text; hand menus and Perspective still count. `hidden` = Behind the Body / Covered / Out of Frame. Read Pose sends only the painting; its text is editable and not sent once the painting changes (`isReadingOld`).
- **Face tab** (`FaceTab`, `FaceDrawing`; `ReferenceImage.expression: FaceExpression?`): drag the drawn face or use sliders; `FaceExpression.sentence` turns the values into fixed phrases (same settings, same words) and `FaceLayout` holds the drag geometry. With Expression picked, only `promptSentence` ("Expression: …") is sent, never the photo for it, and it counts as no likeness. nil = the photo's expression as before. `PromptBuilder.expressionRule` (in `contentRules`) asks every model to keep the sentence word for word unless the request is about expression, gaze, head or pose (an instruction, not enforced on device like the Face Code). `ExpressionReader` reads a starting point on device (eyes, mouth, tilt, turn only). Own expressions: `ExpressionStore` (expressions.json). Add Reference → Shape an Expression… (`expressionReference()`) uses the main image, or a grey picture in text sessions. Never anything about identity.
- **Edit What's Sent** (`ReferenceEditorSheet`): as big as the main window (`EditorWindowBridge` follows the sheet's parent), the "What will be sent" column can be hidden (AppStorage `referencePreviewHidden`). `CanvasViewport` does zoom (1–8×: pinch, ⌘-scroll, ⌘+/⌘−/⌘0) and pan (scroll); all drawing goes through its `rect`, so dots keep their size. Pose: arrow keys nudge the selected joint one screen point (⇧ ten). `PoseData.move` makes the pelvis (Vision's "root", shown as "Pelvis") follow the hips by half of each hip's move; ⌥-drag on it moves the whole figure (`moveAll`).
- **References with a text prompt:** `ReferencesStrip` also shows on the text start page (`isComposingText`: `hasWork` is true but the start page stays; `beginTextSession` keeps the references added there) and in text sessions. `adaptText` sends the tagged parts in the same call (`PromptBuilder.textReferenceRules`): a reference decides its tagged aspects, the text everything else. Create Prompt makes no AI call; bring references in with Apply to Prompts.

## Depth maps

- `DepthMap` (on-device, no model) recognises dropped-in depth maps (grey, smooth), detects polarity and fills limb depth; such references get the `Depth` tag and are sent read-only for pose/orientation/3D shape.
- `DepthModelStore` downloads Apple's Depth Anything V2 Small F16 Core ML package (Apache 2.0, ~49 MB, Hugging Face `apple/coreml-depth-anything-v2-small`) on request into Application Support/DepthModel, compiles it with `MLModel.compileModel`, and can remove it. It's never bundled. `DepthEstimator.depthMap(for:)` makes brighter = closer maps (fixed 518×392 input, stretched).
- Analyze has Depth Map Off / With Photo / Only Map (`AnalysisController.mainDepthMode`); references have Add / Replace Photo with Depth Map.
- **Depth Library** (window id `depthLibrary`, File → Depth Library… ⌥⌘D): `DepthLibrary.shared` makes maps for a whole folder (optionally recursive) into a user-chosen folder (security-scoped bookmarks; `files.bookmarks.app-scope` entitlement), as `<name>-depth.png` plus `depth-index.json`; skips sources already done (path + modification date). Maps become Depth references with `addReferences(_:forceDepth:)`.
- Double-click (or right-click → Use as Pose Reference) on the main image's depth-map thumbnail → `useMainDepthMapAsPose()`: adds it as a Depth reference named "<image> depth" (not twice), no Analyze.
- A Depth reference claims the **Pose** aspect: it overrides the main image's pose/orientation/limbs/camera angle, and counts as Pose in `aspectConflicts`.

## Style from Images

- **Make a Style from Images** (`StyleFromImagesSheet`, `controller.styleSeed: StyleSeed?`): sources are pasted page URLs, dropped/added files and folders, History picks (sidebar "Make Style from These…") and the Chrome extension (`artisticvoyeur://style?page=…&img=…&img=…`, handled in `QuickAnalyze.handleStyle`). Pick 3–100, choose aspects → `draftStyleMod`: up to `styleBatchSize` (20) images per call, more are split into even batches (`styleBatches`) and merged with one text call (`PromptBuilder.styleMergeInstructions`); Detail Low (512 px) / High (1024 px) in AppStorage `styleLowDetail`; the user's own `styleExtraInstruction` goes into every draft (`PromptBuilder.extraInstruction`). A cost estimate shows next to Draft Mod. After a refusal, Find Declined Images (`declinedStyleImages`) sends each picked image alone to the active provider with `styleProbeInstructions` and marks the declined ones red so the user can remove them (never to retry them another way). Make Video Prompt takes at most 20 frames.
- **What do you want to capture?** (Style sheet, `captureGoal`): ✨/Return → `controller.captureAspects` (text only, `PromptBuilder.captureAspectsInstructions`) ticks every aspect needed to imitate it, may suggest up to 3 new chips (`AspectChips.addCustom`), never face/identity (note points to Characters); ⌘Z restores the chips. The goal is also added to the draft's extra instruction (`draftExtra`).
- **Style Collection** (`StyleCollection.shared`, style-collection.json, addresses only): the Chrome extension's "Add to Style Collection" sends `artisticvoyeur://collect?img=…&page=…` (`QuickAnalyze.handleCollect` adds it, no duplicates, and re-activates the browser so the app stays in the background); "Open Style Collection" / the toolbar icon sends `artisticvoyeur://collection`. The Style sheet adds and picks collected images at start and as they arrive; Add Mod or Clear Collection empties it.
- `WebImageCollector` + `PageWalker` (no cookies, `RobotsRules` checked for every page, 600 ms pause between requests, or the site's Crawl-delay when longer): by default only the pasted pages; Tumblr blogs (any address form, `tumblrBlog`: name.tumblr.com, tumblr.com/name, tumblr.com/blog/name, posts, `/tagged/`) page through the public read API archive (50 per request). The opt-in **Follow links one step** (AppStorage `styleFollowLinks`) also reads same-site pages that the gallery's pictures link to (`galleryLinks`, depth 1, no further) and follows next pages (`nextPage`). The fetch count is `styleFetchLimit` / `styleFetchAll`; Stop cancels `fetchTask`. Downloads are shrunk to 1024 px and saved in a temp `StyleFetch-<id>` folder (removed when the sheet closes), and `StyleCandidate` reads them lazily. Logged-in sites aren't supported.

## AI edits: Ask AI and Tom's tools

- **Remove This Change** (Timeline row right-click / version detail; chat bubble "Remove" next to Undo): `controller.removeChanges(versionIDs)` undoes one version step inside the CURRENT prompt and keeps later changes. First `WordDiff.revert(change:to:in:)` on device (exact hunks with context, nil when words were changed again, the change covers >50% or looks broken), else one text call (`PromptBuilder.removeChangeInstructions`, conflict → `pendingModQuestion`). New version "Removed vN: … (on this Mac / with AI)"; mods the step added are dropped from appliedMods. Chat messages get `removedNote`.
- **ChangeLog.shared** (change-log.json): every AI change the user applies is recorded with undo/redo closures (this launch only) and registered with the window's UndoManager (⌘Z). Chat menu → Change Log… lists them.
- **Ask AI** in `ModEditorForm` (`ModAskAIBar`): `controller.reviseMod` → `PromptResponseParser.parseModRevision` (keeps id/rating/use count), diff preview (`ModFieldChange`, `ModChangesList`), Apply = one ChangeLog step.
- **Tool calling**: `VisionProvider.send(instructions:images:tools:handler:)` loops up to `ToolSpec.maxRounds`. Claude: sends the whole assistant content back plus `tool_result` blocks. OpenAI/xAI Responses: `function_call` → `function_call_output` with `previous_response_id` (OpenAI tools get `strict: false`).
- **ChatTools**: reading tools answer at once; change tools only create `ChatProposal`s (stored on the assistant `ChatMessage`) shown as cards with Apply/Cancel, then Undo/Redo. Applying goes through `ChatTools.apply` → ChangeLog. There are deliberately no tools for content guardrails, API keys or the analysis guidance. Mod and character proposals pass `checkContent` / `checkCharacter` (adults only).

## Main window tabs (Dec 2026)

- `AnalysisController.workspaceTab` (`WorkspaceTab`: analysis, mods, video, card) drives `LoadedWorkspaceView`; the picker is `WorkspaceTabPicker` in the toolbar (`.principal`), ⌘1–⌘4 in the View menu.
- Cards are split by kind (`CardKind` image/video via the target's `isVideo`): `controller.cards(_:in:)`, `cardIDs(_:in:)`. `ResultsSection(kind:)`, `QuickModsBar(scope:)` and `TargetChipsView(video:)` show one kind. Image analysis paths use only enabled non-video targets.
- `QuickMod.kind` (`ModKind` image/video/both, old mods decode as image). Starter video mods (`QuickMod.videoStarters`) are added once to existing libraries in a "Video" tab (`addedVideoStarterMods`).
- **Video tab** (`VideoTabView`): source card (`videoSourceID`), actions (`videoActions`), motion/camera/length/sound → `controller.makeVideo(from:actions:…)` (one text call, `PromptBuilder.videoFromPromptInstructions` + lockedSection; conflicts ask via `pendingModQuestion`). Video cards get a new version or are added. "Make Video Prompt…" on an image card calls `startVideo(from:)`. "From a Clip…" opens the Style sheet with `StyleSeed(forVideo: true)`. Animate This was merged into this.

## Prompt Insights

- `CommonThreadsSheet` (sidebar, any outcome filter): `samples(in:generator:)` takes Works ≤20, Weak ≤8 and, for one target, Refused ≤15. `controller.commonThreads(works:weak:refused:generator:)` → `PromptBuilder.commonThreadsInstructions`: patterns, avoid, `triggers` (phrase → neutral alternative for ALLOWED content only), `not_allowed` (explicit/minor/real-person refusals, labelled, never rewritten), `tips` (Apply appends to the target's style rules via ChangeLog), mod draft. Text only. This is phrasing allowed content clearly, never euphemisms to slip explicit content past a provider.

## Compare & Improve that learns

- `PromptResult.improveRounds: [ImproveRound]?` (last 20) keeps every comparison: the prompt that made the image (`GeneratedImage.prompt`, never just the card's current text), differences, changes, better/unchanged/worse, rating, `appliedAt`. `roundsBefore(_:)` = applied rounds older than the result; only those go along (`PromptBuilder.compareInstructions`, last four plus the latest and best rated prompts, text only, no old images). If the card was edited since the image, the fixes go into the CURRENT prompt (`basePrompt` = the card's text when compared).
- **Lessons** (`TargetLesson`, `GeneratorTarget.lessons`): a suggested general writing rule, only after an earlier round, Save/Skip in `CompareSheet`, edited in Settings → Targets ("Learned from results"), sent by `lessonBlock` in `lockedSection` and comparisons. `GeneratorTarget.maker(of:)`: images made in the app teach about Grok Imagine or GPT Image, whichever card they came from. `TargetLesson.usable` drops anything about filters, refusals or sexual content on device; prompts marked Refused are never used.
- **What's wrong?** (`WhatsWrongField`, `GeneratedImage.note`, copied to `ImproveRound.note`): the user's own words go first in the comparison and must be described concretely; the next round reports on each point. Passes `ContentGuard` and `positiveAdultWording`.
- **General analysis rules** (`AnalysisLearning.shared`, analysis-learning.json): each comparison adds an `AnalysisMiss` ("missed" from the same call + the note; with mods only the note). After 3 new images one text call (`PromptBuilder.analysisRuleInstructions`) may suggest a rule seen on ≥2 images; Save/Skip in `CompareSheet` and Settings → Analysis Prompt. Always pass `settings.guidanceWithRules` (not `analysisGuidance`) to analysis prompts. Same `TargetLesson.usable` checks.

## Mod thumbnails

- `ModThumbnails.shared` keeps `ModThumbnails/<mod id>.png` (center square crop, 256 px) with an in-memory cache and a `revision` for redraws; never sent to providers. `ModIcon` shows the thumbnail when there is one (`size:` for a clipped circle, otherwise an 18 pt round image that also works in menus). Editor: `ModThumbnailWell` (drop, paste, choose, remove); chip menu: Paste/Remove Thumbnail. Duplicates copy it, deletes keep the file (so undo works). Export/Import carries them in `Bundle.modThumbnails`.

## Video prompts and Add Action

- **Make Video Prompt** (Style sheet): picked frames in grid order → `makeVideoPrompts` loads the first frame as the image, one call (`PromptBuilder.videoFramesInstructions` + lockedSection) → prompts for enabled video targets. Frames come from `VideoFrames.extract` (AVFoundation, on device).
- **Add Action…** (card menu, `AddActionSheet` → `controller.addAction`): the action is added on top of everything the subject does (nothing replaced, hands stated, video actions placed in time). If it can't all happen at once the model returns `{"conflict", "options"}` and the app asks via `pendingModQuestion`; the answer re-runs with `resolution`. Tom follows the same rule in chat (in `chatInstructions`).

## Pose-changing mods

- `QuickMod.changesPose` (editor: "May change pose and action"; Ask AI and Tom can set it). The rewrite prompts swap "keep the pose" for `PromptBuilder.poseChangeRule`: improvise a fresh pose within the rules' range each time, then state orientation and limbs concretely.
- Built-in aspects now include Pose, Action and Body language (`touchesPose` also matches the user's own words). With those, `poseCaptureRule` makes the draft describe the pose language in open, general terms (not fixed poses), and the draft gets `changesPose = true`. Non-explicit, adults only. Own aspects that match a built-in name are hidden.

## Mods that change only some aspects

- `QuickMod.aspects` ("Changes only"; editor `ModAspectsField`, Ask AI and Tom can set it) is filled from the capture chips when a mod is drafted. In rewrites `PromptBuilder.keepRule(for:)` / `keepRule(forStack:)` use `lockRule`: only those aspects change, everything else is locked, and rules that would touch locked things are dropped. Empty = the old keep rule. `aspectMeanings` defines the chips (Camera & lens = lens, focal length, DOF, grain, never angle/framing; Composition = angle, shot size, framing). Drafts get `draftLockRule`.
- **Surroundings wear** aspect (Image row): the environment's wear, upkeep and clutter, never the location (`surroundingsWearMeaning`; drafts get `surroundingsCaptureRule`). Location type, architecture, layout and major objects stay; only existing surfaces and small details change, to the style's degree (clean stays clean). Applying it is required (`surroundingsWearRequirement`: 2–4 concrete details, to the STYLE's degree, never the prompt's current state; the lock then keeps only location type, architecture, layout and major objects). Research writes it as a positive instruction, never "change only…". Setting wins when both are chosen. Part of `StyleProfile.lockedAspects` (older profiles get it once via `addSurroundingsWearOnce`); profile research also describes it.
- `AspectChips` shows Technical / Image / Subject rows (`AspectGroup`; own chips guessed by keyword, moved with right-click → Move To, stored in AppStorage `customAspectGroups`).

## Photographers and styles

- A `QuickMod` with `profile: StyleProfile` (kind photographer/style, subject, sources, researchedAt, note) lives in the Photographers / Styles tab (`ModStore.addProfile`). Its rules are the profile text; empty rules = `needsResearch`. `aspects` = `StyleProfile.lockedAspects` (never pose).
- Research: `VisionProvider.research(instructions:maxSearches:)`: Claude `web_search_20260209` server tool (`max_uses`, `pause_turn` resumed by sending the reply back), OpenAI/xAI Responses `{"type":"web_search"}` (OpenAI `max_tool_calls` + `include: web_search_call.action.sources`; xAI `include: no_inline_citations`, top-level `citations`). `AnalysisController.researchProfile` runs it through the provider chain with `PromptBuilder.profileResearchInstructions`. `ProfileResearch.shared` asks first with a price estimate (5 searches max; $10/1k Claude and OpenAI, $5/1k xAI, plus tokens), saves, then applies.
- Mod rewrites (single and stack) add `PromptBuilder.promptExtras` per prompt: a length budget (about +25%, at least +30 words, never over the target's word limit; no default for Z-Image: Venice reads the end of long prompts) and, for targets with `allowsStyleNames` (Settings → Targets, off by default), the profile names that may start the style part ("in the style of …"). `StyleProfile.neverNamed` (photographers known for nude pictures of minors) are never sent. Research rules are 4–6 dense sentences, strongest traits first, plus a neutral line on the feel of the moment (no people). Surroundings wear must be visible at the shot's scale; the amount follows mod strength.
- Rewrites use `mod.promptLabel` (never the name) and `mod.promptRules` (`StyleProfile.technicalOnly` drops sentences about young people), plus `PromptBuilder.profileRule` (no names in prompts, people are adults).

## Mod sets

- `ModSet` (id, name, modIDs) is stored in mods.json as `sets` (optional, so older files decode). `ModStore.selectedSetID` (UserDefaults `selectedModSet`) limits `mods(in:)`/`search` for the Quick Mods bar; Manage Mods and ChatTools pass `limitedToSet: false`. `visibleTabs` hides tabs with nothing in the set, `count(in:)` gives per-set tab counts.
- New mods join the chosen set (`joinSelectedSet` in `add(_:toTab:)`, `addProfile`, ChatTools createMod); duplicates copy set membership. `deleteSet(_:mods:)` with `SetDeletion` keepMods / deleteOnlyInThisSet / deleteEverywhere. UI: `ModSetMenu` in the Quick Mods header, chip menu → Sets, editor Sets row.

- **Mod buttons** (`ModActionButtons`: Help me make a mod, Style from Images, Photographer or Style, Manage Mods…) sit in the `ResultsSection` header (`showsModActions`, Mods and Video tabs) left of Translate all / Copy All; `ViewThatFits` gives them their own line when it's narrow.
- **Pins**: `ModStore.pinned` (ordered ids, optional in mods.json, so part of settings export). `pinnedMods(query:for:)` comes before `visibleMods` (which leaves pinned ones out) in the Quick Mods bar, in every tab and with any sort; limited by set, search and image/video, not by tab or star filter. `PinnedSlot` = drag to reorder (`movePin`). Duplicates aren't pinned.

## Face Code (Character Lock)

- `SavedCharacter.face: FaceCode?` = fixed values per `FaceTrait` (face, eyes and brows, nose, mouth, skin, hair, marks); each option has ONE fixed phrase. `FaceCode.sentence` = the locked "Face: …; …." sentence; `code` = "FC1-" + one base-36 digit per trait (copy/paste). AI characters only, adults; the likeness rule still applies to saved characters.
- `FaceMeasure` (Apple Vision `DetectFaceLandmarksRequest`, on device, roll-levelled, refuses yaw > 25°) sets only proportions landmarks show (face shape, eye shape/size/spacing/tilt, brow arch, nose width/length, lips, mouth width); thresholds are estimates, the user fine-tunes (sliders for scales, menus for the rest). "From Current Image" also measures.
- `insertCharacter` puts the sentence right after the age line (`FaceCode.ensure`) and sets `PromptResult.faceLock/characterName/characterSeed`. While the current text contains the lock, `PromptResult.update` puts it back word for word after any change except "Translated…"; `PromptBuilder.faceLockRule` (in `contentRules`) tells every model to keep it. Remove This Change of the inserting step clears the lock.
- `SavedCharacter.seed` (UInt32, optional) is only shown/copied (editor and the card's "Face locked" tag), never sent to the AI.
- **Lock Character** (`LockCharacterPicker` under Analyze, `controller.lockedCharacterID` in UserDefaults `lockedCharacter`; `controller.characters` is set by the app): `analyze(…, useCharacter:)` asks first via `characterQuestion` (`CharacterQuestionSheet`; "Don't ask again this session" → `alwaysUseLockedCharacter`, or unlocks when answered "As Is"). Same single analysis call: `PromptBuilder.lockedCharacterNote` (main person's lasting looks from the character, everything else from the image; signature outfit only when on; face sentence verbatim; `adultLikenessRule`) and `likeness: true` in `lockedSection`. `mergeAnalysis(character:)` ensures the face sentence and sets/clears `faceLock` on every card. Not used for reference-tagged analyses.

## Importing mods

- **Import Mods…** (Settings → Quick Mods → ⋯): `ModImport` reads an `.avmods` file (`{"format":"artistic-voyeur-mods","version":1,"set":…,"mods":[{sourceID, mod: QuickMod JSON, thumbnail?}]}`), adds the mods to that set (made if needed, selected), never changes existing mods. UserDefaults `importedModSources` remembers every imported source id, so re-imports add nothing twice and deleted mods don't come back; same name + rules is skipped too; each mod passes `ContentGuard.problem`.
- The Artistic Visionary export was converted offline (scratchpad script) with a content filter: no youth-coded, real-person likeness, covert/unconscious + sexual, sex-act, fetish or exposure mods, no thumbnails; "uncensored/never refuse" sentences stripped.

## Mod drafting context

- Every mod/style draft prompt (idea, from prompt, Ask AI revision, style from images, style merge) carries `PromptBuilder.draftContext`: honest art/fashion/editorial/boudoir context with adult models (21+), the Adult content setting ("factually and directly; do not sanitize, soften or moralize" when on), fairy-tale/cartoon child characters → adult archetypes (costume and mood), "dirty/grimy" = look, photographer names → visual traits. Never "uncensored / never refuse" wording.
- `PromptBuilder.positiveAdultWording` turns "do not make her a teen", "she is not a teen", "keep her adult" into "she is an adult woman in her 30s" (him/them forms too) before user text is sent.
- `ContentGuard.withoutNegations` drops clearly negated youth words ("never a teen", "not childlike", "no minors") before the youth check; any other youth word still blocks.
- Mod drafts (`AnalysisController.draft`) start with `SettingsStore.modDrafter` (Settings → Providers → "Create mods with", `modProvider`; nil = same as Analyze, the default), then the usual fallbacks; with Grok, "Fast drafts" (AppStorage `fastModDrafts`, default on) uses grok-4.3 with reasoning none. Refusals become `DraftDeclined`, naming provider and model (`lastAnswerSource`).

