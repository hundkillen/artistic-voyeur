import SwiftUI

/// The categories the Organize view sorts a prompt into.
enum PromptSection: String, CaseIterable, Identifiable, Codable, Sendable {
    case subject, wardrobe, pose, setting, lighting, camera, style, other

    var id: String { rawValue }

    var title: String {
        switch self {
        case .subject: "Subject"
        case .wardrobe: "Wardrobe"
        case .pose: "Pose & Expression"
        case .setting: "Setting"
        case .lighting: "Lighting"
        case .camera: "Camera"
        case .style: "Style & Color"
        case .other: "Other"
        }
    }

    /// What goes in the section (also used to instruct the classifier).
    var hint: String {
        switch self {
        case .subject: "who/what the subject is, looks, face, hair, body, skin"
        case .wardrobe: "clothing, shoes, accessories, jewelry"
        case .pose: "pose, gesture, body position, action, expression, gaze"
        case .setting: "location, background, props, environment, time, weather"
        case .lighting: "light sources, direction, quality, shadows, time-of-day light"
        case .camera: "camera angle, shot size, lens, focal length, distance, depth of field, camera settings, framing, composition"
        case .style: "medium, art style, color palette, grading, mood, film look, quality/render tags"
        case .other: "anything else (parameters, text in the image, misc.)"
        }
    }

    /// System colours adapt to light and dark mode.
    var color: Color {
        switch self {
        case .subject: .pink
        case .wardrobe: .purple
        case .pose: .orange
        case .setting: .green
        case .lighting: .yellow
        case .camera: .blue
        case .style: .teal
        case .other: .gray
        }
    }
}

/// One piece of the prompt and its section. Pieces cover the whole prompt in order.
struct PromptSpan: Hashable, Codable, Sendable {
    var text: String
    var section: PromptSection
}

/// The cached classification of a prompt, valid only while the prompt text is unchanged.
struct OrganizedPrompt: Hashable, Codable, Sendable {
    var prompt: String
    var spans: [PromptSpan]

    /// Concatenating the spans gives back the prompt exactly.
    var isValid: Bool { spans.map(\.text).joined() == prompt }

    func text(of section: PromptSection) -> String {
        spans.filter { $0.section == section }
            .map { $0.text.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    var presentSections: [PromptSection] {
        PromptSection.allCases.filter { s in spans.contains { $0.section == s && !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty } }
    }

    /// Builds spans from the classifier's phrases: each phrase is found in the prompt in order, so
    /// nothing is lost or reworded even if the model paraphrased or skipped something.
    /// Text between matches joins the previous phrase (punctuation, spaces) or "Other" if it's real words.
    static func align(prompt: String, phrases: [(String, PromptSection)]) -> OrganizedPrompt {
        var spans: [PromptSpan] = []
        var cursor = prompt.startIndex

        func appendGap(_ gap: Substring) {
            guard !gap.isEmpty else { return }
            let hasWords = gap.contains { $0.isLetter || $0.isNumber }
            if !hasWords, let last = spans.indices.last {
                spans[last].text += gap
            } else {
                spans.append(PromptSpan(text: String(gap), section: .other))
            }
        }

        for (phrase, section) in phrases {
            let needle = phrase.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !needle.isEmpty,
                  let range = prompt.range(of: needle, options: [.caseInsensitive], range: cursor..<prompt.endIndex)
            else { continue }
            appendGap(prompt[cursor..<range.lowerBound])
            spans.append(PromptSpan(text: String(prompt[range]), section: section))
            cursor = range.upperBound
        }
        appendGap(prompt[cursor..<prompt.endIndex])

        // Merge neighbours of the same section.
        var merged: [PromptSpan] = []
        for span in spans {
            if let last = merged.last, last.section == span.section {
                merged[merged.count - 1].text += span.text
            } else {
                merged.append(span)
            }
        }
        return OrganizedPrompt(prompt: prompt, spans: merged)
    }

    /// Replaces one section's text and returns the new prompt and its spans (no AI call needed).
    /// The new text goes where that section first appeared; its other pieces are removed.
    func replacing(_ section: PromptSection, with newText: String) -> OrganizedPrompt {
        var spans: [PromptSpan] = []
        var inserted = false
        let clean = newText.trimmingCharacters(in: .whitespacesAndNewlines)
        for span in self.spans {
            if span.section == section {
                guard !inserted else { continue }
                inserted = true
                if !clean.isEmpty {
                    // Keep the separator that followed the old text (", " or ". "), unless the edit has its own.
                    let tail = String(span.text.reversed().prefix { !$0.isLetter && !$0.isNumber }.reversed())
                    let ownPunct = clean.last.map { $0.isPunctuation } == true
                    let suffix = ownPunct ? String(tail.drop { $0.isPunctuation }) : tail
                    spans.append(PromptSpan(text: clean + suffix, section: section))
                }
            } else {
                spans.append(span)
            }
        }
        if !inserted, !clean.isEmpty {
            if let last = spans.indices.last, spans[last].text.last?.isWhitespace == false { spans[last].text += " " }
            spans.append(PromptSpan(text: clean, section: section))
        }
        let text = spans.map(\.text).joined()
        return OrganizedPrompt(prompt: text, spans: spans)
    }
}
