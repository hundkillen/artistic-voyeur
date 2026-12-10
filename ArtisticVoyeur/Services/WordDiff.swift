import Foundation

/// A word-level diff between two prompts.
enum WordDiff {
    enum Part: Equatable {
        case same(String)
        case added(String)
        case removed(String)
    }

    /// Diff from `old` to `new`: words only in `new` are added, words only in `old` are removed.
    static func diff(from old: String, to new: String) -> [Part] {
        let a = tokens(old), b = tokens(new)
        guard a.count * b.count <= 400_000 else { return [.removed(old), .added(new)] }
        // Longest common subsequence table.
        var lcs = Array(repeating: Array(repeating: 0, count: b.count + 1), count: a.count + 1)
        for i in stride(from: a.count - 1, through: 0, by: -1) {
            for j in stride(from: b.count - 1, through: 0, by: -1) {
                lcs[i][j] = a[i] == b[j] ? lcs[i + 1][j + 1] + 1 : max(lcs[i + 1][j], lcs[i][j + 1])
            }
        }
        var parts: [Part] = []
        func push(_ part: Part) {
            switch (parts.last, part) {
            case (.same(let x)?, .same(let y)): parts[parts.count - 1] = .same(x + y)
            case (.added(let x)?, .added(let y)): parts[parts.count - 1] = .added(x + y)
            case (.removed(let x)?, .removed(let y)): parts[parts.count - 1] = .removed(x + y)
            default: parts.append(part)
            }
        }
        var i = 0, j = 0
        while i < a.count && j < b.count {
            if a[i] == b[j] { push(.same(a[i])); i += 1; j += 1 }
            else if lcs[i + 1][j] >= lcs[i][j + 1] { push(.removed(a[i])); i += 1 }
            else { push(.added(b[j])); j += 1 }
        }
        while i < a.count { push(.removed(a[i])); i += 1 }
        while j < b.count { push(.added(b[j])); j += 1 }
        return parts
    }

    /// "Remove This Change": undoes the change `before → after` inside `current` (which may have changed since),
    /// word for word. Returns nil when that can't be done exactly (the words were changed again, the change is
    /// spread over much of the text, or the result looks broken), so the caller can ask the AI instead.
    static func revert(change before: String, to after: String, in current: String) -> String? {
        if current == after { return before }
        if before == after { return current }
        let parts = diff(from: before, to: after)
        let afterTokens = tokens(after)
        // Hunks: removed/added runs with the unchanged text around them.
        struct Hunk { var left: String; var removed: String; var added: String; var right: String }
        var hunks: [Hunk] = []
        var changedWords = 0
        var index = 0
        while index < parts.count {
            guard case .same = parts[index] else {
                var removed = "", added = ""
                var j = index
                while j < parts.count {
                    if case .removed(let text) = parts[j] { removed += text; j += 1 }
                    else if case .added(let text) = parts[j] { added += text; j += 1 }
                    else { break }
                }
                changedWords += tokens(added).count + tokens(removed).count
                var left = "", right = ""
                if index > 0, case .same(let text) = parts[index - 1] { left = String(tokens(text).suffix(4).joined()) }
                if j < parts.count, case .same(let text) = parts[j] { right = String(tokens(text).prefix(4).joined()) }
                hunks.append(Hunk(left: left, removed: removed, added: added, right: right))
                index = j
                continue
            }
            index += 1
        }
        guard !hunks.isEmpty, hunks.count <= 12,
              Double(changedWords) <= Double(max(afterTokens.count, 1)) * 0.5
        else { return nil }
        var text = current
        for hunk in hunks {
            // Widest unique anchor first; a pure insertion needs at least one side of context.
            let tries: [(String, String)] = [(hunk.left, hunk.right), (hunk.left, ""), ("", hunk.right)]
                + (hunk.added.split(whereSeparator: \.isWhitespace).count >= 3 ? [("", "")] : [])
            var done = false
            for (left, right) in tries {
                let find = left + hunk.added + right
                guard !find.trimmingCharacters(in: .whitespaces).isEmpty,
                      text.components(separatedBy: find).count == 2,
                      let range = text.range(of: find)
                else { continue }
                text.replaceSubrange(range, with: left + hunk.removed + right)
                done = true
                break
            }
            guard done else { return nil }
        }
        // Looks broken? (a word doubled that wasn't before, or empty)
        func doubled(_ s: String) -> Int {
            let words = s.lowercased().split(whereSeparator: { !$0.isLetter })
            return zip(words, words.dropFirst()).filter { $0 == $1 }.count
        }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, doubled(text) <= doubled(current) + doubled(before) else { return nil }
        return text
    }

    /// Words with their trailing whitespace, so joining them rebuilds the text.
    private static func tokens(_ text: String) -> [String] {
        var result: [String] = []
        var current = ""
        var inSpace = false
        for ch in text {
            if ch.isWhitespace {
                inSpace = true
                current.append(ch)
            } else {
                if inSpace { result.append(current); current = ""; inSpace = false }
                current.append(ch)
            }
        }
        if !current.isEmpty { result.append(current) }
        return result
    }
}
