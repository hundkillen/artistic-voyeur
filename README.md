# Artistic Voyeur

A native macOS app that looks at an image and writes prompts detailed enough to recreate it in AI image generators. It writes one prompt per generator, each in that generator's own style. Built with SwiftUI and Apple's Liquid Glass design (macOS 26+).

## What it does

### Tabs
The window has four tabs, picked in the toolbar (⌘1–⌘4). History (left) and the assistant chat (right) stay in all of them, and every tab shows the same session.
- **Analysis** (⌘1): the image, references, depth map, targets, Analyze and the image prompts.
- **Mods** (⌘2): a compact image, a big Quick Mods area (tabs, stack, strength) and the image prompts.
- **Video** (⌘3): pick one of your prompts, add actions, choose motion, camera, length and sound, and **Make Video Prompt** writes one for each video generator (Veo, Kling, Grok Imagine video…). Actions are added **on top of** what the subject already does (smoking + talking on the phone = both); if they can't all happen at once you get a few ways to combine them. **From a Clip…** makes a video prompt from frames of a video file. Video mods and the video prompts sit below.
- **Character Card** (⌘4): build a roleplay character card from the image.

### Analyze an image
- Drop an image on the window, paste it (⌘V), open it (⌘O), or use Finder's "Open With".
- Pick **targets**, the generators you want prompts for: Midjourney, Flux, Stable Diffusion, Seedream, Grok Imagine, ChatGPT (GPT Image), Nano Banana / Imagen, Ideogram and Z-Image Turbo (off until you turn it on). Targets are listed alphabetically. Each one has editable **style rules** (Settings → Targets), and you can add your own.
- Click **Analyze Image** (⌘↩). One request returns a tailored prompt per target, plus a negative prompt where the target uses one. Every prompt is editable and has a Copy button.
- The image is shrunk to 2000px and sent as JPEG.

### Providers
- **Claude** (Anthropic), **ChatGPT** (OpenAI) and **Grok** (xAI), chosen in Settings → Providers.
- **API keys are stored only in the macOS Keychain**, never in files. Each provider has a "Test Key" button and an editable model ID.
- **When a provider declines:** you get one-click "Try with Grok / ChatGPT / Claude" buttons. An optional **auto-fallback** tries the next provider in a list you can reorder. Results show which provider answered, e.g. "via Grok (Claude declined)".
- **Tasteful** switch: asks for full detail, but words any nudity as implied or covered, never explicit.
- **Editable analysis prompt** (Settings → Analysis Prompt): the "what to look for" instructions are editable. The technical parts (targets, JSON format) stay locked. "View Prompt" shows exactly what will be sent.

### Quick Mods
- Presets that **rewrite** prompts with their rules (Cinematic, Black & White, Golden Hour, 35mm Film Grain, Studio Portrait, Anime, Oil Painting, Night Neon, and your own). The AI weaves each mod in and removes anything that clashes, while keeping each generator's format. Apply one to all prompts (chip) or to a single card (wand menu). Mods stack and show as tags on the card.
- Each mod is for **Images**, **Video** or **Both** (set in the mod editor): image mods show in the Mods tab, video mods (Slow Motion, Slow Push In, Orbit, Handheld, Locked Off, Faster Pacing…) in the Video tab.
- **Pick several variants:** turn on "Allow picking several" in a mod with variants (shown as ▾▾). You tick as many as you like (plus your own), press Apply, and they're woven in together; the card's tag shows them all, e.g. "Weather (Rain + Neon + Fog)". Last time's picks come pre-ticked.
- **Chips | Gallery:** a switch in the Quick Mods area shows mods as chips or as a gallery of larger tiles with their thumbnails (remembered separately for the Mods and Video tabs). Click, ⌘-click, right-click and drag work the same in both.
- **Make a Style from Images:** paste gallery addresses, drop files, folders or clips, or send a page from Chrome, then pick 3–100 images that share a look. The AI drafts a mod from what they have in common (one call per 20 images, then one call to merge; the estimated cost shows next to Draft Mod). Detail Low is cheaper, High sees grain and texture. Your own "Always add" instruction goes along with every style. If the AI declines, Find Declined Images checks each picked image alone and marks the declined ones red so you can remove them. Set how many images Fetch Images gets (or All). Tumblr blogs (any address form, also tag pages) are read through their whole archive. **Follow links one step** also reads the pages a gallery's pictures link to and its next pages: same site only, robots.txt checked for every page, with a short pause between pages, and Stop at any time. Fetched images are shrunk to 1024 px and kept in a temporary folder while the sheet is open.
- **Pose and action:** a mod with "May change pose and action" on (mod editor) replaces the subject's pose with a fresh one it improvises within the range its rules describe, a different one each time, written out concretely (which way the body, head and gaze face, what each limb does). Mods drafted with the Pose, Action or Body language aspects (Make a Style from Images, Make Mod from Prompt) describe your pose language in general terms and turn this on by themselves. Other mods keep the pose. Poses stay non-explicit.
- **Changes only:** a mod made from images or a prompt remembers the chips it was made with, and changes only those aspects: everything else in a prompt (subject, pose, camera angle, framing, wardrobe, setting…) is locked. Camera & lens means lens, focal length, depth of field, grain and the like; the camera angle and framing belong to Composition. Set or edit it in the mod editor (Changes → Limit…); mods without it aren't limited. The chips are sorted in Technical, Image and Subject rows; add your own with the row's +, and right-click your own to move or remove them.
- **Content settings:** every prompt with people starts with their ages (21 or older). **Adult content (18+)** in Settings → General is off by default; when on, nudity and sex between consenting adults may be described factually (never the appearance of genitals). Fixed limits: adults 21+ only, nothing youth-coded, no real people in sexual descriptions, no non-consent. A check on your Mac stops any sexual or nude prompt that is youth-coded or gives an age under 21. The providers decide what they accept. Style drafts describe nudity factually, and Body type is a capture aspect.
- **Sets:** the set menu next to Quick Mods (All Mods ▾) shows only one set's mods ("Fashion", "Artsy"…) in every tab, search and the gallery. A new set starts empty; while it's chosen, every mod you make joins it. Add existing mods with right-click → Sets, the Sets row in the mod editor, or Add Stacked Mods. Deleting a set asks: Keep Mods, Delete Mods Only in This Set, or Delete All Mods Everywhere. Manage Mods always shows the whole library.
- **Photographers and Styles:** Quick Mods → Photographer or Style adds a photographer's or style's look as a mod (in Photographers / Styles tabs). The first time it's used, one AI call with the provider's web search researches it (price shown first) and saves a profile with its sources on your Mac; later uses don't go online. Edit the text in the mod editor, Research Again, or write your own. Stack several for a mix; Strength is the intensity. They change only light, color, film and lens, grain and mood (subject, pose and camera angle stay). The name is never sent to the image generator, profiles describe technique only, and people are always adults.
- **Thumbnails:** give a mod a picture instead of its icon: drop, paste or choose one in the mod editor, or right-click a chip → Paste Thumbnail. Pictures are cropped square, stay on your Mac and are never sent to the AI.
- **Tabs:** "All" plus your own tabs. Drag mods onto a tab to sort them; a mod can be in several tabs.
- **Ratings:** 1–5 stars, with filter, sort (My Order, Rating, Name, Most Used, Recently Used) and search.
- **Mod manager** (Settings → Quick Mods): create, edit, duplicate, delete and reorder mods, preview a mod on a current prompt ("Try on current prompt"), and **"Help me make a mod"** (describe it, the AI drafts it).

### History and Timeline
- **Every analysis is saved automatically** in the sidebar, grouped by day and searchable by prompt text. Click an entry to restore everything. The app reopens your last entry on launch. Right-click for Analyze Again, Start New from This Image, Copy All Prompts, Show in Finder and Delete. Drag a thumbnail out to use the image elsewhere.
- **Timeline per prompt:** every version (analysis, mod, manual edit, revert), with a word-level diff against the current text, Copy and **Revert to This**. Reverting never deletes anything. Cards also have back and forward steps and a "History · v3 of 4" pill.

### Images and comparing
- **Image menu on each card:** Open in Grok or ChatGPT (copies the prompt, reuses an open tab in Safari or Chrome), optional **Generate here** through the xAI or OpenAI image API with the estimated price shown, or add, paste or drop your own result image.
- **Compare:** original and result side by side, a 1–10 rating, and **Compare & Improve**, which lists the differences and writes a closer prompt (Apply Fix makes a new version).

### Working with prompts
- **Organize view:** Text | Organized | Highlight on each card. One AI call per prompt sorts the phrases into Subject, Wardrobe, Pose, Setting, Lighting, Camera, Style and Other. Sections can be collapsed, copied and edited.
- **Variations** (3–5, subtle or wild), **Character Lock** (save an adult character's look and insert it anywhere), **mod strength** 1–5, a **negative-prompt library** with auto-add, a **length guard** with Shorten, **Copy as Midjourney /imagine**, an on-device **colour palette** with Use in Prompts, **Add Action…** (adds an action on top of what the subject already does) and **Make Video Prompt…** (opens the Video tab with that prompt).

### Workflow
- **Prompt Insights:** mark prompts Works, Weak or Refused on their cards, then filter History by one of them and click Prompt Insights. Pick all generators or one: one AI call (prompt text only) finds what your hits share and drafts a mod. For one generator it also lists wording that seems to get allowed content refused (adults, implied or covered nudity, editorial) with neutral alternatives, and can add tips to that generator's style rules (undoable). Explicit content is only labelled as over the line, never rewritten.
- **Smart History folders** (Rated 8+, This Week, With Images, by mod) and collections.
- **Analyze from anywhere:** right-click → Services → Analyze in Artistic Voyeur, or ⌃⌥⌘A for the image on the clipboard.
- **Analyze Folder…**: batch analysis into History, with Markdown or CSV export.
- **Usage tab:** estimated cost per day, month and provider, with editable prices.
- **Export or import your setup** (mods, targets, traits, negatives, characters and settings) as one `.avsettings` file. API keys are never included.

### Other
- History privacy: hidden sidebar, folded list, blurred until hovered, Touch ID lock.
- Light and dark mode, keyboard shortcuts, readable errors.

## Run it

1. Open `ArtisticVoyeur.xcodeproj` in Xcode and press **⌘R**.
2. Open **Settings (⌘,) → Providers**, choose a provider and paste your API key.

The Xcode project is generated from `project.yml` with [XcodeGen](https://github.com/yonaskolb/XcodeGen). After adding or removing files, or changing `project.yml`:

```bash
xcodegen generate
```

To build from the command line:

```bash
xcodebuild -project ArtisticVoyeur.xcodeproj -scheme ArtisticVoyeur -configuration Debug -derivedDataPath build build
```

## Where data lives

- **API keys:** macOS Keychain, service `com.elias.ArtisticVoyeur.api-keys`.
- **Everything else:** the app is sandboxed, so files live in `~/Library/Containers/com.elias.ArtisticVoyeur/Data/Library/Application Support/Artistic Voyeur/`:
  - `targets.json`: targets and style rules
  - `mods.json`: mods, tabs, ratings, usage
  - `traits.json`, `aspects.json`, `negatives.json`, `characters.json` (+ `Characters/` thumbnails), `usage.json`
  - `Backups/`: your setup as it was before an import
  - `History/<id>/`: `entry.json` (prompts and full timelines), `image.jpg` (up to 4096px), `thumb.jpg`, result images (`gen-*.png`, `result-*.img`)
- **Small preferences** (chosen provider, model IDs, Tasteful, filters): UserDefaults.
- Settings → General shows how much space History uses and has "Delete All History…".

## Multi-reference (step 4)

- Add reference images to any image session, or start a **casting board** (References mode, no main image).
- Tag what each reference contributes (Face/Looks, Pose, Wardrobe, Hair, Tattoos… plus your own "+" tags, editable in Settings → Reference Tags). If two references claim the same tag, the later one wins and you're warned.
- **Only what's needed is sent:**
  - **Pose:** on-device Apple Vision finds the body pose. Only a stick figure plus a written pose description is sent, never the photo. Export the stick figure as an OpenPose-style PNG for ControlNet.
  - **Face/Hair/Expression/Makeup:** automatic head crop (adjustable).
  - **Tattoos and custom details:** draw boxes; each is sent as a close-up, with its body location from the pose.
  - **Cover brush:** paint areas flat grey before sending; the AI is told they're covered on purpose.
  - "Edit What's Sent…" shows a live preview of exactly what goes to the AI.
- One request combines everything into a prompt per target; results work with mods, Tom, the timeline and History (references are saved with the entry).

## Roadmap

- **Packaging:** signed and notarized builds for easy installation.
- **Maybe later:** a Windows version.

## Project layout

```
ArtisticVoyeur/
  App/          App entry, menu commands
  Models/       Targets, providers, prompts and versions, mods, history entries
  Providers/    Claude / OpenAI / xAI clients behind one protocol
  Services/     Stores, prompt building, parsing, image processing, keychain
  Views/        Workspace, Settings, Timeline, shared components
  AppIcon.icon  Layered Liquid Glass app icon (Icon Composer format)
design/         Icon source layers and concepts
screenshots/    Reference screenshots
project.yml     XcodeGen project definition
```
