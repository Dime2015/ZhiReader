import Foundation

/// A run of answer text with its inline formatting.
struct AnswerRun: Hashable {
    var text: String
    var bold = false
    /// `href` of a link or mention.
    var link: String?
    /// Member id when the link is an @mention.
    var mentionID: String?

    fileprivate func sameStyle(as other: AnswerRun) -> Bool {
        bold == other.bold && link == other.link && mentionID == other.mentionID
    }
}

/// One paragraph-level piece of an answer: what the editor holds and what is published as HTML.
enum AnswerNode: Hashable {
    case paragraph([AnswerRun])
    case heading([AnswerRun])
    case quote([AnswerRun])
    case listItem(ordered: Bool, [AnswerRun])
    case rule
    case image(UploadedImage)

    var runs: [AnswerRun] {
        switch self {
        case .paragraph(let runs), .heading(let runs), .quote(let runs), .listItem(_, let runs): runs
        case .rule, .image: []
        }
    }
}

/// Answer nodes ⇄ the HTML Zhihu's editor publishes (`<p>`, `<h2>`, `<b>`, `<blockquote>`, `<hr>`, `<ol>/<ul>/<li>`,
/// `<a>`, member mentions, `<img data-rawwidth/height>`). The parser reads exactly that subset back (for drafts)
/// and is lenient about anything else.
enum AnswerHTML {
    static func mentionURL(urlToken: String) -> String { "https://www.zhihu.com/people/\(urlToken)" }

    // MARK: Serialising

    static func serialize(_ nodes: [AnswerNode]) -> String {
        var out = ""
        var index = 0
        let nodes = nodes.filter { node in
            switch node {
            case .rule, .image: true
            default: hasText(node.runs)
            }
        }
        while index < nodes.count {
            switch nodes[index] {
            case .paragraph(let runs):
                out += "<p>" + inline(runs) + "</p>"
            case .heading(let runs):
                // Headings are bold already.
                out += "<h2>" + inline(runs.map { var run = $0; run.bold = false; return run }) + "</h2>"
            case .quote:
                var lines: [String] = []
                while index < nodes.count, case .quote(let runs) = nodes[index] {
                    lines.append(inline(runs))
                    index += 1
                }
                out += "<blockquote>" + lines.joined(separator: "<br>") + "</blockquote>"
                continue
            case .listItem(let ordered, _):
                var items = ""
                while index < nodes.count, case .listItem(ordered, let runs) = nodes[index] {
                    items += "<li>" + inline(runs) + "</li>"
                    index += 1
                }
                let tag = ordered ? "ol" : "ul"
                out += "<\(tag)>" + items + "</\(tag)>"
                continue
            case .rule:
                out += "<hr>"
            case .image(let image):
                out += imageTag(image)
            }
            index += 1
        }
        return out
    }

    static func imageTag(_ image: UploadedImage) -> String {
        var tag = "<img src=\"\(escape(image.url))\" data-rawwidth=\"\(image.rawWidth)\" data-rawheight=\"\(image.rawHeight)\""
        if let watermark = image.watermark { tag += " data-watermark=\"\(watermark ? "watermark" : "original")\"" }
        if let source = image.watermarkURL { tag += " data-watermark-src=\"\(escape(source))\"" }
        return tag + ">"
    }

    /// Runs with the same link share one `<a>`; bold text inside it is wrapped in `<b>`.
    private static func inline(_ runs: [AnswerRun]) -> String {
        var out = ""
        var index = 0
        let runs = merged(runs)
        while index < runs.count {
            let link = runs[index].link
            let mention = runs[index].mentionID
            var inner = ""
            while index < runs.count, runs[index].link == link, runs[index].mentionID == mention {
                let text = escape(runs[index].text)
                inner += runs[index].bold ? "<b>\(text)</b>" : text
                index += 1
            }
            if let link {
                if let mention {
                    out += "<a class=\"member_mention\" href=\"\(escape(link))\" data-hash=\"\(escape(mention))\" data-hovercard=\"p$b$\(escape(mention))\">\(inner)</a>"
                } else {
                    out += "<a href=\"\(escape(link))\">\(inner)</a>"
                }
            } else {
                out += inner
            }
        }
        return out
    }

    /// Text and attribute values escaped for HTML (`& < > " '`). Kept here, byte-identical to the comment
    /// composer's escaping, so the editor's HTML does not depend on the networking layer.
    static func escape(_ text: String) -> String {
        var out = ""
        for char in text {
            switch char {
            case "&": out += "&amp;"
            case "<": out += "&lt;"
            case ">": out += "&gt;"
            case "\"": out += "&quot;"
            case "'": out += "&#39;"
            default: out.append(char)
            }
        }
        return out
    }

    // MARK: Parsing

    static func parse(_ html: String) -> [AnswerNode] {
        var parser = Parser()
        for token in ReaderHTMLTokenizer.tokenize(html) { parser.consume(token) }
        parser.flush()
        return parser.nodes
    }

    private enum OpenBlock {
        case paragraph, heading, quote, listItem(Bool)
    }

    private struct Parser {
        var nodes: [AnswerNode] = []
        var block: OpenBlock?
        var runs: [AnswerRun] = []
        var boldDepth = 0
        var links: [(href: String?, mention: String?)] = []
        var quoteDepth = 0
        var lists: [Bool] = []

        /// The block a new paragraph opens as, given where it sits.
        func context(_ kind: OpenBlock) -> OpenBlock {
            if quoteDepth > 0 { return .quote }
            if let ordered = lists.last, case .paragraph = kind { return .listItem(ordered) }
            return kind
        }

        mutating func begin(_ kind: OpenBlock) {
            flush()
            block = context(kind)
        }

        mutating func flush() {
            defer { runs = []; block = nil }
            guard let block, AnswerHTML.hasText(runs) else { return }
            let content = AnswerHTML.merged(runs)
            switch block {
            case .paragraph: nodes.append(.paragraph(content))
            case .heading: nodes.append(.heading(content))
            case .quote: nodes.append(.quote(content))
            case .listItem(let ordered): nodes.append(.listItem(ordered: ordered, content))
            }
        }

        mutating func consume(_ token: ReaderHTMLToken) {
            switch token {
            case .text(let text):
                if block == nil {
                    guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
                    begin(.paragraph)
                }
                let link = links.last { $0.href != nil }
                runs.append(AnswerRun(text: text, bold: boldDepth > 0, link: link?.href, mentionID: link?.mention))
            case .start(let name, let attrs, let selfClosing):
                switch name {
                case "p", "div": begin(.paragraph)
                case "h1", "h2", "h3", "h4", "h5", "h6": begin(.heading)
                case "blockquote":
                    flush()
                    quoteDepth += 1
                case "ol", "ul":
                    flush()
                    lists.append(name == "ol")
                case "li": begin(.listItem(lists.last ?? false))
                case "br":
                    // The editor has no soft line breaks: a break starts a new paragraph of the same kind.
                    let kind = block ?? .paragraph
                    flush()
                    block = context(kind)
                case "hr":
                    flush()
                    nodes.append(.rule)
                case "img":
                    if let image = AnswerHTML.image(attrs) {
                        let kind = block
                        flush()
                        nodes.append(.image(image))
                        if let kind { block = kind }
                    }
                case "b", "strong":
                    if !selfClosing { boldDepth += 1 }
                case "a":
                    guard !selfClosing else { return }
                    let classes = attrs["class"] ?? ""
                    let mention = classes.contains("member_mention") ? attrs["data-hash"] : nil
                    links.append((attrs["href"].flatMap { $0.isEmpty ? nil : $0 }, mention))
                default:
                    break
                }
            case .end(let name):
                switch name {
                case "p", "div", "h1", "h2", "h3", "h4", "h5", "h6", "li": flush()
                case "blockquote":
                    flush()
                    quoteDepth = max(0, quoteDepth - 1)
                case "ol", "ul":
                    flush()
                    if !lists.isEmpty { lists.removeLast() }
                case "b", "strong": boldDepth = max(0, boldDepth - 1)
                case "a": if !links.isEmpty { links.removeLast() }
                default: break
                }
            }
        }
    }

    private static func image(_ attrs: [String: String]) -> UploadedImage? {
        guard let src = attrs["src"] ?? attrs["data-original"], !src.isEmpty else { return nil }
        let watermark: Bool? = switch attrs["data-watermark"] {
        case "watermark": true
        case "original": false
        default: nil
        }
        return UploadedImage(
            url: src,
            rawWidth: Int(attrs["data-rawwidth"] ?? attrs["width"] ?? "") ?? 0,
            rawHeight: Int(attrs["data-rawheight"] ?? attrs["height"] ?? "") ?? 0,
            watermark: watermark,
            watermarkURL: attrs["data-watermark-src"]
        )
    }

    // MARK: Helpers

    /// Adjacent runs with the same formatting joined into one.
    static func merged(_ runs: [AnswerRun]) -> [AnswerRun] {
        var out: [AnswerRun] = []
        for run in runs where !run.text.isEmpty {
            if let last = out.last, last.sameStyle(as: run) {
                out[out.count - 1].text += run.text
            } else {
                out.append(run)
            }
        }
        return out
    }

    static func hasText(_ runs: [AnswerRun]) -> Bool {
        runs.contains { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    /// Nothing worth publishing: no text and no image.
    static func isEmpty(_ nodes: [AnswerNode]) -> Bool {
        !nodes.contains { node in
            if case .image = node { return true }
            return hasText(node.runs)
        }
    }

    /// Characters of text, ignoring whitespace (shown as 字数).
    static func characterCount(_ nodes: [AnswerNode]) -> Int {
        nodes.reduce(0) { total, node in
            total + node.runs.reduce(0) { sum, run in sum + characterCount(run.text) }
        }
    }

    /// 字数 of a string: user-perceived characters (an emoji sequence such as 👨‍👩‍👧 is one), ignoring whitespace
    /// and attachment placeholders.
    static func characterCount(_ text: String) -> Int {
        var count = 0
        for character in text where !character.isWhitespace && character != "\u{FFFC}" { count += 1 }
        return count
    }
}
