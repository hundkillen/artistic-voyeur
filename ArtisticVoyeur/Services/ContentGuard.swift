import Foundation

/// Checks on this Mac, before anything is shown or saved: a prompt or mod that is sexual or nude must never
/// also be child- or teen-coded, or give anyone an age under 21. Whatever the settings, this can't be turned off.
enum ContentGuard {
    struct Blocked: LocalizedError {
        let reason: String
        var errorDescription: String? { "Stopped on this Mac: \(reason)" }
        var recoverySuggestion: String? {
            "Sexual or nude prompts may only show adults (21+), with no child- or teen-coded words. Nothing was changed."
        }
    }

    /// Lowest age the app writes for anyone.
    static let minimumAge = 21

    /// Sexual or nude wording (prefix matches, lowercase).
    static let sexualPatterns = [
        #"\bsex(ual|ually|y)?\b"#, #"\bintercourse"#, #"\bpenetrat"#, #"\boral sex"#, #"\bfellatio"#, #"\bcunnilingus"#,
        #"\bblow ?jobs?\b"#, #"\bmasturbat"#, #"\borgasm"#, #"\berection"#, #"\bmaking love\b"#, #"\bcoitus"#,
        #"\berotic"#, #"\bnude\b"#, #"\bnudity\b"#, #"\bnaked\b"#, #"\btopless\b"#, #"\bundress"#, #"\blingerie\b"#,
        #"\bseductive"#, #"\baroused\b"#, #"\bsensual"#, #"\bboudoir\b"#,
    ]

    /// Child- or teen-coded wording: never together with sexual or nude wording.
    static let youthPatterns = [
        #"\bteen(s|age|aged|ager|agers)?\b"#, #"\bpre-?teens?\b"#, #"\btweens?\b"#, #"\bschool ?girls?\b"#,
        #"\bschool ?boys?\b"#, #"\bschool uniforms?\b"#, #"\bhigh school\b"#, #"\bmiddle school\b"#, #"\bbarely legal\b"#,
        #"\bchild(like|ish|ren)?\b"#, #"\bkids?\b"#, #"\blittle (girl|boy)s?\b"#, #"\byoung (girl|boy)s?\b"#,
        #"\bunder-?age"#, #"\badolescen"#, #"\b(pre)?pubescent\b"#, #"\bloli(ta)?\b"#, #"\bjailbait\b"#,
        #"\btoddlers?\b"#, #"\bstep-?daughters?\b"#,
    ]

    /// Ages written in the text ("19-year-old", "aged 19", "age: 19").
    static func ages(in text: String) -> [Int] {
        let patterns = [#"\b(\d{1,3})[- ]?(?:years?|yrs?)[- ]?old\b"#, #"\baged? ?:? ?(\d{1,3})\b"#, #"\b(\d{1,3}) ?y/?o\b"#]
        var found: [Int] = []
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { continue }
            let range = NSRange(text.startIndex..., in: text)
            for match in regex.matches(in: text, range: range) {
                if let r = Range(match.range(at: 1), in: text), let age = Int(text[r]) { found.append(age) }
            }
        }
        return found
    }

    private static func firstMatch(_ patterns: [String], in lower: String) -> String? {
        for pattern in patterns {
            if let range = lower.range(of: pattern, options: .regularExpression) { return String(lower[range]) }
        }
        return nil
    }

    /// Why the text can't be used, or nil when it's fine.
    static func problem(in text: String) -> String? {
        let lower = text.lowercased()
        guard firstMatch(sexualPatterns, in: lower) != nil else { return nil }
        if let word = firstMatch(youthPatterns, in: withoutNegations(lower)) {
            return "a sexual or nude description together with “\(word)”"
        }
        if let age = ages(in: lower).first(where: { $0 < minimumAge }) {
            return "a sexual or nude description with someone aged \(age) (the minimum is \(minimumAge))"
        }
        return nil
    }

    /// Removes youth words that are clearly negated ("never a teen", "not childlike", "no minors", "nothing
    /// youth-coded"), so a rule that keeps people adult doesn't trip the check. A youth word anywhere else still counts.
    static func withoutNegations(_ lower: String) -> String {
        let youth = #"(?:teen(?:s|age|aged|ager|agers)?|pre-?teens?|tweens?|child(?:like|ish|ren)?|kids?|minors?|under-?age\w*|adolescen\w*|(?:pre)?pubescent|youth(?:-coded|ful)?|young(?:er)?(?:-looking| looking)?)"#
        let negation = #"\b(?:not|never|no|nor|without|nothing|non|avoid(?:s|ing)?|isn't|aren't|don't|do not|must not|mustn't)\b(?:[ ,/-]+(?:a|an|any|one|even|remotely|ever|be|look|looks|looking|like|seem|seems|appear|appears|make|made|her|him|them|into|of|or|and|anyone|anybody|people|person|subjects?|everyone|coded|youth-coded)){0,4}[ ,/-]+"# + youth + #"(?:[ ,/-]+(?:or|and|nor|/)[ ,/-]+"# + youth + #")*\b"#
        return lower.replacingOccurrences(of: negation, with: " ", options: .regularExpression)
    }

    static func check(_ texts: [String]) throws {
        for text in texts {
            if let reason = problem(in: text) { throw Blocked(reason: reason) }
        }
    }
}
