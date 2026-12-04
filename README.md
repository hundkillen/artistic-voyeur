# Artistic Voyeur

A native macOS app that looks at an image and writes prompts detailed enough to recreate it in AI image generators. It writes one prompt per generator, each in that generator's own style. Built with SwiftUI and Apple's Liquid Glass design (macOS 26+).

## What it does

### Analyze an image
- Drop an image on the window, paste it (⌘V), open it (⌘O), or use Finder's "Open With".
- Pick **targets**, the generators you want prompts for: Midjourney, Flux, Stable Diffusion, Seedream, Grok Imagine, ChatGPT (GPT Image), Nano Banana / Imagen and Ideogram. Targets are listed alphabetically. Each one has editable **style rules** (Settings → Targets), and you can add your own.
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
- **Tabs:** "All" plus your own tabs. Drag mods onto a tab to sort them; a mod can be in several tabs.
- **Ratings:** 1–5 stars, with filter, sort (My Order, Rating, Name, Most Used, Recently Used) and search.
- **Mod manager** (Settings → Quick Mods): create, edit, duplicate, delete and reorder mods, preview a mod on a current prompt ("Try on current prompt"), and **"Help me make a mod"** (describe it, the AI drafts it).

### History and Timeline
- **Every analysis is saved automatically** in the sidebar, grouped by day and searchable by prompt text. Click an entry to restore everything. The app reopens your last entry on launch. Right-click for Analyze Again, Start New from This Image, Copy All Prompts, Show in Finder and Delete. Drag a thumbnail out to use the image elsewhere.
- **Timeline per prompt:** every version (analysis, mod, manual edit, revert), with a word-level diff against the current text, Copy and **Revert to This**. Reverting never deletes anything. Cards also have back and forward steps and a "History · v3 of 4" pill.

### Other
- Short launch intro, which can be turned off in Settings → General.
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
  - `History/<id>/`: `entry.json` (prompts and full timelines), `image.jpg` (up to 4096px), `thumb.jpg`
- **Small preferences** (chosen provider, model IDs, Tasteful, filters): UserDefaults.
- Settings → General shows how much space History uses and has "Delete All History…".

## Roadmap

- **Step 4: Multi-reference.** Add several reference images and choose what each one contributes, via chips: face/looks, pose, wardrobe, expression, hair, body type, tattoos, and custom "+" chips. Planned:
  - Casting-board mode (references without a main image)
  - On-device pose detection (Apple Vision) that sends only a stick figure and a written pose description, never the photo
  - Automatic head crop for hair
  - Box crops for tattoos and other details, with their position on the body
  - A cover brush for sensitive areas
  - A preview of exactly what will be sent
- **Icon and splash redo:** four concepts are in `design/concepts/` (A Keyhole Noir, B Aperture, C Blinds, D Viewfinder). Waiting for a pick.
- **Step 5: Packaging.** Signed and notarized builds for easy installation.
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
