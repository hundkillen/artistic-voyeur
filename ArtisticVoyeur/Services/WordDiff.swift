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
