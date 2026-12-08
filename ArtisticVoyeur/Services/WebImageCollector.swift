import Foundation
import ImageIO

/// Finds the images on web pages the user pastes, for "Make a Style from Images".
///
/// Only the pages given are fetched (no crawling, no following links), each page's robots.txt is
/// respected, and logged-in pages aren't supported: requests carry no cookies.
enum WebImageCollector {
    static let userAgent = "ArtisticVoyeur/1.0 (Macintosh; style reference collector)"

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

    /// What reading one page gave: its images, and (for following links) the gallery's sub-pages and next page.
    struct ReadPage: Sendable {
        var imageURLs: [URL] = []
        var links: [URL] = []
        var next: URL?
        /// Tumblr: how many photo posts the blog has, when it says.
        var total: Int?
        /// Set when the page wasn't read; shown to the user.
        var note: String?
    }

    /// Reads one page (no cookies) and finds its images. `tumblr` reads a Tumblr read-API reply instead of HTML.
    static func read(_ source: URL, tumblr: Bool, session: URLSession) async -> ReadPage {
        do {
            var request = URLRequest(url: source, timeoutInterval: 20)
            request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
            request.setValue("text/html,application/xhtml+xml,application/json;q=0.9,*/*;q=0.5", forHTTPHeaderField: "Accept")
            request.httpShouldHandleCookies = false
            let (data, response) = try await session.data(for: request)
            if let http = response as? HTTPURLResponse {
                switch http.statusCode {
                case 200..<300: break
                case 401, 403: return ReadPage(note: "The page needs a login or blocks apps (\(http.statusCode)). Logged-in sites aren't supported yet.")
                case 404: return ReadPage(note: "The page wasn't found (404).")
                default: return ReadPage(note: "The site answered with an error (\(http.statusCode)).")
                }
            }
            guard data.count < 15_000_000 else { return ReadPage(note: "The page is too large to read.") }
            let text = String(decoding: data, as: UTF8.self)
            if tumblr {
                let (urls, total) = tumblrPhotos(in: text)
                return ReadPage(imageURLs: urls, total: total)
            }
            let base = response.url ?? source
            return ReadPage(imageURLs: imageURLs(inHTML: text, base: base),
                            links: galleryLinks(inHTML: text, base: base),
                            next: nextPage(inHTML: text, base: base))
        } catch is CancellationError {
            return ReadPage()
        } catch {
            if (error as? URLError)?.code == .cancelled { return ReadPage() }
            return ReadPage(note: "Couldn't open the page: \(error.localizedDescription)")
        }
    }

    /// The Tumblr blog (and tag) an address points at, in any of its forms: `name.tumblr.com`,
    /// `tumblr.com/name`, `www.tumblr.com/blog/name`, `tumblr.com/blog/view/name`, posts on those, and
    /// `…/tagged/tag`. Nil for other sites and Tumblr's own pages (explore, search, dashboard…).
    static func tumblrBlog(for page: URL) -> (name: String, tag: String?)? {
        guard let host = page.host()?.lowercased() else { return nil }
        var pieces = page.pathComponents.filter { $0 != "/" }.map { $0.removingPercentEncoding ?? $0 }
        var name: String
        if host == "tumblr.com" || host == "www.tumblr.com" {
            let reserved: Set<String> = ["explore", "tagged", "search", "dashboard", "settings", "login", "register", "about",
                                         "policy", "help", "docs", "apps", "privacy", "inbox", "likes", "following", "new",
                                         "communities", "reblog", "share", "logout", "oauth", "tips", "blog", "premium", "live"]
            if pieces.first?.lowercased() == "dashboard", pieces.count > 2, pieces[1].lowercased() == "blog" { pieces.removeFirst(2) }
            else if pieces.first?.lowercased() == "blog" {
                pieces.removeFirst()
                if pieces.first?.lowercased() == "view" { pieces.removeFirst() }
            }
            guard let first = pieces.first?.lowercased(), !reserved.contains(first) else { return nil }
            name = first
            pieces.removeFirst()
        } else if host.hasSuffix(".tumblr.com"), host.split(separator: ".").count == 3 {
            name = String(host.dropLast(".tumblr.com".count))
        } else {
            return nil
        }
        guard !name.isEmpty, name.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "-" }) else { return nil }
        var tag: String?
        if let index = pieces.firstIndex(where: { $0.lowercased() == "tagged" }), index + 1 < pieces.count {
            tag = pieces[index + 1].replacingOccurrences(of: "-", with: " ")
        }
        return (name, tag)
    }

    /// The Tumblr read API for a blog address (`tumblrBlog`), nil for other sites.
    static func tumblrAPI(for page: URL, start: Int) -> URL? {
        guard let blog = tumblrBlog(for: page),
              var components = URLComponents(string: "https://\(blog.name).tumblr.com/api/read/json")
        else { return nil }
        components.queryItems = [URLQueryItem(name: "num", value: "\(tumblrPageSize)"), URLQueryItem(name: "type", value: "photo"),
                                 URLQueryItem(name: "start", value: "\(start)")]
        if let tag = blog.tag { components.queryItems?.append(URLQueryItem(name: "tagged", value: tag)) }
        return components.url
    }

    static let tumblrPageSize = 50

    // MARK: Following links

    /// Same-site pages a gallery links to through its pictures (a thumbnail wrapped in a link to its own page).
    /// Links straight to image files are images, not pages, and account, cart, legal and feed pages are skipped.
    static func galleryLinks(inHTML html: String, base: URL) -> [URL] {
        var seen = Set<String>()
        var result: [URL] = []
        for (tag, inner) in anchors(in: html) {
            let lowered = inner.lowercased()
            guard lowered.contains("<img") || lowered.contains("<picture") || lowered.contains("background-image"),
                  let href = attributes(of: tag)["href"],
                  let url = sameSitePage(href, base: base),
                  seen.insert(url.absoluteString).inserted
            else { continue }
            result.append(url)
        }
        return result
    }

    /// The gallery's next page: `rel="next"`, or a link that says Next, Older, Nästa, › or ».
    static func nextPage(inHTML html: String, base: URL) -> URL? {
        for tag in matches(#"<link\b[^>]*>"#, in: html) {
            let attributes = attributes(of: tag)
            if attributes["rel"]?.lowercased().split(separator: " ").contains("next") == true,
               let href = attributes["href"], let url = sameSitePage(href, base: base) { return url }
        }
        let words: Set<String> = ["next", "next page", "next »", "next ›", "next →", "older", "older posts", "older entries",
                                  "nästa", "nästa sida", "weiter", "suivant", "siguiente", "›", "»", "→", "next>", ">"]
        for (tag, inner) in anchors(in: html) {
            let attributes = attributes(of: tag)
            guard let href = attributes["href"] else { continue }
            let rel = attributes["rel"]?.lowercased().split(separator: " ") ?? []
            let label = (attributes["aria-label"] ?? "").lowercased()
            let classes = (attributes["class"] ?? "").lowercased()
            let text = decodeEntities(inner.replacingOccurrences(of: #"<[^>]+>"#, with: " ", options: .regularExpression))
                .replacingOccurrences(of: "&raquo;", with: "»").replacingOccurrences(of: "&rsaquo;", with: "›")
                .replacingOccurrences(of: "&rarr;", with: "→").replacingOccurrences(of: "&gt;", with: ">")
                .replacingOccurrences(of: "&nbsp;", with: " ")
                .components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }.joined(separator: " ").lowercased()
            let isNext = rel.contains("next") || words.contains(text) || label == "next" || label == "next page"
                || classes.split(separator: " ").contains { ["next", "pagination-next", "page-next", "nextpostslink", "next-page"].contains($0) }
            if isNext, let url = sameSitePage(href, base: base) { return url }
        }
        return nil
    }

    /// `href` as a page on the same site as `base` (www. ignored), without its #fragment; nil for images,
    /// files, other sites and pages that never hold a gallery's pictures.
    static func sameSitePage(_ href: String, base: URL) -> URL? {
        let value = decodeEntities(href).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty, !value.hasPrefix("#"), !value.lowercased().hasPrefix("javascript:"), !value.lowercased().hasPrefix("mailto:"),
              let resolved = URL(string: value, relativeTo: base)?.absoluteURL,
              var components = URLComponents(url: resolved, resolvingAgainstBaseURL: false),
              ["http", "https"].contains(components.scheme?.lowercased() ?? ""),
              siteName(components.host) == siteName(base.host()), siteName(components.host) != nil
        else { return nil }
        components.fragment = nil
        guard let url = components.url, !isImagePath(url.absoluteString) else { return nil }
        let path = url.path().lowercased()
        let fileTypes = [".pdf", ".zip", ".mp4", ".mov", ".webm", ".mp3", ".xml", ".rss", ".json", ".css", ".js"]
        if fileTypes.contains(where: { path.hasSuffix($0) }) { return nil }
        let skipped = ["login", "log-in", "signin", "sign-in", "signup", "sign-up", "register", "account", "cart", "checkout",
                       "privacy", "terms", "cookie", "contact", "feed", "rss", "wp-admin", "wp-login.php", "share", "logout"]
        let pieces = path.split(separator: "/").map(String.init)
        if pieces.contains(where: { skipped.contains($0) }) { return nil }
        return url
    }

    private static func siteName(_ host: String?) -> String? {
        guard var host = host?.lowercased(), !host.isEmpty else { return nil }
        if host.hasPrefix("www.") { host.removeFirst(4) }
        return host
    }

    /// Every `<a …>…</a>`: the opening tag and what's inside.
    private static func anchors(in html: String) -> [(tag: String, inner: String)] {
        guard let regex = try? NSRegularExpression(pattern: #"(<a\b[^>]*>)(.*?)</a\s*>"#, options: [.caseInsensitive, .dotMatchesLineSeparators]) else { return [] }
        return regex.matches(in: html, range: NSRange(html.startIndex..., in: html)).compactMap { match in
            guard let tag = Range(match.range(at: 1), in: html), let inner = Range(match.range(at: 2), in: html) else { return nil }
            return (String(html[tag]), String(html[inner]))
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

    /// Photos in a Tumblr read-API reply (`var tumblr_api_read = {...};`), largest size of each, and how many
    /// photo posts the blog has (`posts-total`) when it says.
    static func tumblrPhotos(in text: String) -> (urls: [URL], total: Int?) {
        guard let start = text.firstIndex(of: "{"), let end = text.lastIndex(of: "}"), start < end,
              let data = String(text[start...end]).data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let posts = object["posts"] as? [[String: Any]]
        else { return ([], nil) }
        let total = (object["posts-total"] as? Int) ?? (object["posts-total"] as? String).flatMap { Int($0) }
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
        return (urls.compactMap { URL(string: $0) }.filter { seen.insert($0.absoluteString).inserted }, total)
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

    static func isImagePath(_ value: String) -> Bool {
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
        /// Where the image was saved (then `data` is left empty), when a folder was given.
        var file: URL?
    }

    /// The longest side kept of a downloaded image: what's sent to the AI anyway.
    static let keptSide = 1024

    /// Downloads one image, shrunk to `keptSide` and, with a folder, saved there instead of kept in memory;
    /// nil when it isn't an image or is smaller than `minSide` on its long side.
    static func download(_ url: URL, minSide: Int = 200, saveIn folder: URL?) async -> Downloaded? {
        guard var downloaded = await download(url, minSide: minSide) else { return nil }
        if max(downloaded.pixelWidth, downloaded.pixelHeight) > keptSide,
           let smaller = ImageProcessor.encoded(downloaded.data, maxSide: keptSide) {
            downloaded.data = smaller.data
        }
        if let folder {
            let file = folder.appending(path: "\(UUID().uuidString).img")
            if (try? downloaded.data.write(to: file)) != nil {
                downloaded.file = file
                downloaded.data = Data()
            }
        }
        return downloaded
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
        allows(url, robots: await text(for: url, session: session))
    }

    /// The site's robots.txt, "" when there is none (or it can't be reached): then everything is allowed.
    static func text(for url: URL, session: URLSession) async -> String {
        guard let robotsURL = robotsURL(for: url) else { return "" }
        var request = URLRequest(url: robotsURL, timeoutInterval: 10)
        request.setValue(WebImageCollector.userAgent, forHTTPHeaderField: "User-Agent")
        request.httpShouldHandleCookies = false
        guard let (data, response) = try? await session.data(for: request),
              let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode)
        else { return "" }
        return String(decoding: data, as: UTF8.self)
    }

    static func robotsURL(for url: URL) -> URL? {
        guard let scheme = url.scheme, let host = url.host() else { return nil }
        return URL(string: "\(scheme)://\(host)\(url.port.map { ":\($0)" } ?? "")/robots.txt")
    }

    static func allows(_ url: URL, robots: String) -> Bool {
        guard !robots.isEmpty else { return true }
        var path = url.path(percentEncoded: true)
        if path.isEmpty { path = "/" }
        if let query = url.query(percentEncoded: true) { path += "?" + query }
        return allows(path: path, robots: robots, agent: "artisticvoyeur")
    }

    /// The site's Crawl-delay for us (or `*`) in seconds, capped at 10.
    static func crawlDelay(robots: String, agent: String = "artisticvoyeur") -> Double? {
        var current: [String] = []
        var lastWasAgent = false
        var specific: Double?, general: Double?
        for rawLine in robots.components(separatedBy: .newlines) {
            let line = rawLine.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? ""
            let parts = line.split(separator: ":", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            guard parts.count == 2 else { continue }
            let key = parts[0].lowercased()
            if key == "user-agent" {
                current = lastWasAgent ? current + [parts[1].lowercased()] : [parts[1].lowercased()]
                lastWasAgent = true
                continue
            }
            lastWasAgent = false
            guard key == "crawl-delay", let seconds = Double(parts[1]), seconds > 0 else { continue }
            if current.contains(where: { $0 != "*" && agent.contains($0) }) { specific = seconds }
            else if current.contains("*") { general = seconds }
        }
        return (specific ?? general).map { min($0, 10) }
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

/// Walks the pages of one pasted address for "Make a Style from Images", one page per `next()`:
/// - Tumblr blogs: the public read API, 50 photo posts at a time, through the whole archive.
/// - Other sites: the page itself and, with `followLinks`, the pages its pictures link to (one step deep, same
///   site only) and its next pages, which are walked the same way.
/// Every page's robots.txt is checked, there's a short pause between requests and no cookies are sent.
/// The caller decides when to stop (enough images, or Stop).
@MainActor
final class PageWalker {
    struct Step {
        var page: URL
        /// 0 for the pasted page and its next pages, 1 for pages its pictures link to.
        var depth: Int
        var imageURLs: [URL]
        var note: String?
    }

    let start: URL
    let followLinks: Bool
    /// Between two requests to a site.
    static let pause: Duration = .milliseconds(600)
    /// A safety stop for endless galleries.
    static let maxRequests = 2_000

    private let session = URLSession(configuration: .ephemeral)
    private var queue: [(url: URL, depth: Int)]
    private var visitedPages: Set<String> = []
    private var visitedLinked: Set<String> = []
    private var robots: [String: String] = [:]
    /// The pause before the next request: `pause`, or the site's Crawl-delay when longer.
    private var delay = PageWalker.pause
    private var tumblrOffset: Int?
    private var tumblrDone = false
    private(set) var requests = 0

    static let robotsNote = "The site's robots.txt asks apps like this not to read that page, so it was skipped. Save the images yourself and drop them here instead."
    static let noImagesNote = "No images were found in the page's HTML. Some galleries build their images with scripts; the Chrome extension can send those instead."

    init(start: URL, followLinks: Bool) {
        self.start = start
        self.followLinks = followLinks
        queue = [(start, 0)]
        if WebImageCollector.tumblrAPI(for: start, start: 0) != nil { tumblrOffset = 0 }
    }

    deinit { session.invalidateAndCancel() }

    /// The next page read, or nil when there are no more.
    func next() async -> Step? {
        if let offset = tumblrOffset { return await nextTumblr(from: offset) }
        while !queue.isEmpty, requests < Self.maxRequests, !Task.isCancelled {
            let (url, depth) = queue.removeFirst()
            let key = url.absoluteString
            if depth == 0 {
                guard visitedPages.insert(key).inserted else { continue }
            } else {
                guard !visitedPages.contains(key), visitedLinked.insert(key).inserted else { continue }
            }
            guard await allowed(url) else { return Step(page: url, depth: depth, imageURLs: [], note: Self.robotsNote) }
            await pauseIfNeeded()
            guard !Task.isCancelled else { return nil }
            let read = await WebImageCollector.read(url, tumblr: false, session: session)
            requests += 1
            if followLinks, depth == 0 {
                // This page's picture pages first, then its next page.
                let linked = read.links.filter { !visitedLinked.contains($0.absoluteString) && !visitedPages.contains($0.absoluteString) }
                queue = linked.map { ($0, 1) } + queue
                if let next = read.next, !visitedPages.contains(next.absoluteString) { queue.append((next, 0)) }
            }
            let note = read.note ?? (read.imageURLs.isEmpty && url == start ? Self.noImagesNote : nil)
            return Step(page: url, depth: depth, imageURLs: read.imageURLs, note: note)
        }
        return nil
    }

    private func nextTumblr(from offset: Int) async -> Step? {
        guard !tumblrDone, !Task.isCancelled, requests < Self.maxRequests,
              let api = WebImageCollector.tumblrAPI(for: start, start: offset)
        else { return nil }
        guard await allowed(api) else {
            tumblrDone = true
            return Step(page: start, depth: 0, imageURLs: [], note: Self.robotsNote)
        }
        await pauseIfNeeded()
        guard !Task.isCancelled else { return nil }
        let read = await WebImageCollector.read(api, tumblr: true, session: session)
        requests += 1
        let nextOffset = offset + WebImageCollector.tumblrPageSize
        // With a tag, posts-total counts the whole blog, so only an empty page ends the walk.
        let total = WebImageCollector.tumblrBlog(for: start)?.tag == nil ? read.total : nil
        if read.note != nil || read.imageURLs.isEmpty || (total.map { nextOffset >= $0 } ?? false) {
            tumblrDone = true
        } else {
            tumblrOffset = nextOffset
        }
        let note = read.note ?? (offset == 0 && read.imageURLs.isEmpty ? "No photo posts were found on this blog." : nil)
        return Step(page: start, depth: 0, imageURLs: read.imageURLs, note: note)
    }

    private func allowed(_ url: URL) async -> Bool {
        guard let robotsURL = RobotsRules.robotsURL(for: url) else { return true }
        let key = robotsURL.absoluteString
        if robots[key] == nil {
            robots[key] = await RobotsRules.text(for: url, session: session)
        }
        let text = robots[key] ?? ""
        delay = max(Self.pause, RobotsRules.crawlDelay(robots: text).map { Duration.milliseconds(Int($0 * 1000)) } ?? .zero)
        return RobotsRules.allows(url, robots: text)
    }

    private func pauseIfNeeded() async {
        guard requests > 0 else { return }
        try? await Task.sleep(for: delay)
    }
}
