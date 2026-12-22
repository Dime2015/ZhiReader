import Foundation

// MARK: - Block model

/// Inline formatting of one run of text.
struct ReaderTextStyle: Equatable, Hashable {
    var bold = false
    var italic = false
    var code = false
    var strike = false
    var highlight = false
    var link: URL?
}

enum ReaderInline: Equatable {
    case text(String, ReaderTextStyle)
    case lineBreak
    /// Inline LaTeX (Zhihu serves it as an image whose `alt` holds the source).
    case equation(String)
}

struct ReaderImage: Equatable, Hashable {
    var url: URL
    var width: Double?
    var height: Double?
    var caption: String?
    /// A GIF (or other animated picture) that plays inline.
    var isAnimated = false

    var aspectRatio: Double? {
        guard let width, let height, width > 0, height > 0 else { return nil }
        return width / height
    }

    /// Wide pictures are shown edge-to-edge.
    var isLandscape: Bool {
        guard let width, let height else { return false }
        return width >= height * 1.2 && width >= 400
    }
}

indirect enum ReaderBlock: Equatable {
    case paragraph([ReaderInline])
    case heading(level: Int, [ReaderInline])
    case quote([ReaderBlock])
    case listItem(ordered: Bool, number: Int, depth: Int, [ReaderInline])
    case image(ReaderImage)
    case code(String)
    case rule
    case equation(tex: String)
    case linkCard(title: String, url: URL, imageURL: URL? = nil)
    /// An embedded Zhihu video (`a.video-box`): played inline from its lens id.
    case video(id: String, title: String, poster: URL?)
}

extension ReaderInline {
    var plainText: String {
        switch self {
        case .text(let text, _): text
        case .lineBreak: "\n"
        case .equation(let tex): tex
        }
    }
}

extension ReaderBlock {
    /// Text content, used for reading-time estimates.
    var plainText: String {
        switch self {
        case .paragraph(let runs), .heading(_, let runs), .listItem(_, _, _, let runs):
            runs.map(\.plainText).joined()
        case .quote(let blocks):
            blocks.map(\.plainText).joined(separator: "\n")
        case .code(let text): text
        case .equation(let tex): tex
        case .linkCard(let title, _, _): title
        case .video(_, let title, _): title
        case .image, .rule: ""
        }
    }

    /// Every image in the block, depth first.
    var images: [ReaderImage] {
        switch self {
        case .image(let image): [image]
        case .quote(let blocks): blocks.flatMap(\.images)
        default: []
        }
    }
}

extension Array where Element == ReaderBlock {
    var readerImages: [ReaderImage] { flatMap(\.images) }

    /// Estimated minutes at roughly 500 characters per minute (at least 1).
    var readingMinutes: Int {
        let count = reduce(0) { total, block in
            if case .code = block { return total }
            return total + block.plainText.filter { !$0.isWhitespace }.count
        }
        return Swift.max(1, Int((Double(count) / 500).rounded(.up)))
    }
}

// MARK: - Tokenizer

enum ReaderHTMLToken: Equatable {
    case text(String)
    case start(String, [String: String], selfClosing: Bool)
    case end(String)
}

enum ReaderHTMLTokenizer {
    private static let voidTags: Set<String> = [
        "br", "hr", "img", "input", "meta", "link", "source", "wbr", "col", "area", "embed", "param", "track", "base",
    ]
    private static let rawTextTags: Set<String> = ["script", "style"]

    static func tokenize(_ html: String) -> [ReaderHTMLToken] {
        let s = Array(html.unicodeScalars)
        let n = s.count
        var tokens: [ReaderHTMLToken] = []
        var text = String.UnicodeScalarView()
        var i = 0

        func flushText() {
            guard !text.isEmpty else { return }
            tokens.append(.text(ReaderHTMLParser.decodeEntities(String(text))))
            text = String.UnicodeScalarView()
        }
        func isLetter(_ c: Unicode.Scalar) -> Bool { (c >= "a" && c <= "z") || (c >= "A" && c <= "Z") }
        func isSpace(_ c: Unicode.Scalar) -> Bool { c == " " || c == "\n" || c == "\t" || c == "\r" || c == "\u{0C}" }
        func matches(_ literal: String, at index: Int) -> Bool {
            var j = index
            for u in literal.unicodeScalars {
                guard j < n, s[j] == u else { return false }
                j += 1
            }
            return true
        }
        /// Case-insensitive check that `name` starts at `index`.
        func closes(_ name: String, at index: Int) -> Bool {
            var j = index
            for u in name.unicodeScalars {
                guard j < n else { return false }
                let c = s[j]
                let lower = (c >= "A" && c <= "Z") ? Unicode.Scalar(c.value + 32)! : c
                guard lower == u else { return false }
                j += 1
            }
            return true
        }
        /// Index just past the next `>` at or after `index` (or `n`).
        func skipPastGreaterThan(from index: Int) -> Int {
            var j = index
            while j < n, s[j] != ">" { j += 1 }
            return Swift.min(j + 1, n)
        }

        while i < n {
            let c = s[i]
            guard c == "<" else {
                text.append(c)
                i += 1
                continue
            }
            let next: Unicode.Scalar? = i + 1 < n ? s[i + 1] : nil
            if matches("<!--", at: i) {
                flushText()
                var j = i + 4
                while j < n, !matches("-->", at: j) { j += 1 }
                i = Swift.min(j + 3, n)
            } else if next == "!" || next == "?" {
                flushText()
                i = skipPastGreaterThan(from: i)
            } else if next == "/", i + 2 < n, isLetter(s[i + 2]) {
                flushText()
                var j = i + 2
                var name = String.UnicodeScalarView()
                while j < n, !isSpace(s[j]), s[j] != ">", s[j] != "/" {
                    name.append(s[j])
                    j += 1
                }
                tokens.append(.end(String(name).lowercased()))
                i = skipPastGreaterThan(from: j)
            } else if let next, isLetter(next) {
                flushText()
                var j = i + 1
                var nameView = String.UnicodeScalarView()
                while j < n, !isSpace(s[j]), s[j] != ">", s[j] != "/" {
                    nameView.append(s[j])
                    j += 1
                }
                let name = String(nameView).lowercased()
                var attrs: [String: String] = [:]
                var selfClosing = false
                // Attributes.
                attributeLoop: while j < n {
                    while j < n, isSpace(s[j]) { j += 1 }
                    guard j < n else { break }
                    if s[j] == ">" { j += 1; break }
                    if s[j] == "/" {
                        if j + 1 < n, s[j + 1] == ">" { selfClosing = true; j += 2; break attributeLoop }
                        j += 1
                        continue
                    }
                    var key = String.UnicodeScalarView()
                    while j < n, !isSpace(s[j]), s[j] != "=", s[j] != ">", s[j] != "/" {
                        key.append(s[j])
                        j += 1
                    }
                    if key.isEmpty { j += 1; continue }
                    while j < n, isSpace(s[j]) { j += 1 }
                    var value = String.UnicodeScalarView()
                    if j < n, s[j] == "=" {
                        j += 1
                        while j < n, isSpace(s[j]) { j += 1 }
                        if j < n, s[j] == "\"" || s[j] == "'" {
                            let quote = s[j]
                            j += 1
                            while j < n, s[j] != quote { value.append(s[j]); j += 1 }
                            j += 1
                        } else {
                            while j < n, !isSpace(s[j]), s[j] != ">" { value.append(s[j]); j += 1 }
                        }
                    }
                    attrs[String(key).lowercased()] = ReaderHTMLParser.decodeEntities(String(value))
                }
                if voidTags.contains(name) { selfClosing = true }
                tokens.append(.start(name, attrs, selfClosing: selfClosing))
                i = j
                if rawTextTags.contains(name), !selfClosing {
                    // Skip everything up to the matching close tag.
                    var k = i
                    while k < n {
                        if s[k] == "<", k + 1 < n, s[k + 1] == "/", closes(name, at: k + 2) { break }
                        k += 1
                    }
                    i = k
                }
            } else {
                text.append(c)
                i += 1
            }

        }
        flushText()
        return tokens
    }
}

// MARK: - Parser

enum ReaderHTMLParser {
    static func parse(_ html: String) -> [ReaderBlock] {
        var builder = Builder()
        for token in ReaderHTMLTokenizer.tokenize(html) { builder.consume(token) }
        return builder.finish()
    }

    // MARK: URLs

    /// Absolute https URL from a scraped string; unwraps `link.zhihu.com/?target=`.
    static func normalizedURL(_ raw: String?) -> URL? {
        guard var string = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !string.isEmpty else { return nil }
        if string.hasPrefix("//") { string = "https:" + string }
        if string.hasPrefix("/") { string = "https://www.zhihu.com" + string }
        let url = URL(string: string)
            ?? string.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed.union(CharacterSet(charactersIn: "#%"))).flatMap(URL.init(string:))
        guard let url else { return nil }
        if url.host == "link.zhihu.com",
           let target = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "target" })?.value {
            // The redirect's target is someone's link: only a web address is followed.
            guard let inner = URL(string: target), isWebURL(inner) else { return nil }
            return inner
        }
        return url
    }

    /// The URL an in-text `href` should open, or nil when it should not be a link: only http(s) (after
    /// unwrapping `link.zhihu.com/?target=`). `/path` and other relative hrefs resolve against
    /// www.zhihu.com; a bare `#fragment` (footnote anchors) and other schemes (`tel:`, `sms:`, app
    /// schemes, `javascript:`) are dropped so they don't render as dead links.
    static func linkURL(_ raw: String?) -> URL? {
        guard let string = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !string.isEmpty,
              !string.hasPrefix("#") else { return nil }
        var candidate = string
        let hasScheme = candidate.range(of: #"^[A-Za-z][A-Za-z0-9+.-]*:"#, options: .regularExpression) != nil
        if !hasScheme, !candidate.hasPrefix("/") {
            // "question/1", "./x", "?q": relative to the Zhihu site root.
            if let base = URL(string: "https://www.zhihu.com/"), let resolved = URL(string: candidate, relativeTo: base) {
                candidate = resolved.absoluteString
            } else {
                return nil
            }
        }
        guard let url = normalizedURL(candidate), isWebURL(url), url.host?.isEmpty == false else { return nil }
        return url
    }

    /// Profile URL for a Zhihu `@mention` element (`data-hash`, `data-hovercard="p$b${hash}"`, or
    /// `zhihu://people/{token}`), used when the tag has no web `href`.
    static func mentionURL(from attrs: [String: String]) -> URL? {
        if let hash = attrs["data-hash"]?.trimmingCharacters(in: .whitespacesAndNewlines), !hash.isEmpty {
            let encoded = hash.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? hash
            return URL(string: "https://www.zhihu.com/people/\(encoded)")
        }
        if let hovercard = attrs["data-hovercard"]?.trimmingCharacters(in: .whitespacesAndNewlines),
           hovercard.hasPrefix("p$") {
            let pieces = hovercard.split(separator: "$", maxSplits: 2).map(String.init)
            if pieces.count == 3, !pieces[2].isEmpty {
                let encoded = pieces[2].addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? pieces[2]
                return URL(string: "https://www.zhihu.com/people/\(encoded)")
            }
        }
        if let rawHref = attrs["href"]?.trimmingCharacters(in: .whitespacesAndNewlines),
           let url = URL(string: rawHref), url.scheme?.lowercased() == "zhihu",
           let host = url.host?.lowercased(), host == "people" || host == "person" || host == "org" {
            let parts = url.path.split(separator: "/").map(String.init)
            if let target = parts.first, !target.isEmpty {
                let encoded = target.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? target
                let segment = host == "org" ? "org" : "people"
                return URL(string: "https://www.zhihu.com/\(segment)/\(encoded)")
            }
        }
        return nil
    }

    /// Resolves the target URL of an `<a>` tag: web `href` first, falling back to `@mention` metadata.
    static func anchorURL(from attrs: [String: String]) -> URL? {
        linkURL(attrs["href"]) ?? mentionURL(from: attrs)
    }

    static func isWebURL(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased() else { return false }
        return scheme == "http" || scheme == "https"
    }

    /// Identity of a picture regardless of the size variant Zhihu serves (`v2-abc_720w.jpg`, `v2-abc_r.jpg`
    /// and `v2-abc.jpg` are the same picture).
    static func imageIdentity(_ url: URL) -> String {
        let name = url.deletingPathExtension().lastPathComponent
        // Zhihu serves one picture from several hosts (pic1…pic4, picx) too.
        guard name.hasPrefix("v2-") else { return url.absoluteString }
        if let underscore = name.lastIndex(of: "_") { return String(name[..<underscore]) }
        return name
    }

    /// Best picture URL: `data-original` > `data-actualsrc` > `src` (never `data:` URIs).
    static func imageURL(from attrs: [String: String]) -> URL? {
        for key in ["data-original", "data-actualsrc", "data-src", "src"] {
            guard let value = attrs[key]?.trimmingCharacters(in: .whitespaces), !value.isEmpty,
                  !value.hasPrefix("data:") else { continue }
            if let url = normalizedURL(value) { return url }
        }
        return nil
    }

    /// The animated variant of a picture, if the markup has one. Zhihu often puts a static `_r.jpg`
    /// in `data-original` and the real `.gif` in `src` / `data-actualsrc`, with the still frame in
    /// `data-thumbnail`.
    static func animatedImageURL(from attrs: [String: String]) -> URL? {
        for key in ["data-original", "data-actualsrc", "data-src", "src", "data-thumbnail"] {
            guard let value = attrs[key]?.trimmingCharacters(in: .whitespaces), !value.isEmpty,
                  !value.hasPrefix("data:"), let url = normalizedURL(value),
                  url.pathExtension.lowercased() == "gif" else { continue }
            return url
        }
        return nil
    }

    /// Caption text without web addresses (Zhihu appends a video's or link's URL to its caption text).
    static func withoutLinks(_ text: String) -> String {
        text.replacingOccurrences(of: #"https?://[^\s]+"#, with: " ", options: .regularExpression)
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// The lens id of a `video-box`: `data-lens-id`, else the number in `…/video/{id}` (also inside a
    /// `link.zhihu.com/?target=` wrapper).
    static func videoID(_ attrs: [String: String]) -> String? {
        if let id = attrs["data-lens-id"], !id.isEmpty, id.allSatisfy(\.isNumber) { return id }
        let href = (attrs["href"] ?? "").removingPercentEncoding ?? attrs["href"] ?? ""
        guard let range = href.range(of: #"/video/(\d+)"#, options: .regularExpression) else { return nil }
        return String(href[range].dropFirst("/video/".count))
    }

    static func latex(from attrs: [String: String]) -> String? {
        if let alt = attrs["alt"]?.trimmingCharacters(in: .whitespacesAndNewlines), !alt.isEmpty, alt != "latex" { return alt }
        if let src = attrs["src"] ?? attrs["data-original"],
           let url = normalizedURL(src),
           let tex = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "tex" })?.value,
           !tex.isEmpty {
            return tex
        }
        return nil
    }

    // MARK: Entities

    private static let namedEntities: [String: String] = [
        "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": "\u{00A0}",
        "ldquo": "\u{201C}", "rdquo": "\u{201D}", "lsquo": "\u{2018}", "rsquo": "\u{2019}",
        "hellip": "\u{2026}", "mdash": "\u{2014}", "ndash": "\u{2013}", "middot": "\u{00B7}",
        "bull": "\u{2022}", "copy": "\u{00A9}", "reg": "\u{00AE}", "trade": "\u{2122}",
        "times": "\u{00D7}", "divide": "\u{00F7}", "deg": "\u{00B0}", "plusmn": "\u{00B1}",
        "laquo": "\u{00AB}", "raquo": "\u{00BB}", "yen": "\u{00A5}", "euro": "\u{20AC}",
        "pound": "\u{00A3}", "cent": "\u{00A2}", "sect": "\u{00A7}", "para": "\u{00B6}",
        "larr": "\u{2190}", "rarr": "\u{2192}", "uarr": "\u{2191}", "darr": "\u{2193}",
        "hearts": "\u{2665}", "le": "\u{2264}", "ge": "\u{2265}", "ne": "\u{2260}",
        "infin": "\u{221E}", "sum": "\u{2211}", "minus": "\u{2212}", "ensp": "\u{2002}", "emsp": "\u{2003}",
        "thinsp": "\u{2009}", "zwj": "\u{200D}", "zwnj": "\u{200C}", "shy": "",
    ]

    /// Decodes named and numeric (`&#8220;`, `&#x4E2D;`) entities; unknown ones are left untouched.
    static func decodeEntities(_ string: String) -> String {
        guard string.contains("&") else { return string }
        var result = String.UnicodeScalarView()
        let scalars = Array(string.unicodeScalars)
        var i = 0
        while i < scalars.count {
            let c = scalars[i]
            if c == "&" {
                var j = i + 1
                var body = String.UnicodeScalarView()
                while j < scalars.count, j - i <= 10, scalars[j] != ";", scalars[j] != "&", scalars[j] != " " {
                    body.append(scalars[j])
                    j += 1
                }
                if j < scalars.count, scalars[j] == ";", let decoded = decodeEntityBody(String(body)) {
                    result.append(contentsOf: decoded.unicodeScalars)
                    i = j + 1
                    continue
                }
            }
            result.append(c)
            i += 1
        }
        return String(result)
    }

    private static func decodeEntityBody(_ body: String) -> String? {
        if body.hasPrefix("#") {
            let digits = body.dropFirst()
            let value: UInt32?
            if digits.first == "x" || digits.first == "X" {
                value = UInt32(digits.dropFirst(), radix: 16)
            } else {
                value = UInt32(digits)
            }
            guard let value, let scalar = Unicode.Scalar(value) else { return nil }
            return String(Character(scalar))
        }
        return namedEntities[body]
    }

    // MARK: Builder

    private struct Builder {
        enum InlineKind { case bold, italic, code, strike, mark, link(URL?), none }

        struct Item {
            var ordered: Bool
            var number: Int
            var depth: Int
        }

        // Output, one level per open blockquote.
        var levels: [[ReaderBlock]] = [[]]
        var inlines: [ReaderInline] = []

        // Inline style stack.
        var styleStack: [(name: String, kind: InlineKind)] = []
        var style = ReaderTextStyle()

        // Lists.
        var lists: [(ordered: Bool, counter: Int)] = []
        var pendingItem: Item?
        /// Level in `lists` of the list pushed for an `<li>` outside any list; popped when that item ends.
        var orphanListDepth: Int?

        // Tables: one paragraph per table, one line per row, cells joined by " | ".
        var tableDepth = 0
        var inCell = false
        var cellIndex = 0

        // Headings.
        var headingLevel: Int?

        // <pre>
        var inPre = false
        var preText = ""

        // <figure>
        var inFigure = false
        /// Distinct pictures of the figure, in order (the same picture twice is kept once).
        var figureImages: [ReaderImage] = []
        var inCaption = false
        var captionText = ""

        // Link cards.
        var inCard = false
        var cardURL: URL?
        var cardTitle: String?
        var cardText = ""
        var cardFallbackTitle = "链接"
        /// Set while inside an `a.video-box`, whose `<img>` is the poster.
        var cardVideoID: String?
        var cardPoster: URL?

        // Ignored subtrees (noscript, ads).
        var ignoreName: String?
        var ignoreDepth = 0

        /// Block-level elements opened inside an ignored subtree, a link card or a `<pre>`. A block-level
        /// close tag with none open means that element was never closed: it ends there instead of
        /// swallowing the rest of the document.
        var nestedBlockDepth = 0

        static let blockTags: Set<String> = [
            "p", "div", "section", "article", "main", "header", "footer", "aside", "nav", "details", "summary",
            "table", "thead", "tbody", "tfoot", "tr", "td", "th", "dl", "dt", "dd", "center", "blockquote",
            "ul", "ol", "li", "figure", "figcaption", "pre", "h1", "h2", "h3", "h4", "h5", "h6",
        ]

        // MARK: Consume

        mutating func consume(_ token: ReaderHTMLToken) {
            if let ignoreName {
                switch token {
                case .start(let name, _, let selfClosing) where name == ignoreName && !selfClosing:
                    ignoreDepth += 1
                case .start(let name, _, let selfClosing) where Self.blockTags.contains(name) && !selfClosing:
                    nestedBlockDepth += 1
                case .end(let name) where name == ignoreName:
                    ignoreDepth -= 1
                    if ignoreDepth == 0 { self.ignoreName = nil }
                case .end(let name) where Self.blockTags.contains(name):
                    if nestedBlockDepth > 0 {
                        nestedBlockDepth -= 1
                    } else {
                        // Unclosed `<iframe>` / `<button>` / `<svg>` …: it ends with the block around it.
                        self.ignoreName = nil
                        end(name)
                    }
                default: break
                }
                return
            }
            switch token {
            case .text(let text): appendText(text)
            case .start(let name, let attrs, let selfClosing): start(name, attrs, selfClosing: selfClosing)
            case .end(let name): end(name)
            }
        }

        mutating func ignore(_ name: String) {
            ignoreName = name
            ignoreDepth = 1
            nestedBlockDepth = 0
        }

        /// Ends a list pushed for an orphan `<li>` once its item is over.
        mutating func endOrphanList() {
            guard let depth = orphanListDepth else { return }
            // A real list nested in the orphan item is still open: that one ends first.
            if lists.count - 1 > depth { return }
            orphanListDepth = nil
            if lists.count - 1 == depth { lists.removeLast() }
        }

        // MARK: Start tags

        mutating func start(_ name: String, _ attrs: [String: String], selfClosing: Bool) {
            if inCard {
                // Links don't nest: a new `<a>` means the card's own was never closed.
                if name == "a" {
                    finishCard()
                    start(name, attrs, selfClosing: selfClosing)
                    return
                }
                if Self.blockTags.contains(name), !selfClosing { nestedBlockDepth += 1 }
                if name == "br" { cardText += " " }
                if name == "img", cardPoster == nil { cardPoster = ReaderHTMLParser.imageURL(from: attrs) }
                return
            }
            if inPre {
                if Self.blockTags.contains(name), !selfClosing { nestedBlockDepth += 1 }
                if name == "br" { preText += "\n" }
                else if ["p", "div"].contains(name), !preText.isEmpty, !preText.hasSuffix("\n") { preText += "\n" }
                return
            }
            switch name {
            case "noscript":
                ignore("noscript")
            case "head", "title", "template", "svg", "iframe", "button", "textarea", "select":
                if !selfClosing { ignore(name) }
            case "br":
                if inCaption { captionText += " " } else if !inFigure { inlines.append(.lineBreak) }
            case "hr":
                flush()
                endOrphanList()
                append(.rule)
            case "p", "div", "section", "article", "main", "header", "footer", "aside", "nav", "details", "summary",
                 "dl", "dt", "dd", "center":
                if tableDepth > 0 {
                    // Paragraphs inside a cell stay on the row's line.
                    if inCell {
                        if !inlines.isEmpty { appendText(" ") }
                        return
                    }
                    // Block content outside any cell: the table was never closed.
                    tableDepth = 0
                }
                flush()
                if pendingItem == nil { endOrphanList() }
            case "table":
                if tableDepth == 0 {
                    flush()
                    if pendingItem == nil { endOrphanList() }
                }
                tableDepth += 1
                inCell = false
            case "thead", "tbody", "tfoot":
                if tableDepth == 0 { flush() }
            case "tr":
                if tableDepth > 0 {
                    inCell = false
                    cellIndex = 0
                    if !inlines.isEmpty { inlines.append(.lineBreak) }
                } else {
                    flush()
                }
            case "h1", "h2", "h3", "h4", "h5", "h6":
                flush()
                if pendingItem == nil { endOrphanList() }
                headingLevel = Swift.min(4, Int(String(name.dropFirst())) ?? 2)
            case "blockquote":
                flush()
                if pendingItem == nil { endOrphanList() }
                levels.append([])
            case "ul", "ol":
                flush()
                pendingItem = nil
                lists.append((name == "ol", (Int(attrs["start"] ?? "") ?? 1) - 1))
            case "li":
                flush()
                if lists.isEmpty {
                    lists.append((false, 0))
                    orphanListDepth = 0
                }
                lists[lists.count - 1].counter += 1
                let list = lists[lists.count - 1]
                pendingItem = Item(ordered: list.ordered, number: list.counter, depth: lists.count - 1)
            case "pre":
                flush()
                if pendingItem == nil { endOrphanList() }
                inPre = true
                preText = ""
                nestedBlockDepth = 0
            case "figure":
                flush()
                if pendingItem == nil { endOrphanList() }
                inFigure = true
                figureImages = []
                captionText = ""
            case "figcaption":
                inCaption = true
                captionText = ""
            case "img":
                image(attrs)
            case "a":
                anchor(attrs)
            case "span":
                if (attrs["class"] ?? "").contains("member_mention"),
                   let url = ReaderHTMLParser.mentionURL(from: attrs) {
                    push("span", .link(url))
                }
            case "b", "strong": push(name, .bold)
            case "i", "em", "cite", "dfn": push(name, .italic)
            case "code", "kbd", "samp", "tt": push(name, .code)
            case "s", "del", "strike": push(name, .strike)
            case "mark": push(name, .mark)
            case "sup":
                if let numero = attrs["data-numero"], !numero.isEmpty {
                    appendText("[\(numero)]")
                    if !selfClosing { ignore("sup") }
                }
            case "td", "th":
                if tableDepth > 0 {
                    if cellIndex > 0 { appendText(" | ") }
                    cellIndex += 1
                    inCell = true
                } else if !inlines.isEmpty {
                    appendText(" ")
                }
            default:
                break // unknown tags are transparent
            }
        }

        mutating func push(_ name: String, _ kind: InlineKind) {
            styleStack.append((name, kind))
            recomputeStyle()
        }

        mutating func recomputeStyle() {
            var s = ReaderTextStyle()
            for entry in styleStack {
                switch entry.kind {
                case .bold: s.bold = true
                case .italic: s.italic = true
                case .code: s.code = true
                case .strike: s.strike = true
                case .mark: s.highlight = true
                case .link(let url): s.link = url
                case .none: break
                }
            }
            style = s
        }

        mutating func anchor(_ attrs: [String: String]) {
            let classes = attrs["class"] ?? ""
            let draftType = attrs["data-draft-type"] ?? ""
            if draftType == "mcn-link-card" || classes.contains("ad-link-card") {
                ignore("a") // commercial cards
                return
            }
            let href = ReaderHTMLParser.anchorURL(from: attrs)
            if classes.contains("LinkCard") || draftType == "link-card" || classes.contains("video-box") {
                guard let href else { ignore("a"); return }
                flush()
                inCard = true
                nestedBlockDepth = 0
                cardURL = href
                cardTitle = attrs["data-text"]?.trimmingCharacters(in: .whitespacesAndNewlines)
                    ?? attrs["data-video-title"]?.trimmingCharacters(in: .whitespacesAndNewlines)
                cardText = ""
                cardFallbackTitle = classes.contains("video-box") ? "视频" : "链接"
                cardVideoID = classes.contains("video-box") ? ReaderHTMLParser.videoID(attrs) : nil
                cardPoster = [attrs["data-image"], attrs["data-cover"], attrs["data-poster"]]
                    .compactMap { $0 }
                    .compactMap(ReaderHTMLParser.normalizedURL)
                    .first
                return
            }
            push("a", .link(href))
        }

        mutating func image(_ attrs: [String: String]) {
            let isEquation = attrs["eeimg"] == "1" || (attrs["src"] ?? "").contains("/equation?tex=")
            if isEquation {
                if let tex = ReaderHTMLParser.latex(from: attrs) { inlines.append(.equation(tex)) }
                return
            }
            // Daily story bylines and similar chrome embed tiny avatar/icon images.
            let classes = attrs["class"] ?? ""
            // Whole class names: a content picture whose class merely contains "icon" (`lexicon-fig`) stays.
            let classNames = classes.split(whereSeparator: \.isWhitespace)
            if classes.contains("avatar") || classNames.contains("icon") { return }
            let animated = ReaderHTMLParser.animatedImageURL(from: attrs)
            guard let url = animated ?? ReaderHTMLParser.imageURL(from: attrs) else { return }
            let width = Double(attrs["data-rawwidth"] ?? attrs["width"] ?? "")
            let height = Double(attrs["data-rawheight"] ?? attrs["height"] ?? "")
            let picture = ReaderImage(url: url, width: width, height: height, caption: nil, isAnimated: animated != nil)
            if inFigure {
                let identity = ReaderHTMLParser.imageIdentity(url)
                if !figureImages.contains(where: { ReaderHTMLParser.imageIdentity($0.url) == identity }) { figureImages.append(picture) }
            } else {
                flush()
                append(.image(picture))
            }
        }

        // MARK: End tags

        mutating func end(_ name: String) {
            if inCard {
                if name == "a" {
                    finishCard()
                } else if Self.blockTags.contains(name) {
                    if nestedBlockDepth > 0 {
                        nestedBlockDepth -= 1
                    } else {
                        // The card's `<a>` was never closed: it ends with the block around it.
                        finishCard()
                        end(name)
                    }
                }
                return
            }
            if inPre {
                if name == "pre" {
                    finishPre()
                } else if Self.blockTags.contains(name) {
                    if nestedBlockDepth > 0 {
                        nestedBlockDepth -= 1
                    } else {
                        finishPre()
                        end(name)
                    }
                }
                return
            }
            switch name {
            case "p", "div", "section", "article", "main", "header", "footer", "aside", "nav", "details", "summary",
                 "dl", "dt", "dd", "center":
                if tableDepth > 0 {
                    if inCell { return }
                    tableDepth = 0
                }
                flush()
                if pendingItem == nil { endOrphanList() }
            case "table":
                if tableDepth > 0 { tableDepth -= 1 }
                if tableDepth == 0 {
                    inCell = false
                    flush()
                }
            case "thead", "tbody", "tfoot":
                if tableDepth == 0 { flush() }
            case "tr":
                if tableDepth > 0 { inCell = false } else { flush() }
            case "h1", "h2", "h3", "h4", "h5", "h6":
                flush()
                headingLevel = nil
            case "blockquote":
                flush()
                if levels.count > 1 {
                    let blocks = levels.removeLast()
                    if !blocks.isEmpty { append(.quote(blocks)) }
                }
            case "ul", "ol":
                flush()
                pendingItem = nil
                if !lists.isEmpty { lists.removeLast() }
            case "li":
                flush()
                pendingItem = nil
                endOrphanList()
            case "figure":
                finishFigure()
            case "figcaption":
                inCaption = false
            case "a", "span", "b", "strong", "i", "em", "cite", "dfn", "code", "kbd", "samp", "tt", "s", "del", "strike", "mark":
                if let index = styleStack.lastIndex(where: { $0.name == name }) {
                    styleStack.remove(at: index)
                    recomputeStyle()
                }
            case "td", "th":
                inCell = false
            default:
                break
            }
        }

        // MARK: Text

        mutating func appendText(_ raw: String) {
            if inPre { preText += raw; return }
            if inCard { cardText += raw; return }
            if inCaption { captionText += raw; return }
            if inFigure { return }
            // Collapse whitespace like a browser (non-breaking spaces survive). Scalars, not Characters:
            // "\r\n" is a single Character that equals neither "\r" nor "\n".
            var scalars = String.UnicodeScalarView()
            var lastWasSpace = false
            for scalar in raw.unicodeScalars {
                if scalar == " " || scalar == "\n" || scalar == "\t" || scalar == "\r" || scalar == "\u{0C}" {
                    if !lastWasSpace { scalars.append(" ") }
                    lastWasSpace = true
                } else {
                    scalars.append(scalar)
                    lastWasSpace = false
                }
            }
            var collapsed = String(scalars)
            guard !collapsed.isEmpty else { return }
            if collapsed.first == " " {
                switch inlines.last {
                case nil, .lineBreak?: collapsed.removeFirst()
                case .text(let previous, _)?: if previous.hasSuffix(" ") { collapsed.removeFirst() }
                default: break
                }
            }
            guard !collapsed.isEmpty else { return }
            if case .text(let previous, let previousStyle)? = inlines.last, previousStyle == style {
                inlines[inlines.count - 1] = .text(previous + collapsed, style)
            } else {
                inlines.append(.text(collapsed, style))
            }
        }

        // MARK: Emit

        mutating func append(_ block: ReaderBlock) {
            levels[levels.count - 1].append(block)
        }

        /// Turns the pending inline run into a block.
        mutating func flush() {
            var runs = inlines
            inlines = []
            // Trim leading/trailing breaks and spaces.
            while case .lineBreak? = runs.first { runs.removeFirst() }
            while case .lineBreak? = runs.last { runs.removeLast() }
            if case .text(let t, let s)? = runs.first {
                let trimmed = String(t.drop { $0 == " " })
                if trimmed.isEmpty { runs.removeFirst() } else { runs[0] = .text(trimmed, s) }
            }
            if case .text(let t, let s)? = runs.last {
                var trimmed = t
                while trimmed.last == " " { trimmed.removeLast() }
                if trimmed.isEmpty { runs.removeLast() } else { runs[runs.count - 1] = .text(trimmed, s) }
            }
            guard !runs.isEmpty else { return }
            // `<p>&nbsp;</p>` / `<p><br></p>` spacers would render as tall blank gaps.
            let onlyWhitespace = runs.allSatisfy { run in
                switch run {
                case .lineBreak: return true
                case .text(let t, _): return t.unicodeScalars.allSatisfy { CharacterSet.whitespacesAndNewlines.contains($0) || $0 == "\u{3000}" }
                default: return false
                }
            }
            if onlyWhitespace { return }

            if let level = headingLevel {
                append(.heading(level: level, runs))
                return
            }
            if let item = pendingItem {
                pendingItem = nil
                append(.listItem(ordered: item.ordered, number: item.number, depth: item.depth, runs))
                return
            }
            // A paragraph holding only formulas is a display equation.
            if runs.allSatisfy({ if case .equation = $0 { true } else { false } }) {
                for run in runs { if case .equation(let tex) = run { append(.equation(tex: tex)) } }
                return
            }
            append(.paragraph(runs))
        }

        mutating func finishPre() {
            inPre = false
            var text = preText.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
            preText = ""
            while text.hasSuffix("\n") { text.removeLast() }
            while text.hasPrefix("\n") { text.removeFirst() }
            if !text.isEmpty { append(.code(text)) }
        }

        mutating func finishFigure() {
            inFigure = false
            inCaption = false
            let caption = ReaderHTMLParser.withoutLinks(captionText)
            if figureImages.isEmpty {
                // A figure without a picture (an embed we don't show): keep its caption as text.
                if !caption.isEmpty { append(.paragraph([.text(caption, ReaderTextStyle())])) }
            } else {
                // The caption belongs under the figure, i.e. its last picture.
                for (offset, image) in figureImages.enumerated() {
                    var picture = image
                    if offset == figureImages.count - 1 { picture.caption = caption.isEmpty ? nil : caption }
                    append(.image(picture))
                }
            }
            figureImages = []
            captionText = ""
        }

        mutating func finishCard() {
            inCard = false
            defer { cardURL = nil; cardTitle = nil; cardText = ""; cardVideoID = nil; cardPoster = nil }
            guard let url = cardURL else { return }
            // A video box's text is its title plus its own address (…/video/{id}); the address isn't a caption.
            let collapsed = ReaderHTMLParser.withoutLinks(cardText.split(whereSeparator: \.isWhitespace).joined(separator: " "))
            let cleanTitle = cardTitle.map(ReaderHTMLParser.withoutLinks)
            let title: String
            if let t = cleanTitle, !t.isEmpty { title = t }
            else if !collapsed.isEmpty { title = collapsed }
            else { title = url.host ?? cardFallbackTitle }
            if let videoID = cardVideoID {
                append(.video(id: videoID, title: cleanTitle?.isEmpty == false ? title : (collapsed.isEmpty ? "视频" : collapsed), poster: cardPoster))
            } else {
                append(.linkCard(title: title, url: url, imageURL: cardPoster))
            }
        }

        mutating func finish() -> [ReaderBlock] {
            if inPre { finishPre() }
            if inFigure { finishFigure() }
            if inCard { finishCard() }
            headingLevel = nil
            flush()
            endOrphanList()
            while levels.count > 1 {
                let blocks = levels.removeLast()
                if !blocks.isEmpty { append(.quote(blocks)) }
            }
            return levels[0]
        }
    }
}
