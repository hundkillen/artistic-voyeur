import Foundation
import ImageIO

/// Finds the images on web pages the user pastes, for "Make a Style from Images".
///
/// Only the pages given are fetched (no crawling, no following links), each page's robots.txt is
/// respected, and logged-in pages aren't supported: requests carry no cookies.
enum WebImageCollector {
    /// What one page gave.
    struct PageResult: Sendable {
        var page: URL
        var imageURLs: [URL]
        /// Set when the page wasn't read; shown to the user.
        var note: String?
    }

    static let userAgent = "ArtisticVoyeur/1.0 (Macintosh; style reference collector)"
    /// Most images taken from one page.
    static let perPageLimit = 80

    /// Turns pasted text (URLs separated by spaces, commas or new lines) into web addresses.
    static func pageURLs(in text: String) -> [URL] {
        var seen = Set<String>()
        return text.components(separatedBy: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ",;")))
            .compactMap { raw -> URL? in
                var value = raw.trimmingCharacters(in: CharacterSet(charactersIn: "<>\"'()[]"))
                guard !value.isEmpty, value.contains(".") else { return nil }
                if !value.lowercased().hasPrefix("http://"), !value.lowercased().hasPrefix("https://") { value = "https://" + value }
                guard let url = URL(string: value), let host = url.host(), host.contains("."),
                      seen.insert(url.absoluteString).inserted
                else { return nil }
                return url
            }
    }

    // MARK: Pages

    static func collect(from page: URL) async -> PageResult {
        let session = URLSession(configuration: .ephemeral)
        defer { session.finishTasksAndInvalidate() }
        // Tumblr blogs list their photos through a public read API; the HTML is often script-built.
        var source = page
        if let host = page.host()?.lowercased(), host.hasSuffix(".tumblr.com"), host != "www.tumblr.com",
           var components = URLComponents(string: "https://\(host)/api/read/json") {
            components.queryItems = [URLQueryItem(name: "num", value: "50"), URLQueryItem(name: "type", value: "photo")]
            source = components.url ?? page
        }

        if await !RobotsRules.allows(source, session: session) {
            return PageResult(page: page, imageURLs: [], note: "The site's robots.txt asks apps like this not to read that page, so it was skipped. Save the images yourself and drop them here instead.")
        }
        do {
            var request = URLRequest(url: source, timeoutInterval: 20)
            request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
            request.setValue("text/html,application/xhtml+xml,application/json;q=0.9,*/*;q=0.5", forHTTPHeaderField: "Accept")
            request.httpShouldHandleCookies = false
            let (data, response) = try await session.data(for: request)
            if let http = response as? HTTPURLResponse {
                switch http.statusCode {
                case 200..<300: break
                case 401, 403: return PageResult(page: page, imageURLs: [], note: "The page needs a login or blocks apps (\(http.statusCode)). Logged-in sites aren't supported yet.")
                case 404: return PageResult(page: page, imageURLs: [], note: "The page wasn't found (404).")
                default: return PageResult(page: page, imageURLs: [], note: "The site answered with an error (\(http.statusCode)).")
                }
            }
            guard data.count < 15_000_000 else { return PageResult(page: page, imageURLs: [], note: "The page is too large to read.") }
            let text = String(decoding: data, as: UTF8.self)
            let base = response.url ?? source
            let found = source == page ? imageURLs(inHTML: text, base: base) : tumblrImageURLs(in: text)
            let images = Array(found.prefix(perPageLimit))
            return PageResult(page: page, imageURLs: images, note: images.isEmpty ? "No images were found in the page's HTML. Some galleries build their images with scripts; the Chrome extension can send those instead." : nil)
        } catch {
            return PageResult(page: page, imageURLs: [], note: "Couldn't open the page: \(error.localizedDescription)")
        }
    }

    // MARK: HTML

    /// Image addresses in a page: <img> (src, lazy-load attributes, the largest srcset entry), <source srcset>,
    /// og:image and links that point straight at image files. Icons, SVGs and tracking pixels are skipped.
    static func imageURLs(inHTML html: String, base: URL) -> [URL] {
        var base = base
        if let baseHref = firstMatch(#"<base\b[^>]*\bhref\s*=\s*["']([^"']+)["']"#, in: html),
           let url = URL(string: decodeEntities(baseHref), relativeTo: base) {
            base = url.absoluteURL
        }
        var candidates: [String] = []

        // og:image first: it is usually the page's main picture.
        for tag in matches(#"<meta\b[^>]*>"#, in: html) {
            let attributes = attributes(of: tag)
            let key = (attributes["property"] ?? attributes["name"] ?? "").lowercased()
            if ["og:image", "og:image:url", "twitter:image"].contains(key), let content = attributes["content"] {
                candidates.append(content)
            }
        }
        for tag in matches(#"<(?:img|source)\b[^>]*>"#, in: html) {
            // One address per tag: the largest srcset entry, else a lazy-load attribute, else src.
            let attributes = attributes(of: tag)
            let sets = ["data-srcset", "srcset"].compactMap { attributes[$0].flatMap(largest(inSrcset:)) }
            let singles = ["data-full", "data-large", "data-original", "data-lazy-src", "data-src", "data-url", "src"]
                .compactMap { attributes[$0] }.filter { !$0.hasPrefix("data:") && !$0.isEmpty }
            if let best = sets.first ?? singles.first { candidates.append(best) }
        }
        for tag in matches(#"<a\b[^>]*>"#, in: html) {
            if let href = attributes(of: tag)["href"], isImagePath(href) { candidates.append(href) }
        }

        var seen = Set<String>()
        return candidates.compactMap { raw -> URL? in
            let value = decodeEntities(raw).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !value.isEmpty, !value.hasPrefix("data:"), !value.hasPrefix("javascript:"),
                  let url = URL(string: value, relativeTo: base)?.absoluteURL,
                  ["http", "https"].contains(url.scheme?.lowercased() ?? ""),
                  !looksLikeDecoration(url),
                  seen.insert(url.absoluteString).inserted
            else { return nil }
            return url
        }
    }

    /// Photos in a Tumblr read-API reply (`var tumblr_api_read = {...};`), largest size of each.
    static func tumblrImageURLs(in text: String) -> [URL] {
        guard let start = text.firstIndex(of: "{"), let end = text.lastIndex(of: "}"), start < end,
              let data = String(text[start...end]).data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let posts = object["posts"] as? [[String: Any]]
        else { return [] }
        func best(_ item: [String: Any]) -> String? {
            for size in ["1280", "500", "400", "250"] { if let url = item["photo-url-\(size)"] as? String { return url } }
            return nil
        }
        var urls: [String] = []
        for post in posts {
            if let photos = post["photos"] as? [[String: Any]], !photos.isEmpty {
                urls += photos.compactMap(best)
            } else if let url = best(post) {
                urls.append(url)
            }
        }
        var seen = Set<String>()
        return urls.compactMap { URL(string: $0) }.filter { seen.insert($0.absoluteString).inserted }
    }

    static func largest(inSrcset set: String) -> String? {
        var best: (url: String, size: Double)?
        for part in set.components(separatedBy: ",") {
            let pieces = part.trimmingCharacters(in: .whitespaces).split(separator: " ", omittingEmptySubsequences: true)
            guard let url = pieces.first.map(String.init), !url.isEmpty else { continue }
            var size = 1.0
            if pieces.count > 1 {
                let descriptor = pieces[1].lowercased()
                size = Double(descriptor.dropLast()) ?? 1
                if descriptor.hasSuffix("x") { size *= 1000 } // 2x beats 1x; widths are compared as is
            }
            if best == nil || size > best!.size { best = (url, size) }
        }
        return best?.url
    }

    private static func isImagePath(_ value: String) -> Bool {
        let path = (URL(string: value)?.path() ?? value).lowercased()
        return [".jpg", ".jpeg", ".png", ".webp", ".avif", ".heic", ".gif"].contains { path.hasSuffix($0) }
    }

    private static func looksLikeDecoration(_ url: URL) -> Bool {
        let path = url.path().lowercased()
        if [".svg", ".ico"].contains(where: { path.hasSuffix($0) }) { return true }
        let name = url.lastPathComponent.lowercased()
        return ["favicon", "sprite", "spacer", "pixel.gif", "blank.gif", "apple-touch-icon", "logo"].contains { name.contains($0) }
    }

    // MARK: Tiny HTML helpers

    private static func matches(_ pattern: String, in text: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive, .dotMatchesLineSeparators]) else { return [] }
        let range = NSRange(text.startIndex..., in: text)
        return regex.matches(in: text, range: range).compactMap { Range($0.range, in: text).map { String(text[$0]) } }
    }

    private static func firstMatch(_ pattern: String, in text: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let range = Range(match.range(at: 1), in: text)
        else { return nil }
        return String(text[range])
    }

    /// Attributes of one tag, lower-cased names.
    static func attributes(of tag: String) -> [String: String] {
        guard let regex = try? NSRegularExpression(pattern: #"([a-zA-Z_:][-a-zA-Z0-9_:.]*)\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s"'>]+))"#) else { return [:] }
        var result: [String: String] = [:]
        for match in regex.matches(in: tag, range: NSRange(tag.startIndex..., in: tag)) {
            guard let nameRange = Range(match.range(at: 1), in: tag) else { continue }
            let value = (2...4).lazy.compactMap { Range(match.range(at: $0), in: tag) }.first.map { String(tag[$0]) } ?? ""
            let name = tag[nameRange].lowercased()
            if result[name] == nil { result[name] = value }
        }
        return result
    }

    static func decodeEntities(_ text: String) -> String {
        guard text.contains("&") else { return text }
        return text.replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&#38;", with: "&")
            .replacingOccurrences(of: "&#x2F;", with: "/")
            .replacingOccurrences(of: "&#47;", with: "/")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
    }

    // MARK: Images

    /// A downloaded candidate image.
    struct Downloaded: Sendable {
        var data: Data
        var thumbnail: Data
        var pixelWidth: Int
        var pixelHeight: Int
    }

    /// Downloads one image; nil when it isn't an image or is smaller than `minSide` on its long side.
    static func download(_ url: URL, minSide: Int = 200) async -> Downloaded? {
        var request = URLRequest(url: url, timeoutInterval: 30)
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("image/avif,image/webp,image/*;q=0.9,*/*;q=0.5", forHTTPHeaderField: "Accept")
        request.httpShouldHandleCookies = false
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse).map({ (200..<300).contains($0.statusCode) }) ?? true,
              data.count < 40_000_000
        else { return nil }
        return inspect(data, minSide: minSide)
    }

    /// Size check and a small thumbnail for the picker grid.
    static func inspect(_ data: Data, minSide: Int = 200) -> Downloaded? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil), CGImageSourceGetCount(source) > 0,
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = props[kCGImagePropertyPixelWidth] as? Int, let height = props[kCGImagePropertyPixelHeight] as? Int,
              max(width, height) >= minSide, min(width, height) >= minSide / 3,
              let thumbnail = ImageProcessor.thumbnailJPEG(from: data, maxSide: 320)
        else { return nil }
        return Downloaded(data: data, thumbnail: thumbnail, pixelWidth: width, pixelHeight: height)
    }
}

/// A small robots.txt reader: the rules for our user agent (or `*`), longest match wins, `*` and `$` supported.
enum RobotsRules {
    static func allows(_ url: URL, session: URLSession) async -> Bool {
        guard let scheme = url.scheme, let host = url.host(),
              let robotsURL = URL(string: "\(scheme)://\(host)\(url.port.map { ":\($0)" } ?? "")/robots.txt")
        else { return true }
        var request = URLRequest(url: robotsURL, timeoutInterval: 10)
        request.setValue(WebImageCollector.userAgent, forHTTPHeaderField: "User-Agent")
        request.httpShouldHandleCookies = false
        guard let (data, response) = try? await session.data(for: request),
              let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode)
        else { return true } // no robots.txt (or unreachable): allowed
        var path = url.path(percentEncoded: true)
        if path.isEmpty { path = "/" }
        if let query = url.query(percentEncoded: true) { path += "?" + query }
        return allows(path: path, robots: String(decoding: data, as: UTF8.self), agent: "artisticvoyeur")
    }

    static func allows(path: String, robots: String, agent: String) -> Bool {
        // Groups: one or more User-agent lines followed by rules.
        var groups: [(agents: [String], rules: [(allow: Bool, pattern: String)])] = []
        var lastWasAgent = false
        for rawLine in robots.components(separatedBy: .newlines) {
            let line = rawLine.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? ""
            let parts = line.split(separator: ":", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            guard parts.count == 2 else { continue }
            let key = parts[0].lowercased(), value = parts[1]
            switch key {
            case "user-agent":
                if lastWasAgent, !groups.isEmpty { groups[groups.count - 1].agents.append(value.lowercased()) }
                else { groups.append(([value.lowercased()], [])) }
                lastWasAgent = true
            case "allow", "disallow":
                lastWasAgent = false
                guard !groups.isEmpty else { continue }
                if key == "disallow", value.isEmpty { continue } // "Disallow:" with nothing allows everything
                groups[groups.count - 1].rules.append((key == "allow", value))
            default:
                lastWasAgent = false
            }
        }
        let specific = groups.filter { $0.agents.contains { $0 != "*" && agent.lowercased().contains($0) } }
        let chosen = specific.isEmpty ? groups.filter { $0.agents.contains("*") } : specific
        let rules = chosen.flatMap(\.rules)
        var best: (allow: Bool, length: Int)?
        for rule in rules where matches(path: path, pattern: rule.pattern) {
            let length = rule.pattern.count
            if best == nil || length > best!.length || (length == best!.length && rule.allow) {
                best = (rule.allow, length)
            }
        }
        return best?.allow ?? true
    }

    private static func matches(path: String, pattern: String) -> Bool {
        var pattern = pattern
        let anchored = pattern.hasSuffix("$")
        if anchored { pattern.removeLast() }
        let pieces = pattern.components(separatedBy: "*")
        var index = path.startIndex
        for (i, piece) in pieces.enumerated() {
            if piece.isEmpty { continue }
            if i == 0 {
                guard path.hasPrefix(piece) else { return false }
                index = path.index(path.startIndex, offsetBy: piece.count)
            } else {
                guard let range = path.range(of: piece, range: index..<path.endIndex) else { return false }
                index = range.upperBound
            }
        }
        if anchored, let last = pieces.last, !last.isEmpty {
            return index == path.endIndex || path.hasSuffix(last)
        }
        return true
    }
}
