import Foundation
import SwiftUI

/// Lightweight metadata extracted from an external HTML page for WeChat-style link cards.
struct WebLinkMetadata: Codable, Equatable, Sendable {
    var title: String?
    var description: String?
    var imageURL: URL?
    var siteName: String?
    var faviconURL: URL?
    var fetchedAt: Date
}

/// Pure, unit-testable HTML metadata parser with SSRF host guards and GB18030 support.
enum WebLinkHTMLMetadataParser {
    private static let maxDescriptionLength = 160

    static func unwrapZhihuRedirect(_ url: URL) -> URL {
        ReaderHTMLParser.normalizedURL(url.absoluteString) ?? url
    }

    static func isAllowedExternalURL(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
              var host = url.host?.lowercased(), !host.isEmpty else {
            return false
        }
        if host.hasSuffix(".") { host.removeLast() }
        if host.hasPrefix("["), host.hasSuffix("]") {
            host = String(host.dropFirst().dropLast())
        }
        if host == "localhost" || host.hasSuffix(".local") || host == "0.0.0.0" || host == "::1" || host == "::" {
            return false
        }
        if host.hasPrefix("fe80:") || host.hasPrefix("fc") || host.hasPrefix("fd") {
            return false
        }
        let ipv4Candidate = host.hasPrefix("::ffff:") ? String(host.dropFirst("::ffff:".count)) : host
        if let octets = parseIPv4(ipv4Candidate) {
            let (a, b) = (octets[0], octets[1])
            if a == 0 || a == 10 || a == 127 { return false }
            if a == 169 && b == 254 { return false }
            if a == 172 && (16...31).contains(b) { return false }
            if a == 192 && b == 168 { return false }
        }
        return true
    }

    private static func parseIPv4(_ host: String) -> [Int]? {
        let parts = host.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 4 else { return nil }
        var octets: [Int] = []
        octets.reserveCapacity(4)
        for part in parts {
            guard !part.isEmpty, part.allSatisfy(\.isASCII), let value = Int(part), (0...255).contains(value) else {
                return nil
            }
            octets.append(value)
        }
        return octets
    }

    static func decodeHTML(_ data: Data, textEncodingName: String?) -> String {
        let gbEncoding = String.Encoding(
            rawValue: CFStringConvertEncodingToNSStringEncoding(
                CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)
            )
        )
        let declared = (textEncodingName ?? detectDeclaredCharset(in: data))?.lowercased() ?? ""
        if declared.contains("gb18030") || declared.contains("gbk") || declared.contains("gb2312") {
            if let decoded = String(data: data, encoding: gbEncoding) { return decoded }
        }
        if let utf8 = String(data: data, encoding: .utf8) { return utf8 }
        if let gb = String(data: data, encoding: gbEncoding) { return gb }
        return String(data: data, encoding: .isoLatin1) ?? ""
    }

    private static func detectDeclaredCharset(in data: Data) -> String? {
        let prefix = data.prefix(2048)
        let ascii = String(decoding: prefix, as: UTF8.self)
        guard let regex = try? NSRegularExpression(pattern: #"charset\s*=\s*["']?([A-Za-z0-9._-]+)"#, options: [.caseInsensitive]) else {
            return nil
        }
        let range = NSRange(ascii.startIndex..<ascii.endIndex, in: ascii)
        guard let match = regex.firstMatch(in: ascii, range: range),
              let group = Range(match.range(at: 1), in: ascii) else {
            return nil
        }
        return String(ascii[group])
    }

    static func hasCompleteHeadDescription(in html: String) -> Bool {
        guard let headEnd = html.range(of: "</head>", options: [.caseInsensitive]) else { return false }
        let head = String(html[..<headEnd.upperBound])
        let metas = parseMetaTags(in: head)
        return firstNonEmpty(metas["og:description"], metas["twitter:description"], metas["description"]) != nil
    }

    static func parse(html: String, baseURL: URL, now: Date = Date()) -> WebLinkMetadata? {
        let headHTML: String
        let bodyHTML: String
        if let headEnd = html.range(of: "</head>", options: [.caseInsensitive]) {
            headHTML = String(html[..<headEnd.upperBound])
            bodyHTML = String(html[headEnd.upperBound...])
        } else {
            headHTML = html
            bodyHTML = html
        }

        let metas = parseMetaTags(in: headHTML)
        let rawTitleTag = extractTagText("title", in: headHTML)
        let title = cleanSnippet(firstNonEmpty(metas["og:title"], metas["twitter:title"], rawTitleTag))
        if let title, isChallengeTitle(title) {
            return nil
        }

        let metaDescription = cleanSnippet(firstNonEmpty(
            metas["og:description"],
            metas["twitter:description"],
            metas["description"]
        ))
        let description = metaDescription ?? extractBodySnippet(from: bodyHTML)

        let imageRaw = firstNonEmpty(
            metas["og:image"],
            metas["og:image:secure_url"],
            metas["twitter:image"],
            metas["twitter:image:src"]
        )
        let imageURL = imageRaw.flatMap { resolveHTTPURL($0, relativeTo: baseURL) }
        let siteName = cleanSnippet(firstNonEmpty(metas["og:site_name"], metas["application-name"]))
        let faviconURL = extractFaviconURL(in: headHTML, baseURL: baseURL)

        guard title != nil || description != nil || imageURL != nil else {
            return nil
        }
        return WebLinkMetadata(
            title: title,
            description: description,
            imageURL: imageURL,
            siteName: siteName,
            faviconURL: faviconURL,
            fetchedAt: now
        )
    }

    private static func isChallengeTitle(_ title: String) -> Bool {
        let lower = title.lowercased()
        let markers = [
            "just a moment",
            "attention required!",
            "access denied",
            "verify you are human",
            "403 forbidden",
            "404 not found",
        ]
        return markers.contains { lower.contains($0) }
    }

    private static func parseMetaTags(in html: String) -> [String: String] {
        var result: [String: String] = [:]
        guard let regex = try? NSRegularExpression(pattern: #"<meta\b([^>]+)>"#, options: [.caseInsensitive]) else {
            return result
        }
        let range = NSRange(html.startIndex..<html.endIndex, in: html)
        for match in regex.matches(in: html, range: range) {
            guard let attrRange = Range(match.range(at: 1), in: html) else { continue }
            let attrs = parseAttributes(String(html[attrRange]))
            guard let key = (attrs["property"] ?? attrs["name"])?.lowercased(),
                  let rawContent = attrs["content"] else { continue }
            let content = decodeEntities(rawContent).trimmingCharacters(in: .whitespacesAndNewlines)
            if !content.isEmpty, result[key] == nil {
                result[key] = content
            }
        }
        return result
    }

    private static func extractFaviconURL(in headHTML: String, baseURL: URL) -> URL? {
        guard let regex = try? NSRegularExpression(pattern: #"<link\b([^>]+)>"#, options: [.caseInsensitive]) else {
            return nil
        }
        let range = NSRange(headHTML.startIndex..<headHTML.endIndex, in: headHTML)
        var fallback: URL?
        for match in regex.matches(in: headHTML, range: range) {
            guard let attrRange = Range(match.range(at: 1), in: headHTML) else { continue }
            let attrs = parseAttributes(String(headHTML[attrRange]))
            let rel = attrs["rel"]?.lowercased() ?? ""
            guard let href = attrs["href"], let resolved = resolveHTTPURL(href, relativeTo: baseURL) else { continue }
            if rel.contains("apple-touch-icon") {
                return resolved
            }
            if rel.split(whereSeparator: \.isWhitespace).contains("icon"), fallback == nil {
                fallback = resolved
            }
        }
        return fallback
    }

    private static func extractTagText(_ tag: String, in html: String) -> String? {
        let pattern = "<\(tag)\\b[^>]*>([\\s\\S]*?)</\(tag)>"
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return nil }
        let range = NSRange(html.startIndex..<html.endIndex, in: html)
        guard let match = regex.firstMatch(in: html, range: range),
              let inner = Range(match.range(at: 1), in: html) else { return nil }
        return stripTags(String(html[inner]))
    }

    private static func extractBodySnippet(from rawBody: String) -> String? {
        var cleaned = rawBody
        for tag in ["script", "style", "noscript", "svg", "nav", "header", "footer"] {
            let pattern = "<\(tag)\\b[^>]*>[\\s\\S]*?</\(tag)>"
            cleaned = cleaned.replacingOccurrences(of: pattern, with: " ", options: [.regularExpression, .caseInsensitive])
        }
        if let pRegex = try? NSRegularExpression(pattern: #"<p\b[^>]*>([\s\S]*?)</p>"#, options: [.caseInsensitive]) {
            let range = NSRange(cleaned.startIndex..<cleaned.endIndex, in: cleaned)
            var collected: [String] = []
            var total = 0
            for match in pRegex.matches(in: cleaned, range: range) {
                guard let inner = Range(match.range(at: 1), in: cleaned) else { continue }
                if let text = cleanSnippet(stripTags(String(cleaned[inner]))), text.count >= 12 {
                    collected.append(text)
                    total += text.count
                    if total >= maxDescriptionLength { break }
                }
            }
            if !collected.isEmpty {
                return truncate(collected.joined(separator: " "), limit: maxDescriptionLength)
            }
        }
        guard let fallback = cleanSnippet(stripTags(cleaned)), fallback.count >= 12 else { return nil }
        return truncate(fallback, limit: maxDescriptionLength)
    }

    private static func parseAttributes(_ raw: String) -> [String: String] {
        var attrs: [String: String] = [:]
        guard let regex = try? NSRegularExpression(
            pattern: #"([A-Za-z_:][A-Za-z0-9_.:-]*)\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s"'=<>`]+))"#,
            options: []
        ) else { return attrs }
        let range = NSRange(raw.startIndex..<raw.endIndex, in: raw)
        for match in regex.matches(in: raw, range: range) {
            guard let nameRange = Range(match.range(at: 1), in: raw) else { continue }
            let name = raw[nameRange].lowercased()
            let valueRange = (2...4).lazy.compactMap { Range(match.range(at: $0), in: raw) }.first
            if let valueRange {
                attrs[name] = String(raw[valueRange])
            }
        }
        return attrs
    }

    private static func resolveHTTPURL(_ raw: String, relativeTo baseURL: URL) -> URL? {
        let trimmed = decodeEntities(raw).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.lowercased().hasPrefix("data:") else { return nil }
        let resolved: URL?
        if trimmed.hasPrefix("//") {
            let scheme = baseURL.scheme ?? "https"
            resolved = URL(string: "\(scheme):\(trimmed)")
        } else {
            resolved = URL(string: trimmed, relativeTo: baseURL)?.absoluteURL
        }
        guard let url = resolved, let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else {
            return nil
        }
        return url
    }

    private static func stripTags(_ raw: String) -> String {
        decodeEntities(raw.replacingOccurrences(of: #"<[^>]+>"#, with: " ", options: .regularExpression))
    }

    private static func cleanSnippet(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let collapsed = raw.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard !collapsed.isEmpty else { return nil }
        return truncate(collapsed, limit: maxDescriptionLength)
    }

    private static func truncate(_ text: String, limit: Int) -> String {
        guard text.count > limit else { return text }
        let end = text.index(text.startIndex, offsetBy: limit)
        return String(text[..<end]).trimmingCharacters(in: .whitespacesAndNewlines) + "…"
    }

    private static func firstNonEmpty(_ values: String?...) -> String? {
        for value in values {
            guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else { continue }
            return trimmed
        }
        return nil
    }

    private static func decodeEntities(_ text: String) -> String {
        guard text.contains("&") else { return text }
        var out = text
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&apos;", with: "'")
            .replacingOccurrences(of: "&nbsp;", with: " ")
        guard let regex = try? NSRegularExpression(pattern: #"&#(x[0-9A-Fa-f]+|\d+);"#) else { return out }
        let ns = out as NSString
        for match in regex.matches(in: out, range: NSRange(location: 0, length: ns.length)).reversed() {
            let token = ns.substring(with: match.range(at: 1))
            let codePoint: UInt32?
            if token.lowercased().hasPrefix("x") {
                codePoint = UInt32(token.dropFirst(), radix: 16)
            } else {
                codePoint = UInt32(token, radix: 10)
            }
            if let codePoint, let scalar = UnicodeScalar(codePoint) {
                out = (out as NSString).replacingCharacters(in: match.range, with: String(scalar))
            }
        }
        return out
    }
}

/// Battery-friendly external web link preview fetcher:
/// max 3 concurrent requests, 5s timeout, streams at most 128 KB of HTML, and caches locally for 7 days.
actor WebLinkMetadataFetcher {
    static let shared = WebLinkMetadataFetcher()

    private static let maxBytes = 131_072
    private static let maxConcurrent = 3
    private static let maxEntries = 200
    private static let cacheTTL: TimeInterval = 7 * 86400
    private static let failureTTL: TimeInterval = 10 * 60

    private let session: URLSession
    private let cacheURL: URL
    private var loaded = false
    private var cache: [String: WebLinkMetadata] = [:]
    private var order: [String] = []
    private var failedAt: [String: Date] = [:]
    private var running = 0
    private var waiters: [CheckedContinuation<Void, Never>] = []
    private var saveTask: Task<Void, Never>?

    init() {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 5
        config.timeoutIntervalForResource = 6
        config.httpMaximumConnectionsPerHost = 2
        config.requestCachePolicy = .returnCacheDataElseLoad
        config.httpAdditionalHeaders = [
            "User-Agent": "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1",
            "Accept": "text/html,application/xhtml+xml;q=0.9,*/*;q=0.8",
            "Accept-Language": "zh-CN,zh;q=0.9,en;q=0.8",
        ]
        self.session = URLSession(configuration: config)
        let cachesDir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        self.cacheURL = cachesDir.appendingPathComponent("WebLinkPreviews.json")
    }

    func fetch(url rawURL: URL) async -> WebLinkMetadata? {
        let url = WebLinkHTMLMetadataParser.unwrapZhihuRedirect(rawURL)
        guard WebLinkHTMLMetadataParser.isAllowedExternalURL(url) else { return nil }
        let key = url.absoluteString
        loadCacheIfNeeded()

        if let hit = cache[key] {
            if Date().timeIntervalSince(hit.fetchedAt) <= Self.cacheTTL {
                return hit
            }
            cache.removeValue(forKey: key)
            order.removeAll { $0 == key }
        }
        if let failed = failedAt[key], Date().timeIntervalSince(failed) < Self.failureTTL {
            return nil
        }

        await acquireSlot()
        defer { releaseSlot() }
        guard !Task.isCancelled else { return nil }

        let result = await performFetch(url: url)
        if !Task.isCancelled {
            if let result {
                store(result, for: key)
                failedAt.removeValue(forKey: key)
            } else {
                failedAt[key] = Date()
            }
        }
        return result
    }

    private func performFetch(url: URL) async -> WebLinkMetadata? {
        var request = URLRequest(url: url)
        request.timeoutInterval = 5
        do {
            let (bytes, response) = try await session.bytes(for: request)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                return nil
            }
            let mime = http.mimeType?.lowercased()
            if let mime, mime != "text/html", mime != "application/xhtml+xml" {
                return nil
            }
            let finalURL = http.url ?? url
            guard WebLinkHTMLMetadataParser.isAllowedExternalURL(finalURL) else { return nil }

            var buffer = Data()
            buffer.reserveCapacity(16_384)
            var nextCheck = 4_096
            for try await byte in bytes {
                if Task.isCancelled { return nil }
                buffer.append(byte)
                if buffer.count >= Self.maxBytes { break }
                if buffer.count >= nextCheck {
                    nextCheck += 8_192
                    let partial = WebLinkHTMLMetadataParser.decodeHTML(buffer, textEncodingName: http.textEncodingName)
                    if WebLinkHTMLMetadataParser.hasCompleteHeadDescription(in: partial) {
                        return WebLinkHTMLMetadataParser.parse(html: partial, baseURL: finalURL)
                    }
                }
            }
            guard !buffer.isEmpty else { return nil }
            let html = WebLinkHTMLMetadataParser.decodeHTML(buffer, textEncodingName: http.textEncodingName)
            if mime == nil, !html.lowercased().contains("<html"), !html.lowercased().contains("<head"), !html.lowercased().contains("<meta") {
                return nil
            }
            return WebLinkHTMLMetadataParser.parse(html: html, baseURL: finalURL)
        } catch {
            return nil
        }
    }

    private func acquireSlot() async {
        if running < Self.maxConcurrent {
            running += 1
            return
        }
        await withCheckedContinuation { continuation in
            waiters.append(continuation)
        }
        running += 1
    }

    private func releaseSlot() {
        running = max(0, running - 1)
        if !waiters.isEmpty {
            let next = waiters.removeFirst()
            next.resume()
        }
    }

    private func loadCacheIfNeeded() {
        guard !loaded else { return }
        loaded = true
        guard let data = try? Data(contentsOf: cacheURL),
              let decoded = try? JSONDecoder().decode([String: WebLinkMetadata].self, from: data) else {
            return
        }
        let now = Date()
        let fresh = decoded.filter { now.timeIntervalSince($0.value.fetchedAt) <= Self.cacheTTL }
        cache = fresh
        order = fresh.sorted { $0.value.fetchedAt < $1.value.fetchedAt }.map(\.key)
    }

    private func store(_ metadata: WebLinkMetadata, for key: String) {
        cache[key] = metadata
        order.removeAll { $0 == key }
        order.append(key)
        while order.count > Self.maxEntries {
            let oldest = order.removeFirst()
            cache.removeValue(forKey: oldest)
        }
        saveTask?.cancel()
        saveTask = Task {
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            self.writeCacheToDisk()
        }
    }

    private func writeCacheToDisk() {
        guard let data = try? JSONEncoder().encode(cache) else { return }
        try? data.write(to: cacheURL, options: .atomic)
    }
}

/// Rich metadata for a Zhihu or external link card embedded inside an answer, article, or pin.
struct ReaderLinkPreview: Equatable {
    var kind: ContentKind
    var title: String
    var excerpt: String
    var author: Author?
    var thumbnailURL: URL?
    var voteCount: Int?
    var commentCount: Int?
    var answerCount: Int?
    var columnTitle: String?
    var sourceLabel: String? = nil
    var faviconURL: URL? = nil
    var customFooterMeta: String? = nil

    /// Extracts a clean opening excerpt and the first content image from Zhihu HTML.
    static func extract(from html: String, maxLength: Int = 160) -> (excerpt: String, thumbnailURL: URL?) {
        guard !html.isEmpty else { return ("", nil) }
        let blocks = ReaderHTMLParser.parse(html)
        let thumbnail = blocks.readerImages.first?.url

        var parts: [String] = []
        var length = 0
        for block in blocks {
            let text: String
            switch block {
            case .paragraph(let runs), .heading(_, let runs), .listItem(_, _, _, let runs):
                text = runs.map(\.plainText).joined()
            case .quote(let inner):
                text = inner.map(\.plainText).joined(separator: " ")
            case .code, .equation, .linkCard, .image, .rule, .video:
                continue
            }
            let cleaned = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            guard !cleaned.isEmpty else { continue }
            parts.append(cleaned)
            length += cleaned.count
            if length >= maxLength { break }
        }

        let joined = parts.joined(separator: " ")
        if joined.count <= maxLength {
            return (joined, thumbnail)
        }
        let end = joined.index(joined.startIndex, offsetBy: maxLength)
        return (String(joined[..<end]).trimmingCharacters(in: .whitespacesAndNewlines) + "…", thumbnail)
    }

    private static func truncateText(_ raw: String, maxLength: Int = 160) -> String {
        let cleaned = raw.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        if cleaned.count <= maxLength { return cleaned }
        let end = cleaned.index(cleaned.startIndex, offsetBy: maxLength)
        return String(cleaned[..<end]).trimmingCharacters(in: .whitespacesAndNewlines) + "…"
    }

    static func from(answer: AnswerDetail, fallbackTitle: String, fallbackImageURL: URL? = nil) -> ReaderLinkPreview {
        let extracted = extract(from: answer.contentHTML)
        let title = answer.questionTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let authorName = answer.author.name.trimmingCharacters(in: .whitespacesAndNewlines)
        return ReaderLinkPreview(
            kind: .answer,
            title: title.isEmpty ? fallbackTitle : title,
            excerpt: extracted.excerpt,
            author: answer.author,
            thumbnailURL: extracted.thumbnailURL ?? fallbackImageURL,
            voteCount: answer.voteCount,
            commentCount: answer.commentCount,
            sourceLabel: authorName.isEmpty ? "知乎回答" : "知乎回答 · \(authorName)"
        )
    }

    static func from(article: ArticleDetail, fallbackTitle: String, fallbackImageURL: URL? = nil) -> ReaderLinkPreview {
        let extracted = extract(from: article.contentHTML)
        let title = article.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let col = article.columnTitle?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return ReaderLinkPreview(
            kind: .article,
            title: title.isEmpty ? fallbackTitle : title,
            excerpt: extracted.excerpt,
            author: article.author,
            thumbnailURL: article.imageURL ?? extracted.thumbnailURL ?? fallbackImageURL,
            voteCount: article.voteCount,
            commentCount: article.commentCount,
            columnTitle: article.columnTitle,
            sourceLabel: col.isEmpty ? "知乎文章" : "专栏 · \(col)"
        )
    }

    static func from(question: QuestionDetail, fallbackTitle: String, fallbackImageURL: URL? = nil) -> ReaderLinkPreview {
        let extracted = extract(from: question.detailHTML)
        let title = question.title.trimmingCharacters(in: .whitespacesAndNewlines)
        return ReaderLinkPreview(
            kind: .question,
            title: title.isEmpty ? fallbackTitle : title,
            excerpt: extracted.excerpt,
            thumbnailURL: extracted.thumbnailURL ?? fallbackImageURL,
            answerCount: question.answerCount,
            sourceLabel: "知乎问题"
        )
    }

    static func from(pin: PinDetail, fallbackTitle: String, fallbackImageURL: URL? = nil) -> ReaderLinkPreview {
        let ownText = truncateText(pin.text)
        let origin = pin.originPin.flatMap { $0.isDeleted ? nil : $0 }
        let originText = origin.map { truncateText($0.text) } ?? ""
        let excerpt: String
        if !ownText.isEmpty {
            excerpt = ownText
        } else if !originText.isEmpty {
            excerpt = originText
        } else if let cardTitle = pin.linkCards.first?.title, !cardTitle.isEmpty {
            excerpt = cardTitle
        } else {
            excerpt = ""
        }

        let authorName = pin.author.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let title: String
        if ownText.isEmpty, let origin, !origin.author.name.isEmpty {
            title = "转发 \(origin.author.name) 的想法"
        } else if !authorName.isEmpty {
            title = "\(authorName) 的想法"
        } else {
            title = fallbackTitle
        }

        let thumbnail = pin.imageURLs.first
            ?? pin.videos.first?.poster
            ?? origin?.imageURLs.first
            ?? origin?.videos.first?.poster
            ?? pin.linkCards.first?.imageURL
            ?? fallbackImageURL

        return ReaderLinkPreview(
            kind: .pin,
            title: title,
            excerpt: excerpt,
            author: pin.author,
            thumbnailURL: thumbnail,
            voteCount: pin.likeCount,
            commentCount: pin.commentCount,
            sourceLabel: authorName.isEmpty ? "知乎想法" : "知乎想法 · \(authorName)"
        )
    }

    static func from(column: ColumnDetail, fallbackTitle: String, fallbackImageURL: URL? = nil) -> ReaderLinkPreview {
        let title = column.title.trimmingCharacters(in: .whitespacesAndNewlines)
        var meta: [String] = []
        if column.itemsCount > 0 { meta.append("\(CountFormat.string(column.itemsCount)) 篇内容") }
        if column.followerCount > 0 { meta.append("\(CountFormat.string(column.followerCount)) 关注") }
        if meta.isEmpty, column.voteupCount > 0 { meta.append("\(CountFormat.string(column.voteupCount)) 赞同") }
        return ReaderLinkPreview(
            kind: .article,
            title: title.isEmpty ? fallbackTitle : title,
            excerpt: truncateText(column.intro),
            author: column.author,
            thumbnailURL: column.imageURL ?? fallbackImageURL,
            sourceLabel: column.isPaid ? "知乎付费专栏" : "知乎专栏",
            customFooterMeta: meta.isEmpty ? nil : meta.joined(separator: " · ")
        )
    }

    static func from(topic: TopicDetail, fallbackTitle: String, fallbackImageURL: URL? = nil) -> ReaderLinkPreview {
        let title = topic.name.trimmingCharacters(in: .whitespacesAndNewlines)
        var meta: [String] = []
        if topic.followerCount > 0 { meta.append("\(CountFormat.string(topic.followerCount)) 关注") }
        if topic.questionCount > 0 { meta.append("\(CountFormat.string(topic.questionCount)) 问题") }
        return ReaderLinkPreview(
            kind: .unknown,
            title: title.isEmpty ? fallbackTitle : title,
            excerpt: truncateText(topic.intro),
            thumbnailURL: topic.avatarURL ?? fallbackImageURL,
            sourceLabel: "知乎话题",
            customFooterMeta: meta.isEmpty ? nil : meta.joined(separator: " · ")
        )
    }

    static func from(person: Person, fallbackTitle: String, fallbackImageURL: URL? = nil) -> ReaderLinkPreview {
        let name = person.name.trimmingCharacters(in: .whitespacesAndNewlines)
        var meta: [String] = []
        if person.answerCount > 0 { meta.append("\(CountFormat.string(person.answerCount)) 回答") }
        if person.followerCount > 0 { meta.append("\(CountFormat.string(person.followerCount)) 关注者") }
        let author = Author(id: person.id, urlToken: person.urlToken, name: name, headline: person.headline, avatarURL: person.avatarURL)
        return ReaderLinkPreview(
            kind: .unknown,
            title: name.isEmpty ? fallbackTitle : name,
            excerpt: truncateText(person.headline),
            author: author,
            thumbnailURL: person.avatarURL ?? fallbackImageURL,
            sourceLabel: "知乎用户",
            customFooterMeta: meta.isEmpty ? nil : meta.joined(separator: " · ")
        )
    }

    static func from(daily: DailyStoryDetail, fallbackTitle: String, fallbackImageURL: URL? = nil) -> ReaderLinkPreview {
        let extracted = extract(from: daily.bodyHTML)
        let title = daily.title.trimmingCharacters(in: .whitespacesAndNewlines)
        return ReaderLinkPreview(
            kind: .daily,
            title: title.isEmpty ? fallbackTitle : title,
            excerpt: extracted.excerpt,
            thumbnailURL: daily.imageURL ?? extracted.thumbnailURL ?? fallbackImageURL,
            sourceLabel: "知乎日报"
        )
    }

    static func from(web: WebLinkMetadata, url: URL, fallbackTitle: String, fallbackImageURL: URL? = nil) -> ReaderLinkPreview {
        let resolvedTitle = web.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let resolvedSite = web.siteName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return ReaderLinkPreview(
            kind: .unknown,
            title: resolvedTitle.isEmpty ? fallbackTitle : resolvedTitle,
            excerpt: web.description ?? "",
            thumbnailURL: web.imageURL ?? fallbackImageURL,
            sourceLabel: resolvedSite.isEmpty ? (url.host ?? url.absoluteString) : resolvedSite,
            faviconURL: web.faviconURL
        )
    }

    /// Compact stats text for the card footer (e.g. "1.2 万 赞同 · 342 评论").
    var footerMeta: String? {
        if let customFooterMeta { return customFooterMeta }
        var parts: [String] = []
        if let votes = voteCount, votes > 0 {
            parts.append("\(CountFormat.string(votes)) 赞同")
        }
        if let answers = answerCount, answers > 0 {
            parts.append("\(CountFormat.string(answers)) 个回答")
        }
        if let comments = commentCount, comments > 0 {
            parts.append("\(CountFormat.string(comments)) 评论")
        }
        if parts.isEmpty, let column = columnTitle, !column.isEmpty {
            parts.append("专栏 · \(column)")
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

/// In-memory cache + in-flight deduplication for embedded Zhihu and external link card previews.
@MainActor
final class ReaderLinkPreviewStore {
    static let shared = ReaderLinkPreviewStore()

    private enum Entry {
        case loaded(ReaderLinkPreview)
        case failed
    }

    private let maxEntries = 200
    private var entries: [String: Entry] = [:]
    private var order: [String] = []
    private var inFlight: [String: Task<ReaderLinkPreview?, Never>] = [:]
    private var waiters: [String: Int] = [:]

    func cached(for url: URL) -> ReaderLinkPreview? {
        let key = WebLinkHTMLMetadataParser.unwrapZhihuRedirect(url).absoluteString
        guard case .loaded(let preview) = entries[key] else { return nil }
        return preview
    }

    func hasAttempted(_ url: URL) -> Bool {
        let key = WebLinkHTMLMetadataParser.unwrapZhihuRedirect(url).absoluteString
        return entries[key] != nil
    }

    func load(url rawURL: URL, fallbackTitle: String, fallbackImageURL: URL? = nil, using service: any ZhihuService) async -> ReaderLinkPreview? {
        let url = WebLinkHTMLMetadataParser.unwrapZhihuRedirect(rawURL)
        let key = url.absoluteString
        if let existing = entries[key] {
            if case .loaded(let preview) = existing { return preview }
            return nil
        }

        let route = ReaderLinkRouter.route(for: url)
        let isZhihuPreview = route.map(Self.supportsPreview) ?? false
        let isExternalPreview = !isZhihuPreview && WebLinkHTMLMetadataParser.isAllowedExternalURL(url)
        guard isZhihuPreview || isExternalPreview else { return nil }

        let task: Task<ReaderLinkPreview?, Never>
        if let running = inFlight[key] {
            task = running
        } else {
            let created = Task<ReaderLinkPreview?, Never> {
                do {
                    if let route, isZhihuPreview {
                        switch route {
                        case .answer(let id):
                            let detail = try await service.answer(id: id)
                            return await Task.detached(priority: .utility) {
                                ReaderLinkPreview.from(answer: detail, fallbackTitle: fallbackTitle, fallbackImageURL: fallbackImageURL)
                            }.value
                        case .article(let id):
                            let detail = try await service.article(id: id)
                            return await Task.detached(priority: .utility) {
                                ReaderLinkPreview.from(article: detail, fallbackTitle: fallbackTitle, fallbackImageURL: fallbackImageURL)
                            }.value
                        case .question(let id):
                            let detail = try await service.question(id: id)
                            return await Task.detached(priority: .utility) {
                                ReaderLinkPreview.from(question: detail, fallbackTitle: fallbackTitle, fallbackImageURL: fallbackImageURL)
                            }.value
                        case .pin(let id):
                            let detail = try await service.pin(id: id)
                            return await Task.detached(priority: .utility) {
                                ReaderLinkPreview.from(pin: detail, fallbackTitle: fallbackTitle, fallbackImageURL: fallbackImageURL)
                            }.value
                        case .column(let id):
                            let detail = try await service.column(id: id)
                            return ReaderLinkPreview.from(column: detail, fallbackTitle: fallbackTitle, fallbackImageURL: fallbackImageURL)
                        case .topic(let id):
                            let detail = try await service.topic(id: id)
                            return ReaderLinkPreview.from(topic: detail, fallbackTitle: fallbackTitle, fallbackImageURL: fallbackImageURL)
                        case .person(let token):
                            let detail = try await service.person(urlToken: token)
                            return ReaderLinkPreview.from(person: detail, fallbackTitle: fallbackTitle, fallbackImageURL: fallbackImageURL)
                        case .daily(let id):
                            let detail = try await service.dailyStory(id: id)
                            return await Task.detached(priority: .utility) {
                                ReaderLinkPreview.from(daily: detail, fallbackTitle: fallbackTitle, fallbackImageURL: fallbackImageURL)
                            }.value
                        default:
                            return nil
                        }
                    } else if let web = await WebLinkMetadataFetcher.shared.fetch(url: url) {
                        return ReaderLinkPreview.from(web: web, url: url, fallbackTitle: fallbackTitle, fallbackImageURL: fallbackImageURL)
                    }
                    return nil
                } catch {
                    return nil
                }
            }
            inFlight[key] = created
            task = created
        }

        waiters[key, default: 0] += 1
        let result = await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            Task { @MainActor [weak self] in
                self?.releaseWaiter(for: key, task: task)
            }
        }
        releaseWaiter(for: key, cancelIfLast: false, task: task)

        if !Task.isCancelled, !task.isCancelled {
            store(result.map(Entry.loaded) ?? .failed, for: key)
        }
        return result
    }

    private func releaseWaiter(for key: String, cancelIfLast: Bool = true, task: Task<ReaderLinkPreview?, Never>) {
        guard let count = waiters[key] else { return }
        if count <= 1 {
            waiters.removeValue(forKey: key)
            if inFlight[key] != nil { inFlight.removeValue(forKey: key) }
            if cancelIfLast { task.cancel() }
        } else {
            waiters[key] = count - 1
        }
    }

    static func supportsPreview(_ route: Route) -> Bool {
        switch route {
        case .answer, .article, .question, .pin, .column, .topic, .person, .daily: true
        default: false
        }
    }

    private func store(_ entry: Entry, for key: String) {
        entries[key] = entry
        order.removeAll { $0 == key }
        order.append(key)
        while order.count > maxEntries {
            let oldest = order.removeFirst()
            entries.removeValue(forKey: oldest)
        }
    }
}

/// Tactile, subtle press feedback for reader cards.
private struct ReaderLinkCardButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.985 : 1)
            .opacity(configuration.isPressed ? 0.88 : 1)
            .animation(.easeOut(duration: 0.14), value: configuration.isPressed)
    }
}

/// Classic WeChat-style share card (Style A) shared by Reader bodies and Pin link cards.
/// Shows title, 2–3 lines of excerpt, optional 64×64 rounded-square thumbnail, thin divider,
/// and compact source footer for both Zhihu content and external web links.
struct ReaderLinkCardView: View {
    var title: String
    var url: URL
    var initialImageURL: URL? = nil
    var theme: ReaderTheme
    var onOpen: () -> Void

    @Environment(\.zhihu) private var zhihu
    @Environment(\.readerExport) private var export
    @Environment(\.displayScale) private var displayScale

    @State private var preview: ReaderLinkPreview?
    @State private var loading = false

    private var resolvedURL: URL { WebLinkHTMLMetadataParser.unwrapZhihuRedirect(url) }
    private var route: Route? { ReaderLinkRouter.route(for: resolvedURL) }

    private var isPreviewable: Bool {
        if let route, ReaderLinkPreviewStore.supportsPreview(route) { return true }
        return WebLinkHTMLMetadataParser.isAllowedExternalURL(resolvedURL)
    }

    private var fallbackSourceLabel: String {
        switch route {
        case .answer: "知乎回答"
        case .article: "知乎文章"
        case .question: "知乎问题"
        case .pin: "知乎想法"
        case .column: "知乎专栏"
        case .topic: "知乎话题"
        case .person: "知乎用户"
        case .daily: "知乎日报"
        default: resolvedURL.host ?? resolvedURL.absoluteString
        }
    }

    private var cardSurface: Color {
        switch theme {
        case .white: Color(hex: 0xF7F7F5)
        case .sepia: Color(hex: 0xECE2CE)
        case .gray: Color.white.opacity(0.065)
        case .black: Color(hex: 0x1A1D23)
        }
    }

    var body: some View {
        let resolved = preview ?? ReaderLinkPreviewStore.shared.cached(for: resolvedURL)
        Group {
            if export != nil {
                cardBody(resolved)
            } else {
                Button(action: onOpen) {
                    cardBody(resolved)
                }
                .buttonStyle(ReaderLinkCardButtonStyle())
                .accessibilityLabel(accessibilityText(resolved))
            }
        }
        .task(id: resolvedURL) {
            guard export == nil, isPreviewable else { return }
            if let cached = ReaderLinkPreviewStore.shared.cached(for: resolvedURL) {
                preview = cached
                return
            }
            guard !ReaderLinkPreviewStore.shared.hasAttempted(resolvedURL) else { return }
            loading = true
            let loaded = await ReaderLinkPreviewStore.shared.load(
                url: resolvedURL,
                fallbackTitle: title,
                fallbackImageURL: initialImageURL,
                using: zhihu
            )
            loading = false
            if let loaded {
                withAnimation(.easeOut(duration: 0.2)) {
                    preview = loaded
                }
            }
        }
    }

    private func cardBody(_ preview: ReaderLinkPreview?) -> some View {
        let displayTitle = {
            let candidate = preview?.title.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return candidate.isEmpty ? title : candidate
        }()
        let excerpt = preview?.excerpt ?? ""
        let thumbnailURL = preview?.thumbnailURL ?? initialImageURL
        let showsThumb = thumbnailURL != nil && export == nil
        let source = {
            let candidate = preview?.sourceLabel?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return candidate.isEmpty ? fallbackSourceLabel : candidate
        }()

        return VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                Text(displayTitle)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(theme.text)
                    .lineSpacing(2.5)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)

                if !excerpt.isEmpty || showsThumb || loading {
                    HStack(alignment: .top, spacing: 12) {
                        Group {
                            if !excerpt.isEmpty {
                                Text(excerpt)
                                    .font(.system(size: 13))
                                    .foregroundStyle(theme.secondary)
                                    .lineSpacing(3)
                                    .lineLimit(3)
                                    .multilineTextAlignment(.leading)
                            } else if loading {
                                VStack(alignment: .leading, spacing: 6) {
                                    RoundedRectangle(cornerRadius: 3)
                                        .fill(theme.hairline.opacity(0.75))
                                        .frame(height: 10)
                                        .frame(maxWidth: 210)
                                    RoundedRectangle(cornerRadius: 3)
                                        .fill(theme.hairline.opacity(0.55))
                                        .frame(height: 10)
                                        .frame(maxWidth: 150)
                                }
                                .padding(.top, 3)
                                .accessibilityHidden(true)
                            } else {
                                Text(resolvedURL.host ?? resolvedURL.absoluteString)
                                    .font(.system(size: 12.5))
                                    .foregroundStyle(theme.secondary.opacity(0.85))
                                    .lineLimit(2)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)

                        if showsThumb, let thumbURL = thumbnailURL {
                            ZhihuImage(url: thumbURL, maxPixel: ZhihuImage.pixels(points: 64, scale: displayScale))
                                .frame(width: 64, height: 64)
                                .background(theme.hairline.opacity(0.35))
                                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .strokeBorder(theme.hairline.opacity(0.75), lineWidth: 0.5)
                                )
                                .accessibilityHidden(true)
                        }
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 12)
            .padding(.bottom, 10)

            Rectangle()
                .fill(theme.hairline.opacity(theme.isDark ? 0.85 : 0.75))
                .frame(height: 0.5)
                .padding(.horizontal, 14)

            HStack(spacing: 6) {
                sourceIcon(preview)
                Text(source)
                    .font(.system(size: 11.5))
                    .foregroundStyle(theme.secondary)
                    .lineLimit(1)
                Spacer(minLength: 6)
                if let meta = preview?.footerMeta {
                    Text(meta)
                        .font(.system(size: 11).monospacedDigit())
                        .foregroundStyle(theme.secondary.opacity(0.85))
                        .lineLimit(1)
                } else if route == nil, export == nil {
                    Image(systemName: "arrow.up.right")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(theme.secondary.opacity(0.7))
                        .accessibilityHidden(true)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(cardSurface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(theme.hairline.opacity(theme.isDark ? 0.9 : 0.85), lineWidth: 0.5)
        )
        .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    @ViewBuilder
    private func sourceIcon(_ preview: ReaderLinkPreview?) -> some View {
        if let author = preview?.author, export == nil {
            AvatarView(author: author, size: 16)
                .overlay(Circle().strokeBorder(theme.hairline.opacity(0.75), lineWidth: 0.5))
        } else if let favicon = preview?.faviconURL, export == nil {
            ZhihuImage(url: favicon, maxPixel: 48)
                .frame(width: 16, height: 16)
                .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
        } else if route != nil {
            Text("知")
                .font(.system(size: 9.5, weight: .bold))
                .foregroundStyle(Palette.onBlue)
                .frame(width: 16, height: 16)
                .background(theme.accent, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                .accessibilityHidden(true)
        } else {
            Image(systemName: "globe")
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(theme.secondary)
                .frame(width: 16, height: 16)
                .accessibilityHidden(true)
        }
    }

    private func accessibilityText(_ preview: ReaderLinkPreview?) -> String {
        guard let preview else { return "链接：\(title)" }
        var parts = [preview.title]
        if let source = preview.sourceLabel, !source.isEmpty { parts.append(source) }
        if !preview.excerpt.isEmpty { parts.append(preview.excerpt) }
        if let meta = preview.footerMeta { parts.append(meta) }
        return parts.joined(separator: "，")
    }
}
