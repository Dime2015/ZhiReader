import Foundation

/// What the exported text says about the document (title line, byline, source link).
struct ReaderExportMeta: Equatable {
    var title: String
    /// Author name; `nil` for daily stories.
    var author: String?
    var date: Date?
    var url: URL?
    var isDaily = false
    var ipInfo: String?

    init(title: String, author: String? = nil, date: Date? = nil, url: URL? = nil, isDaily: Bool = false, ipInfo: String? = nil) {
        self.title = title
        self.author = author
        self.date = date
        self.url = url
        self.isDaily = isDaily
        self.ipInfo = ipInfo
    }

    init(_ document: ReaderDocument) {
        self.init(
            title: document.title,
            author: document.author?.name,
            date: document.createdAt,
            url: document.shareURL,
            isDaily: document.ref.kind == .daily,
            ipInfo: document.ipInfo
        )
    }

    /// "作者：X · 2024-10-28" (daily stories: "来源：知乎日报").
    var bylineText: String? {
        var parts: [String] = []
        if let author, !author.isEmpty {
            parts.append("作者：\(author)")
        } else if isDaily {
            parts.append("来源：知乎日报")
        }
        if let date { parts.append(ReaderExport.dateString(date)) }
        if let ipInfo, !ipInfo.isEmpty { parts.append("IP 属地 \(ipInfo)") }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

/// Pure conversions from reader blocks to plain text / Markdown, for pasting into an AI chat.
enum ReaderExport {
    static func dateString(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }

    // MARK: Convenience

    static func plainText(document: ReaderDocument) -> String {
        plainText(blocks: document.blocks, meta: ReaderExportMeta(document))
    }

    static func markdown(document: ReaderDocument) -> String {
        markdown(blocks: document.blocks, meta: ReaderExportMeta(document))
    }

    /// Non-whitespace characters of the body, the number shown in "已复制全文（N 字）".
    static func characterCount(_ blocks: [ReaderBlock]) -> Int {
        blocks.reduce(0) { $0 + $1.exportCharacterCount }
    }

    // MARK: Plain text

    static func plainText(blocks: [ReaderBlock], meta: ReaderExportMeta) -> String {
        var lines: [String] = [meta.title]
        if let byline = meta.bylineText { lines.append(byline) }
        if let url = meta.url { lines.append(url.absoluteString) }
        let body = plainBody(blocks)
        return lines.joined(separator: "\n") + (body.isEmpty ? "" : "\n\n" + body)
    }

    static func plainBody(_ blocks: [ReaderBlock]) -> String {
        join(blocks, render: plainBlock)
    }

    private static func plainBlock(_ block: ReaderBlock) -> String? {
        switch block {
        case .paragraph(let runs), .heading(_, let runs):
            return nonEmpty(plainInline(runs))
        case .listItem(let ordered, let number, let depth, let runs):
            let marker = ordered ? "\(number). " : "• "
            return String(repeating: "  ", count: depth) + marker + plainInline(runs)
        case .quote(let inner):
            let text = plainBody(inner)
            return text.isEmpty ? nil : prefixLines(text, with: "> ")
        case .image(let image):
            if let caption = image.caption, !caption.isEmpty { return "[图片：\(caption)]" }
            return "[图片]"
        case .code(let code):
            return nonEmpty(code.trimmingCharacters(in: .newlines))
        case .rule:
            return "---"
        case .equation(let tex):
            return "$$\(tex)$$"
        case .linkCard(let title, let url, _):
            return "\(title)（\(url.absoluteString)）"
        case .video(let id, let title, _):
            return "[视频] \(title)（https://www.zhihu.com/video/\(id)）"
        }
    }

    private static func plainInline(_ runs: [ReaderInline]) -> String {
        runs.map { run in
            switch run {
            case .text(let text, _): text
            case .lineBreak: "\n"
            case .equation(let tex): "$\(tex)$"
            }
        }
        .joined()
        .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: Markdown

    static func markdown(blocks: [ReaderBlock], meta: ReaderExportMeta) -> String {
        var header = "# \(meta.title)"
        var info: [String] = []
        if let byline = meta.bylineText { info.append(byline) }
        if let url = meta.url { info.append("来源：[原文链接](\(url.absoluteString))") }
        if !info.isEmpty { header += "\n\n" + info.joined(separator: "  \n") }
        let body = markdownBody(blocks)
        return header + (body.isEmpty ? "" : "\n\n" + body)
    }

    static func markdownBody(_ blocks: [ReaderBlock]) -> String {
        join(blocks, render: markdownBlock)
    }

    private static func markdownBlock(_ block: ReaderBlock) -> String? {
        switch block {
        case .paragraph(let runs):
            return nonEmpty(escapeLineStarts(markdownInline(runs)))
        case .heading(let level, let runs):
            let text = markdownInline(runs)
            guard !text.isEmpty else { return nil }
            // The document title is `#`, so body headings start at `##` (h1 and h2 both map there).
            return String(repeating: "#", count: Swift.min(Swift.max(level, 2), 6)) + " " + text
        case .listItem(let ordered, let number, let depth, let runs):
            let marker = ordered ? "\(number). " : "- "
            return String(repeating: "  ", count: depth) + marker + escapeLineStarts(markdownInline(runs))
        case .quote(let inner):
            let text = markdownBody(inner)
            return text.isEmpty ? nil : prefixLines(text, with: "> ")
        case .image(let image):
            return "![\(escapeMarkdown(image.caption ?? ""))](\(markdownURL(image.url)))"
        case .code(let code):
            let body = code.trimmingCharacters(in: .newlines)
            guard !body.isEmpty else { return nil }
            var fence = "```"
            while body.contains(fence) { fence += "`" }
            return "\(fence)\n\(body)\n\(fence)"
        case .rule:
            return "---"
        case .equation(let tex):
            return "$$\(tex)$$"
        case .linkCard(let title, let url, _):
            return "[\(escapeMarkdown(title))](\(markdownURL(url)))"
        case .video(let id, let title, _):
            return "[视频：\(escapeMarkdown(title))](https://www.zhihu.com/video/\(id))"
        }
    }

    private static func markdownInline(_ runs: [ReaderInline]) -> String {
        var out = ""
        for run in mergedRuns(runs) {
            switch run {
            case .lineBreak:
                out += "  \n"
            case .equation(let tex):
                out += "$\(tex)$"
            case .text(let text, let style):
                out += markdownText(text, style: style)
            }
        }
        return out.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Joins neighbouring text runs of identical style so `**a****b**` doesn't appear.
    private static func mergedRuns(_ runs: [ReaderInline]) -> [ReaderInline] {
        var result: [ReaderInline] = []
        for run in runs {
            if case .text(let text, let style) = run, case .text(let previous, let previousStyle)? = result.last, previousStyle == style {
                result[result.count - 1] = .text(previous + text, style)
            } else {
                result.append(run)
            }
        }
        return result
    }

    private static func markdownText(_ text: String, style: ReaderTextStyle) -> String {
        // Emphasis markers must hug the text, so move surrounding whitespace outside them.
        let core = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !core.isEmpty else { return text }
        let leading = String(text.prefix { $0.isWhitespace || $0.isNewline })
        let trailing = String(text.reversed().prefix { $0.isWhitespace || $0.isNewline }.reversed())
        var piece = style.code ? inlineCode(core) : escapeMarkdown(core)
        if style.bold && style.italic { piece = "***\(piece)***" }
        else if style.bold { piece = "**\(piece)**" }
        else if style.italic { piece = "*\(piece)*" }
        if style.strike { piece = "~~\(piece)~~" }
        if let link = style.link { piece = "[\(piece)](\(markdownURL(link)))" }
        return leading + piece + trailing
    }

    /// Backslash-escapes the characters that would otherwise start emphasis, code or a link.
    static func escapeMarkdown(_ text: String) -> String {
        var out = ""
        for character in text {
            if "\\`*_[]".contains(character) { out.append("\\") }
            out.append(character)
        }
        return out
    }

    /// Inline code whose fence is longer than any backtick run inside (as code blocks do); padded with a
    /// space when the code itself starts or ends with a backtick.
    static func inlineCode(_ code: String) -> String {
        var longest = 0
        var current = 0
        for character in code {
            current = character == "`" ? current + 1 : 0
            longest = Swift.max(longest, current)
        }
        let fence = String(repeating: "`", count: longest + 1)
        let pad = code.hasPrefix("`") || code.hasSuffix("`") ? " " : ""
        return fence + pad + code + pad + fence
    }

    /// Text that starts a line with `#`, `-`, `+`, `>`, `1.` or a `===` / `---` underline would turn into a
    /// heading, list or quote: its marker is escaped.
    static func escapeLineStarts(_ text: String) -> String {
        let pattern = #"^[ \t]{0,3}(#{1,6}([ \t]|$)|[-+>]([ \t]|$)|-+[ \t]*$|=+[ \t]*$|[0-9]{1,9}[.)]([ \t]|$))"#
        return text.split(separator: "\n", omittingEmptySubsequences: false).map { raw -> String in
            let line = String(raw)
            guard line.range(of: pattern, options: .regularExpression) != nil,
                  var index = line.firstIndex(where: { $0 != " " && $0 != "\t" }) else { return line }
            // "1." → "1\.": the escape goes before the dot; otherwise before the marker itself.
            while index < line.endIndex, line[index].isASCII, line[index].isNumber { index = line.index(after: index) }
            var escaped = line
            escaped.insert("\\", at: index)
            return escaped
        }
        .joined(separator: "\n")
    }

    /// Parentheses would end the link target early.
    private static func markdownURL(_ url: URL) -> String {
        url.absoluteString.replacingOccurrences(of: "(", with: "%28").replacingOccurrences(of: ")", with: "%29")
    }

    // MARK: Shared

    /// Blocks separated by a blank line; consecutive list items by a single newline.
    private static func join(_ blocks: [ReaderBlock], render: (ReaderBlock) -> String?) -> String {
        var out = ""
        var previous: ReaderBlock?
        for block in blocks {
            guard let text = render(block) else { continue }
            if let previous {
                if case .listItem = previous, case .listItem = block { out += "\n" } else { out += "\n\n" }
            }
            out += text
            previous = block
        }
        return out
    }

    private static func prefixLines(_ text: String, with prefix: String) -> String {
        text.split(separator: "\n", omittingEmptySubsequences: false)
            .map { $0.isEmpty ? prefix.trimmingCharacters(in: .whitespaces) : prefix + $0 }
            .joined(separator: "\n")
    }

    private static func nonEmpty(_ text: String) -> String? { text.isEmpty ? nil : text }
}

private extension ReaderBlock {
    var exportCharacterCount: Int {
        switch self {
        case .quote(let blocks): blocks.reduce(0) { $0 + $1.exportCharacterCount }
        case .image(let image): (image.caption ?? "").filter { !$0.isWhitespace }.count
        case .rule: 0
        default: plainText.filter { !$0.isWhitespace }.count
        }
    }
}
