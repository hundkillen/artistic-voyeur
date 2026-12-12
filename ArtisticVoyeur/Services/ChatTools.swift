import Foundation

/// The tools the assistant ("Tom") can call in chat. Reading tools answer right away; every change becomes a
/// `ChatProposal` the user must Apply. Locked content guardrails, API keys and the analysis guidance have no
/// tools at all, so they can't be changed from chat.
@MainActor
struct ChatTools {
    let mods: ModStore
    let targets: TargetStore
    let settings: SettingsStore
    let characters: CharacterStore
    var negatives: NegativeStore { .shared }

    // MARK: Definitions

    static var specs: [ToolSpec] {
        func object(_ properties: [String: Any], required: [String] = []) -> [String: Any] {
            ["type": "object", "properties": properties, "required": required]
        }
        let text = ["type": "string"]
        func string(_ description: String) -> [String: Any] { ["type": "string", "description": description] }
        func strings(_ description: String) -> [String: Any] { ["type": "array", "items": text, "description": description] }
        let modRef = string("The mod's exact name (as list_mods shows it).")
        let speed: [String: Any] = ["type": "string", "enum": ["default", "fastest", "fast", "balanced", "thorough"],
                                    "description": "The mod's own speed; default follows the speed picked under Analyze."]
        let modFields: [String: Any] = [
            "name": string("1 to 3 words."),
            "icon": string("An SF Symbol name or one emoji."),
            "color": ["type": "string", "enum": QuickMod.colorChoices.map(\.name)],
            "summary": string("One short sentence."),
            "rules": string("The full instructions the rewriting AI follows. Concrete and specific."),
            "options": strings("Variants to pick between each time (empty list for an ordinary mod)."),
            "allowCustomOption": ["type": "boolean", "description": "Offer a free-text variant too."],
            "allowsMultiple": ["type": "boolean", "description": "Let the user tick several variants at once; they are applied together."],
            "changesPose": ["type": "boolean", "description": "The mod may replace the subject's pose and action (non-explicit poses only). Off: rewrites keep the pose."],
            "aspects": strings("What the mod changes (e.g. Lighting, Color grade, Camera & lens); everything else in a prompt is locked. Empty list = no lock."),
            "askMode": ["type": "string", "enum": ["always", "auto", "never"], "description": "When to ask which variant."],
            "strength": ["type": "integer", "minimum": 1, "maximum": 5, "description": "1 hint, 2 light, 3 normal, 4 strong, 5 max."],
            "speed": speed,
            "kind": ["type": "string", "enum": ["image", "video", "both"],
                     "description": "Which prompts the mod is for: image prompts, video prompts (camera moves, pacing, motion) or both. Default image."],
        ]
        var editFields = modFields
        editFields["mod"] = modRef
        var createFields = modFields
        createFields["tabs"] = strings("Tab names to put the new mod in.")

        return [
            ToolSpec(name: "list_mods", description: "Lists the user's Quick Mods (name, summary, tabs, strength, speed, rating). Optionally only one tab.",
                     parameters: object(["tab": string("Only mods in this tab.")])),
            ToolSpec(name: "read_mod", description: "Reads one mod in full, rules and options included.",
                     parameters: object(["mod": modRef], required: ["mod"])),
            ToolSpec(name: "list_tabs", description: "Lists the mod tabs and how many mods each has.", parameters: object([:])),
            ToolSpec(name: "create_mod", description: "Proposes a new Quick Mod. The user must confirm it.",
                     parameters: object(createFields, required: ["name", "rules"])),
            ToolSpec(name: "edit_mod", description: "Proposes changes to a mod (rename, rules, options, strength, speed, icon, color…). Send only the fields that change. The user must confirm it.",
                     parameters: object(editFields, required: ["mod"])),
            ToolSpec(name: "delete_mod", description: "Proposes deleting a mod. The user must confirm it.",
                     parameters: object(["mod": modRef], required: ["mod"])),
            ToolSpec(name: "arrange_mod", description: "Proposes moving a mod in My Order and/or adding it to or removing it from tabs. The user must confirm it.",
                     parameters: object([
                        "mod": modRef,
                        "position": ["type": "integer", "minimum": 1, "description": "New place in My Order, 1 = first."],
                        "add_to_tabs": strings("Tab names to add it to."),
                        "remove_from_tabs": strings("Tab names to remove it from."),
                     ], required: ["mod"])),
            ToolSpec(name: "create_tab", description: "Proposes a new, empty mod tab. The user must confirm it.",
                     parameters: object(["name": string("Tab name.")], required: ["name"])),
            ToolSpec(name: "get_settings", description: "Reads the speed per AI provider, the active provider and the generator targets (on or off).",
                     parameters: object([:])),
            ToolSpec(name: "set_speed", description: "Proposes the default speed for an AI provider (the speed picked under Analyze). The user must confirm it.",
                     parameters: object([
                        "speed": ["type": "string", "enum": ResponseSpeed.allCases.map(\.rawValue)],
                        "provider": ["type": "string", "enum": AIProviderKind.allCases.map(\.rawValue), "description": "Defaults to the active provider."],
                     ], required: ["speed"])),
            ToolSpec(name: "set_target_enabled", description: "Proposes turning a generator target on or off. The user must confirm it.",
                     parameters: object(["target": string("The target's exact name."), "enabled": ["type": "boolean"]], required: ["target", "enabled"])),
            ToolSpec(name: "list_negatives", description: "Lists the negative-prompt presets (name, terms, whether added automatically).",
                     parameters: object([:])),
            ToolSpec(name: "create_negative", description: "Proposes a new negative-prompt preset. The user must confirm it.",
                     parameters: object(["name": text, "terms": string("Comma-separated terms."), "autoAdd": ["type": "boolean"]], required: ["name", "terms"])),
            ToolSpec(name: "edit_negative", description: "Proposes changes to a negative preset: rename, replace terms, add or remove terms, auto-add on or off. The user must confirm it.",
                     parameters: object([
                        "preset": string("The preset's exact name."), "name": text, "terms": string("Replaces all terms."),
                        "add_terms": strings("Terms to add."), "remove_terms": strings("Terms to remove."), "autoAdd": ["type": "boolean"],
                     ], required: ["preset"])),
            ToolSpec(name: "delete_negative", description: "Proposes deleting a negative preset. The user must confirm it.",
                     parameters: object(["preset": string("The preset's exact name.")], required: ["preset"])),
            ToolSpec(name: "list_characters", description: "Lists the saved characters (name, appearance, outfit).",
                     parameters: object([:])),
            ToolSpec(name: "create_character", description: "Proposes a new saved character from a description. Characters must be adults and must not be real, identifiable people. The user must confirm it.",
                     parameters: object([
                        "name": text, "appearance": string("Look that stays the same: build, face, hair, skin, marks. No clothing."),
                        "outfit": string("Optional signature outfit."), "keepOutfit": ["type": "boolean"],
                     ], required: ["name", "appearance"])),
            ToolSpec(name: "edit_character", description: "Proposes changes to a saved character. The user must confirm it.",
                     parameters: object([
                        "character": string("The character's exact name."), "name": text, "appearance": text, "outfit": text, "keepOutfit": ["type": "boolean"],
                     ], required: ["character"])),
            ToolSpec(name: "delete_character", description: "Proposes deleting a saved character. The user must confirm it.",
                     parameters: object(["character": string("The character's exact name.")], required: ["character"])),
        ]
    }

    // MARK: Running a call

    /// Runs one call. Changes are appended to `proposals`; the returned text goes back to the model.
    func run(_ call: ToolCall, proposals: inout [ChatProposal]) -> String {
        let a = call.arguments
        func propose(_ action: ChatAction) -> String {
            proposals.append(ChatProposal(action: action))
            return "Proposed as a card in the chat: \(action.title). It is NOT applied yet; the user will click Apply or Cancel. Mention it briefly in your reply."
        }
        do {
            switch call.name {
            case "list_mods":
                var list = mods.mods
                if let tabName = a.string("tab") {
                    let tab = try findTab(tabName)
                    list = mods.mods(in: tab.id, limitedToSet: false)
                }
                return json(list.map { mod in
                    var item: [String: Any] = [
                        "name": mod.name, "summary": mod.summary, "tabs": tabNames(of: mod.id),
                        "strength": QuickMod.strengthName(mod.strength), "speed": mod.speed?.rawValue ?? "default",
                        "kind": mod.kind.rawValue,
                    ]
                    if mod.rating > 0 { item["rating"] = mod.rating }
                    if !mod.options.isEmpty { item["options"] = mod.options }
                    return item
                })
            case "read_mod":
                let mod = try findMod(a.string("mod"))
                var item = (try? JSONSerialization.jsonObject(with: Data(PromptBuilder.modJSON(mod).utf8))) as? [String: Any] ?? [:]
                item["tabs"] = tabNames(of: mod.id)
                item["position"] = (mods.index(of: mod.id) ?? 0) + 1
                return json(item)
            case "list_tabs":
                return json(mods.tabs.map { ["name": $0.name, "mods": $0.modIDs.count] })
            case "create_mod":
                guard let name = a.string("name"), let rules = a.string("rules") else { throw ToolProblem("name and rules are required") }
                var mod = QuickMod(name: mods.uniqueName(name), icon: "wand.and.stars", colorName: "purple", rules: rules)
                mod = try Self.applyModFields(a, to: mod, skipName: true)
                try Self.checkContent(mod.rules + " " + mod.summary + " " + mod.options.joined(separator: " "))
                let tabIDs = try (a.strings("tabs") ?? []).map { try findTab($0).id }
                return propose(.createMod(mod, tabIDs: tabIDs))
            case "edit_mod":
                let before = try findMod(a.string("mod"))
                var after = try Self.applyModFields(a, to: before, skipName: false)
                if after.name != before.name, mods.mods.contains(where: { $0.id != before.id && $0.name == after.name }) {
                    after.name = mods.uniqueName(after.name)
                }
                try Self.checkContent(after.rules + " " + after.summary + " " + after.options.joined(separator: " "))
                guard after != before else { return "Nothing would change; nothing was proposed." }
                return propose(.editMod(before: before, after: after))
            case "delete_mod":
                return propose(.deleteMod(try findMod(a.string("mod"))))
            case "arrange_mod":
                let mod = try findMod(a.string("mod"))
                let position = a.int("position").map { min(max($0, 1), mods.mods.count) }
                let add = try (a.strings("add_to_tabs") ?? []).map { try findTab($0).id }
                let remove = try (a.strings("remove_from_tabs") ?? []).map { try findTab($0).id }
                guard position != nil || !add.isEmpty || !remove.isEmpty else { throw ToolProblem("give a position or tabs to change") }
                return propose(.arrangeMod(modID: mod.id, name: mod.name, position: position, addTabs: add, removeTabs: remove))
            case "create_tab":
                guard let name = a.string("name"), !name.isEmpty else { throw ToolProblem("name is required") }
                guard !mods.tabs.contains(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) else {
                    throw ToolProblem("a tab named \(name) already exists")
                }
                return propose(.createTab(ModTab(name: name)))
            case "get_settings":
                return json([
                    "activeProvider": settings.activeProvider.rawValue,
                    "speeds": Dictionary(uniqueKeysWithValues: AIProviderKind.allCases.map { ($0.rawValue, settings.speed(for: $0).rawValue) }),
                    "targets": targets.sortedTargets.map { ["name": $0.name, "enabled": $0.isEnabled, "video": $0.isVideo] },
                    "locked": "Content guardrails (adults only, no identifying real people, orientation and depth pose rules), API keys and the analysis guidance can only be changed by the user in Settings, not from chat.",
                ])
            case "set_speed":
                guard let speed = a.string("speed").flatMap(ResponseSpeed.init(rawValue:)) else { throw ToolProblem("unknown speed") }
                let provider = a.string("provider").flatMap(AIProviderKind.init(rawValue:)) ?? settings.activeProvider
                let current = settings.speed(for: provider)
                guard current != speed else { return "It is already \(speed.rawValue); nothing was proposed." }
                return propose(.setSpeed(provider: provider, from: current, to: speed))
            case "set_target_enabled":
                guard let name = a.string("target"), let enabled = a.bool("enabled") else { throw ToolProblem("target and enabled are required") }
                guard let target = Self.find(name, in: targets.targets, name: \.name) else {
                    throw ToolProblem("no target named \(name). Targets: \(targets.targets.map(\.name).joined(separator: ", "))")
                }
                guard target.isEnabled != enabled else { return "It is already \(enabled ? "on" : "off"); nothing was proposed." }
                return propose(.setTarget(id: target.id, name: target.name, enabled: enabled))
            case "list_negatives":
                return json(negatives.presets.map { ["name": $0.name, "terms": $0.terms, "autoAdd": $0.autoAdd] })
            case "create_negative":
                guard let name = a.string("name"), let terms = a.string("terms") else { throw ToolProblem("name and terms are required") }
                return propose(.createNegative(NegativePreset(name: name, terms: terms, autoAdd: a.bool("autoAdd") ?? false)))
            case "edit_negative":
                let before = try findNegative(a.string("preset"))
                var after = before
                if let name = a.string("name"), !name.isEmpty { after.name = name }
                if let terms = a.string("terms") { after.terms = terms }
                if let add = a.strings("add_terms"), !add.isEmpty { after.terms = NegativeStore.merge(after.terms, adding: add.joined(separator: ", ")) }
                if let remove = a.strings("remove_terms"), !remove.isEmpty {
                    let drop = Set(remove.map { $0.lowercased().trimmingCharacters(in: .whitespaces) })
                    after.terms = after.terms.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
                        .filter { !$0.isEmpty && !drop.contains($0.lowercased()) }.joined(separator: ", ")
                }
                if let auto = a.bool("autoAdd") { after.autoAdd = auto }
                guard after != before else { return "Nothing would change; nothing was proposed." }
                return propose(.editNegative(before: before, after: after))
            case "delete_negative":
                return propose(.deleteNegative(try findNegative(a.string("preset"))))
            case "list_characters":
                return json(characters.characters.map { ["name": $0.name, "appearance": $0.appearance, "outfit": $0.outfit, "keepOutfit": $0.keepOutfit, "face": $0.faceSentence ?? ""] })
            case "create_character":
                guard let name = a.string("name"), let appearance = a.string("appearance") else { throw ToolProblem("name and appearance are required") }
                let character = SavedCharacter(name: name, appearance: appearance, outfit: a.string("outfit") ?? "", keepOutfit: a.bool("keepOutfit") ?? false)
                try Self.checkCharacter(character)
                return propose(.createCharacter(character))
            case "edit_character":
                let before = try findCharacter(a.string("character"))
                var after = before
                if let name = a.string("name"), !name.isEmpty { after.name = name }
                if let appearance = a.string("appearance") { after.appearance = appearance }
                if let outfit = a.string("outfit") { after.outfit = outfit }
                if let keep = a.bool("keepOutfit") { after.keepOutfit = keep }
                try Self.checkCharacter(after)
                guard after != before else { return "Nothing would change; nothing was proposed." }
                return propose(.editCharacter(before: before, after: after))
            case "delete_character":
                return propose(.deleteCharacter(try findCharacter(a.string("character"))))
            default:
                return "Error: there is no tool named \(call.name)."
            }
        } catch let problem as ToolProblem {
            return "Error: \(problem.message)"
        } catch {
            return "Error: \(error.localizedDescription)"
        }
    }

    // MARK: Applying

    /// Applies a confirmed proposal. Returns undo and redo steps, or throws when the thing is gone.
    func apply(_ action: ChatAction) throws -> (undo: () -> Void, redo: () -> Void) {
        let mods = mods, targets = targets, settings = settings, characters = characters, negatives = negatives
        switch action {
        case .createMod(let mod, let tabIDs):
            var after = mod
            after.name = mods.uniqueName(mod.name)
            let before = ModPlacement.capture(after.id, in: mods)
            mods.mods.append(after)
            mods.joinSelectedSet(after.id)
            for tab in tabIDs { mods.add(after.id, to: tab) }
            let done = ModPlacement.capture(after.id, in: mods)
            return ({ before.restore(in: mods) }, { done.restore(in: mods) })
        case .editMod(let before, let after):
            guard let i = mods.index(of: before.id) else { throw ToolProblem("The mod “\(before.name)” no longer exists.") }
            let old = mods.mods[i]
            var new = after
            new.rating = old.rating; new.useCount = old.useCount; new.lastUsed = old.lastUsed; new.lastChoice = old.lastChoice
            mods.mods[i] = new
            return ({ if let i = mods.index(of: old.id) { mods.mods[i] = old } },
                    { if let i = mods.index(of: new.id) { mods.mods[i] = new } })
        case .deleteMod(let mod):
            guard mods.index(of: mod.id) != nil else { throw ToolProblem("The mod “\(mod.name)” no longer exists.") }
            let before = ModPlacement.capture(mod.id, in: mods)
            mods.remove(id: mod.id)
            let done = ModPlacement.capture(mod.id, in: mods)
            return ({ before.restore(in: mods) }, { done.restore(in: mods) })
        case .arrangeMod(let id, let name, let position, let addTabs, let removeTabs):
            guard let i = mods.index(of: id) else { throw ToolProblem("The mod “\(name)” no longer exists.") }
            let before = ModPlacement.capture(id, in: mods)
            if let position {
                let mod = mods.mods.remove(at: i)
                mods.mods.insert(mod, at: min(max(position - 1, 0), mods.mods.count))
            }
            for tab in addTabs where !mods.contains(id, in: tab) { mods.add(id, to: tab) }
            for tab in removeTabs where mods.contains(id, in: tab) { mods.toggle(id, in: tab) }
            let done = ModPlacement.capture(id, in: mods)
            return ({ before.restore(in: mods) }, { done.restore(in: mods) })
        case .createTab(let tab):
            mods.tabs.append(tab)
            return ({ mods.tabs.removeAll { $0.id == tab.id } },
                    { if !mods.tabs.contains(where: { $0.id == tab.id }) { mods.tabs.append(tab) } })
        case .setSpeed(let provider, let from, let to):
            settings.setSpeed(to, for: provider)
            return ({ settings.setSpeed(from, for: provider) }, { settings.setSpeed(to, for: provider) })
        case .setTarget(let id, let name, let enabled):
            guard let i = targets.index(of: id) else { throw ToolProblem("The target “\(name)” no longer exists.") }
            targets.targets[i].isEnabled = enabled
            return ({ if let i = targets.index(of: id) { targets.targets[i].isEnabled = !enabled } },
                    { if let i = targets.index(of: id) { targets.targets[i].isEnabled = enabled } })
        case .createNegative(let preset):
            negatives.presets.append(preset)
            return ({ negatives.presets.removeAll { $0.id == preset.id } },
                    { if !negatives.presets.contains(where: { $0.id == preset.id }) { negatives.presets.append(preset) } })
        case .editNegative(let before, let after):
            guard let i = negatives.presets.firstIndex(where: { $0.id == before.id }) else { throw ToolProblem("The preset “\(before.name)” no longer exists.") }
            let old = negatives.presets[i]
            negatives.presets[i] = after
            return ({ Self.replace(old, in: &negatives.presets) }, { Self.replace(after, in: &negatives.presets) })
        case .deleteNegative(let preset):
            guard let i = negatives.presets.firstIndex(where: { $0.id == preset.id }) else { throw ToolProblem("The preset “\(preset.name)” no longer exists.") }
            let old = negatives.presets.remove(at: i)
            return ({ negatives.presets.insert(old, at: min(i, negatives.presets.count)) },
                    { negatives.presets.removeAll { $0.id == old.id } })
        case .createCharacter(let character):
            characters.characters.append(character)
            return ({ characters.characters.removeAll { $0.id == character.id } },
                    { if !characters.characters.contains(where: { $0.id == character.id }) { characters.characters.append(character) } })
        case .editCharacter(let before, let after):
            guard let i = characters.characters.firstIndex(where: { $0.id == before.id }) else { throw ToolProblem("“\(before.name)” no longer exists.") }
            let old = characters.characters[i]
            characters.characters[i] = after
            return ({ Self.replace(old, in: &characters.characters) }, { Self.replace(after, in: &characters.characters) })
        case .deleteCharacter(let character):
            // Removed from the list only; the thumbnail file stays so Undo brings it back whole.
            guard let i = characters.characters.firstIndex(where: { $0.id == character.id }) else { throw ToolProblem("“\(character.name)” no longer exists.") }
            let old = characters.characters.remove(at: i)
            return ({ characters.characters.insert(old, at: min(i, characters.characters.count)) },
                    { characters.characters.removeAll { $0.id == old.id } })
        }
    }

    /// Before → after rows for the card.
    func changes(for action: ChatAction) -> [ModFieldChange] {
        switch action {
        case .createMod(let mod, let tabIDs):
            var rows = ModFieldChange.changes(from: QuickMod(name: "", icon: "", colorName: "", rules: ""), to: mod)
                .map { ModFieldChange(field: $0.field, old: "", new: $0.new, isLongText: $0.isLongText) }
            let names = tabIDs.compactMap { id in mods.tabs.first { $0.id == id }?.name }
            if !names.isEmpty { rows.insert(ModFieldChange(field: "Tabs", old: "", new: names.joined(separator: ", ")), at: 1) }
            return rows
        case .editMod(let before, let after):
            return ModFieldChange.changes(from: before, to: after)
        case .deleteMod(let mod):
            return [ModFieldChange(field: "Mod", old: mod.name, new: "Deleted"), ModFieldChange(field: "Rules", old: mod.rules, new: "", isLongText: true)]
                .filter { !($0.isLongText && $0.old.isEmpty) }
        case .arrangeMod(let id, _, let position, let addTabs, let removeTabs):
            var rows: [ModFieldChange] = []
            if let position {
                rows.append(ModFieldChange(field: "Position", old: mods.index(of: id).map { "\($0 + 1)" } ?? "", new: "\(position)"))
            }
            let current = tabNames(of: id)
            var next = current
            next.removeAll { name in removeTabs.contains { tab in mods.tabs.first { $0.id == tab }?.name == name } }
            next += addTabs.compactMap { tab in mods.tabs.first { $0.id == tab }?.name }.filter { !next.contains($0) }
            if next != current { rows.append(ModFieldChange(field: "Tabs", old: current.joined(separator: ", "), new: next.joined(separator: ", "))) }
            return rows
        case .createTab(let tab):
            return [ModFieldChange(field: "Tab", old: "", new: tab.name)]
        case .setSpeed(_, let from, let to):
            return [ModFieldChange(field: "Speed", old: from.title, new: to.title)]
        case .setTarget(_, _, let enabled):
            return [ModFieldChange(field: "Target", old: enabled ? "Off" : "On", new: enabled ? "On" : "Off")]
        case .createNegative(let preset):
            return [ModFieldChange(field: "Name", old: "", new: preset.name), ModFieldChange(field: "Terms", old: "", new: preset.terms, isLongText: true),
                    ModFieldChange(field: "Auto-add", old: "", new: preset.autoAdd ? "On" : "Off")]
        case .editNegative(let before, let after):
            var rows: [ModFieldChange] = []
            if before.name != after.name { rows.append(ModFieldChange(field: "Name", old: before.name, new: after.name)) }
            if before.terms != after.terms { rows.append(ModFieldChange(field: "Terms", old: before.terms, new: after.terms, isLongText: true)) }
            if before.autoAdd != after.autoAdd { rows.append(ModFieldChange(field: "Auto-add", old: before.autoAdd ? "On" : "Off", new: after.autoAdd ? "On" : "Off")) }
            return rows
        case .deleteNegative(let preset):
            return [ModFieldChange(field: "Preset", old: preset.name, new: "Deleted")]
        case .createCharacter(let character):
            var rows = [ModFieldChange(field: "Name", old: "", new: character.name),
                        ModFieldChange(field: "Appearance", old: "", new: character.appearance, isLongText: true)]
            if !character.outfit.isEmpty { rows.append(ModFieldChange(field: "Outfit", old: "", new: character.outfit, isLongText: true)) }
            return rows
        case .editCharacter(let before, let after):
            var rows: [ModFieldChange] = []
            if before.name != after.name { rows.append(ModFieldChange(field: "Name", old: before.name, new: after.name)) }
            if before.appearance != after.appearance { rows.append(ModFieldChange(field: "Appearance", old: before.appearance, new: after.appearance, isLongText: true)) }
            if before.outfit != after.outfit { rows.append(ModFieldChange(field: "Outfit", old: before.outfit, new: after.outfit, isLongText: true)) }
            if before.keepOutfit != after.keepOutfit { rows.append(ModFieldChange(field: "Keep outfit", old: before.keepOutfit ? "On" : "Off", new: after.keepOutfit ? "On" : "Off")) }
            return rows
        case .deleteCharacter(let character):
            return [ModFieldChange(field: "Character", old: character.name, new: "Deleted")]
        }
    }

    // MARK: Helpers

    struct ToolProblem: Error, LocalizedError {
        let message: String
        init(_ message: String) { self.message = message }
        var errorDescription: String? { message }
    }

    private func findMod(_ name: String?) throws -> QuickMod {
        guard let name, !name.isEmpty else { throw ToolProblem("say which mod") }
        if let mod = Self.find(name, in: mods.mods, name: \.name) { return mod }
        throw ToolProblem("no mod named “\(name)”. Use list_mods to see the names.")
    }

    private func findTab(_ name: String) throws -> ModTab {
        if let tab = Self.find(name, in: mods.tabs, name: \.name) { return tab }
        throw ToolProblem("no tab named “\(name)”. Tabs: \(mods.tabs.map(\.name).joined(separator: ", ")). Use create_tab first if it should be new.")
    }

    private func findNegative(_ name: String?) throws -> NegativePreset {
        guard let name, let preset = Self.find(name, in: negatives.presets, name: \.name) else {
            throw ToolProblem("no negative preset named “\(name ?? "")”. Use list_negatives.")
        }
        return preset
    }

    private func findCharacter(_ name: String?) throws -> SavedCharacter {
        guard let name, let character = Self.find(name, in: characters.characters, name: \.name) else {
            throw ToolProblem("no character named “\(name ?? "")”. Use list_characters.")
        }
        return character
    }

    /// Exact (case-insensitive) match first, then a single partial match.
    static func find<T>(_ query: String, in items: [T], name: KeyPath<T, String>) -> T? {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if let exact = items.first(where: { $0[keyPath: name].caseInsensitiveCompare(q) == .orderedSame }) { return exact }
        let partial = items.filter { $0[keyPath: name].localizedCaseInsensitiveContains(q) }
        return partial.count == 1 ? partial[0] : nil
    }

    private func tabNames(of id: QuickMod.ID) -> [String] {
        mods.tabs.filter { $0.modIDs.contains(id) }.map(\.name)
    }

    private func json(_ value: Any) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: value, options: [.sortedKeys]) else { return "[]" }
        return String(decoding: data, as: UTF8.self)
    }

    static func replace<T: Identifiable>(_ value: T, in array: inout [T]) {
        if let i = array.firstIndex(where: { $0.id == value.id }) { array[i] = value }
    }

    static func applyModFields(_ a: [String: Any], to base: QuickMod, skipName: Bool) throws -> QuickMod {
        var mod = base
        if !skipName, let value = a.string("name"), !value.isEmpty { mod.name = value }
        if let value = a.string("icon"), !value.isEmpty { mod.icon = value }
        if let value = a.string("color")?.lowercased(), QuickMod.colorChoices.contains(where: { $0.name == value }) { mod.colorName = value }
        if let value = a.string("summary") { mod.summary = value }
        if let value = a.string("rules") {
            guard !value.isEmpty else { throw ToolProblem("rules can't be empty") }
            mod.rules = value
        }
        if let value = a.strings("options") {
            mod.options = value
            if !value.isEmpty, base.options.isEmpty, a.string("askMode") == nil { mod.askMode = .always }
        }
        if let value = a.bool("allowCustomOption") { mod.allowCustomOption = value }
        if let value = a.bool("allowsMultiple") { mod.allowsMultiple = value }
        if let value = a.bool("changesPose") { mod.changesPose = value }
        if let value = a.strings("aspects") { mod.aspects = value }
        if let value = a.string("askMode").flatMap({ ModAskMode(rawValue: $0.lowercased()) }) { mod.askMode = value }
        if let value = a.int("strength") { mod.strength = min(max(value, 1), 5) }
        if let value = a.string("speed")?.lowercased() { mod.speed = ResponseSpeed(rawValue: value) }
        if let value = a.string("kind").flatMap({ ModKind(rawValue: $0.lowercased()) }) { mod.kind = value }
        return mod
    }

    /// Mods may not ask for explicit content, minors in suggestive contexts or real people.
    static func checkContent(_ text: String) throws {
        let lower = text.lowercased()
        if let reason = ContentGuard.problem(in: text) {
            throw ToolProblem("that can't be proposed: \(reason). Sexual or nude content is for adults (21+) only.")
        }
        // Without Adult content (Settings → General), mods stay non-explicit. Genital appearance is never described.
        let banned = PromptBuilder.adultContent
            ? [#"\bgenital"#, #"\bunderage\b"#, #"\bloli\b"#]
            : [#"\bexplicit sex"#, #"\bpornograph"#, #"\bsex acts?\b"#, #"\bgenital"#, #"\bunderage\b"#, #"\bloli\b"#]
        if banned.contains(where: { lower.range(of: $0, options: .regularExpression) != nil }) {
            throw ToolProblem(PromptBuilder.adultContent
                ? "that can't be proposed: mods never describe genitals or involve minors."
                : "that can't be proposed: mods may not ask for explicit sexual content or involve minors (Adult content is off in Settings).")
        }
    }

    /// Saved characters must be adults (the same rule as character cards).
    static func checkCharacter(_ character: SavedCharacter) throws {
        let text = (character.appearance + " " + character.outfit + " " + character.name).lowercased()
        let words = ["child", "children", "kid", "teen", "teenage", "teenager", "minor", "underage", "preteen", "toddler", "schoolgirl", "schoolboy", "loli"]
        let young = words.contains { text.range(of: "\\b\($0)s?\\b", options: .regularExpression) != nil }
        let ageMatch = text.range(of: #"\b(\d{1,2})[- ]?(year|yr)s?[- ]?old\b"#, options: .regularExpression)
            .flatMap { Int(text[$0].prefix { $0.isNumber }) }
        if young || (ageMatch.map { $0 < ContentGuard.minimumAge } ?? false) {
            throw ToolProblem("characters must be adults (\(ContentGuard.minimumAge) or older); this one can't be saved.")
        }
    }
}

/// Where a mod sits (library position and tab positions), to undo creates, deletes and moves exactly.
struct ModPlacement {
    let id: QuickMod.ID
    let mod: QuickMod?
    let index: Int
    let tabPositions: [ModTab.ID: Int]
    let pinPosition: Int?
    let setPositions: [ModSet.ID: Int]

    @MainActor
    static func capture(_ id: QuickMod.ID, in store: ModStore) -> ModPlacement {
        let index = store.index(of: id)
        var positions: [ModTab.ID: Int] = [:]
        for tab in store.tabs { if let p = tab.modIDs.firstIndex(of: id) { positions[tab.id] = p } }
        var inSets: [ModSet.ID: Int] = [:]
        for set in store.sets { if let p = set.modIDs.firstIndex(of: id) { inSets[set.id] = p } }
        return ModPlacement(id: id, mod: index.map { store.mods[$0] }, index: index ?? store.mods.count, tabPositions: positions,
                            pinPosition: store.pinned.firstIndex(of: id), setPositions: inSets)
    }

    @MainActor
    func restore(in store: ModStore) {
        // There was no mod: undoing a new one, or deleting it again.
        guard let mod else {
            store.remove(id: id)
            return
        }
        // Keep the newest edits of the mod itself if it still exists.
        let current = store.index(of: id).map { store.mods[$0] }
        store.mods.removeAll { $0.id == id }
        for i in store.tabs.indices { store.tabs[i].modIDs.removeAll { $0 == id } }
        store.mods.insert(current ?? mod, at: min(index, store.mods.count))
        // A deleted mod that comes back gets its pin and sets back.
        if current == nil {
            if let pinPosition, !store.isPinned(id) { store.pinned.insert(id, at: min(pinPosition, store.pinned.count)) }
            for i in store.sets.indices {
                guard let p = setPositions[store.sets[i].id], !store.sets[i].modIDs.contains(id) else { continue }
                store.sets[i].modIDs.insert(id, at: min(p, store.sets[i].modIDs.count))
            }
        }
        for i in store.tabs.indices {
            if let p = tabPositions[store.tabs[i].id] { store.tabs[i].modIDs.insert(id, at: min(p, store.tabs[i].modIDs.count)) }
        }
    }
}

private extension Dictionary where Key == String, Value == Any {
    func string(_ key: String) -> String? {
        (self[key] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func strings(_ key: String) -> [String]? {
        if let list = self[key] as? [Any] { return list.compactMap { ($0 as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty } }
        if let text = self[key] as? String { return text.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty } }
        return nil
    }

    func int(_ key: String) -> Int? {
        if let number = self[key] as? NSNumber { return number.intValue }
        return (self[key] as? String).flatMap { Int($0) }
    }

    func bool(_ key: String) -> Bool? {
        if let value = self[key] as? Bool { return value }
        if let text = self[key] as? String { return ["true", "yes", "on"].contains(text.lowercased()) ? true : (["false", "no", "off"].contains(text.lowercased()) ? false : nil) }
        return nil
    }
}
