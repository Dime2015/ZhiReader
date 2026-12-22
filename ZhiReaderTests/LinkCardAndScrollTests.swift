import UIKit
import XCTest
@testable import ZhiReader

final class LinkCardAndScrollTests: XCTestCase {

    // MARK: - RowVisibilityTracker

    func testTrackerClearsAnchorWhenFirstRowIsVisible() {
        let tracker = RowVisibilityTracker()
        tracker.ids = ["a", "b", "c", "d"]
        tracker.isTracking = true

        var reported: [String?] = []
        tracker.onFirstVisibleChange = { reported.append($0) }

        tracker.appeared("a")
        tracker.appeared("b")
        // Top row is visible -> anchor is nil so restoration stays at top (showing header).
        XCTAssertEqual(reported, [nil])

        tracker.disappeared("a")
        tracker.appeared("c")
        // Scrolled past first row -> saves "b".
        XCTAssertEqual(reported, [nil, "b"])

        tracker.appeared("a")
        // Scrolled back to top -> clears anchor back to nil.
        XCTAssertEqual(reported, [nil, "b", nil])
    }

    func testTrackerIgnoresDisappearCascadeWhenNotTracking() {
        let tracker = RowVisibilityTracker()
        tracker.ids = ["a", "b", "c", "d"]

        var reported: [String?] = []
        tracker.onFirstVisibleChange = { reported.append($0) }

        // User is at top; rows appear while idle.
        tracker.appeared("a")
        tracker.appeared("b")
        tracker.appeared("c")
        XCTAssertTrue(reported.isEmpty)

        // Navigation push tears down cells top-to-bottom while idle (isTracking == false):
        // must NOT overwrite saved position with "b" or "c".
        tracker.disappeared("a")
        tracker.disappeared("b")
        tracker.disappeared("c")
        XCTAssertTrue(reported.isEmpty)
    }

    func testTrackerFlushReportsRestingAnchor() {
        let tracker = RowVisibilityTracker()
        tracker.ids = ["a", "b", "c"]
        var reported: [String?] = []
        tracker.onFirstVisibleChange = { reported.append($0) }

        tracker.appeared("b")
        tracker.appeared("c")
        tracker.flush()
        XCTAssertEqual(reported, ["b"])
    }

    // MARK: - ReaderLinkPreview

    func testExtractExcerptAndFirstImageFromHTML() {
        let html = """
        <p>第一段内容，介绍背景与核心观点。</p>
        <figure><img data-original="https://pic1.zhimg.com/v2-first_r.jpg" src="data:image/svg+xml,..." /></figure>
        <p>第二段补充细节。</p>
        <figure><img src="https://pic2.zhimg.com/v2-second.jpg" /></figure>
        """
        let extracted = ReaderLinkPreview.extract(from: html)
        XCTAssertEqual(extracted.excerpt, "第一段内容，介绍背景与核心观点。 第二段补充细节。")
        XCTAssertEqual(extracted.thumbnailURL?.absoluteString, "https://pic1.zhimg.com/v2-first_r.jpg")
    }

    func testExtractTruncatesLongExcerptAndSkipsCodeAndLinkCards() {
        let longText = String(repeating: "知乎测试文本", count: 40)
        let html = """
        <pre>let x = 1</pre>
        <a class="LinkCard" href="https://example.com" data-text="外链">外链</a>
        <p>\(longText)</p>
        """
        let extracted = ReaderLinkPreview.extract(from: html, maxLength: 30)
        XCTAssertTrue(extracted.excerpt.hasSuffix("…"))
        XCTAssertEqual(extracted.excerpt.count, 31)
        XCTAssertNil(extracted.thumbnailURL)
    }

    func testPreviewFromAnswerUsesQuestionTitleAuthorAndStats() {
        let author = Author(id: "1", urlToken: "alice", name: "Alice", headline: "工程师", avatarURL: URL(string: "https://pic1.zhimg.com/a.jpg"))
        let detail = AnswerDetail(
            id: "99",
            questionID: "10",
            questionTitle: "如何评价某个设计？",
            author: author,
            contentHTML: "<p>核心结论很简单。</p><figure><img src=\"https://pic1.zhimg.com/cover.jpg\" /></figure>",
            voteCount: 12500,
            commentCount: 342
        )
        let preview = ReaderLinkPreview.from(answer: detail, fallbackTitle: "原始链接")
        XCTAssertEqual(preview.kind, .answer)
        XCTAssertEqual(preview.title, "如何评价某个设计？")
        XCTAssertEqual(preview.author?.name, "Alice")
        XCTAssertEqual(preview.excerpt, "核心结论很简单。")
        XCTAssertEqual(preview.thumbnailURL?.absoluteString, "https://pic1.zhimg.com/cover.jpg")
        XCTAssertEqual(preview.footerMeta, "1.3 万 赞同 · 342 评论")
    }

    // MARK: - @Mention parsing in answers, pins & comments

    func testAnswerMentionWithDataHashOnly() {
        let html = #"<p>感谢 <a class="member_mention" data-hash="abc123" data-hovercard="p$b$abc123">@张三</a> 的回答</p>"#
        let blocks = ReaderHTMLParser.parse(html)
        guard case .paragraph(let runs) = blocks.first else { return XCTFail("Expected paragraph") }
        let mention = runs.first {
            if case .text(let text, _) = $0 { return text == "@张三" }
            return false
        }
        guard case .text(_, let style) = mention else { return XCTFail("Expected mention run") }
        XCTAssertEqual(style.link, URL(string: "https://www.zhihu.com/people/abc123"))
    }

    func testAnswerMentionWithZhihuSchemeAndSpan() {
        let html = #"<p><a class="member_mention" href="zhihu://people/li-si">@李四</a> 和 <span class="member_mention" data-hash="hash99">@王五</span></p>"#
        let blocks = ReaderHTMLParser.parse(html)
        guard case .paragraph(let runs) = blocks.first else { return XCTFail("Expected paragraph") }
        let links = runs.compactMap { run -> (String, URL)? in
            if case .text(let text, let style) = run, let url = style.link { return (text, url) }
            return nil
        }
        XCTAssertEqual(links.count, 2)
        XCTAssertEqual(links[0].0, "@李四")
        XCTAssertEqual(links[0].1, URL(string: "https://www.zhihu.com/people/li-si"))
        XCTAssertEqual(links[1].0, "@王五")
        XCTAssertEqual(links[1].1, URL(string: "https://www.zhihu.com/people/hash99"))
    }

    func testPinMapperPreservesMentionsAndLinks() throws {
        let jsonString = """
        {
          "id": "1001",
          "author": { "id": "1", "url_token": "me", "name": "我" },
          "content": [
            {
              "type": "text",
              "content": "<p>同意 <a class=\\"member_mention\\" data-hash=\\"u42\\">@大佬</a> 和 <a href=\\"zhihu://people/bob\\">@Bob</a></p>"
            }
          ]
        }
        """
        let json = try JSONValue(data: Data(jsonString.utf8))
        let pin = ZhihuMapper.pin(json)
        XCTAssertEqual(pin.text, "同意 @大佬 和 @Bob")
        XCTAssertEqual(pin.links, [
            CommentLink(text: "@大佬", url: URL(string: "https://www.zhihu.com/people/u42")!),
            CommentLink(text: "@Bob", url: URL(string: "https://www.zhihu.com/people/bob")!),
        ])
    }

    // MARK: - SelectableRichTextView attributed string formatting

    func testSelectableRichTextParagraphAndLineSpacing() {
        let font = UIFont.systemFont(ofSize: 15)
        let text = "第一段第一行\n第一段第二行\n\n第二段包含 @大佬"
        let url = URL(string: "https://www.zhihu.com/people/u42")!
        let attributed = SelectableRichTextView.buildAttributedString(
            text: text,
            links: [CommentLink(text: "@大佬", url: url)],
            font: font,
            textColor: .label,
            accentColor: .systemBlue,
            lineSpacing: 4,
            paragraphSpacing: 10,
            singleBreakParagraphSpacing: 6,
            rendersEmojis: false
        )

        let ns = attributed.string as NSString
        let line1Style = attributed.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle
        let line2Range = ns.range(of: "第一段第二行")
        let line2Style = attributed.attribute(.paragraphStyle, at: line2Range.location, effectiveRange: nil) as? NSParagraphStyle
        let para2Range = ns.range(of: "第二段")
        let para2Style = attributed.attribute(.paragraphStyle, at: para2Range.location, effectiveRange: nil) as? NSParagraphStyle

        XCTAssertEqual(line1Style?.paragraphSpacing ?? -1, 0, accuracy: 0.01)
        XCTAssertEqual(line2Style?.paragraphSpacing ?? -1, 10, accuracy: 0.01)
        XCTAssertEqual(para2Style?.paragraphSpacing ?? -1, 0, accuracy: 0.01)

        let mentionRange = ns.range(of: "@大佬")
        XCTAssertEqual(attributed.attribute(.link, at: mentionRange.location, effectiveRange: nil) as? URL, url)
    }

    func testSelectableRichTextSingleBreakSpacingAndEmoji() {
        let font = UIFont.systemFont(ofSize: 15)
        let attributed = SelectableRichTextView.buildAttributedString(
            text: "第一行\n第二行[赞同]",
            links: [],
            font: font,
            textColor: .label,
            accentColor: .systemBlue,
            lineSpacing: 4,
            paragraphSpacing: 10,
            singleBreakParagraphSpacing: 6,
            rendersEmojis: true
        )

        let firstStyle = attributed.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle
        XCTAssertEqual(firstStyle?.paragraphSpacing ?? -1, 6, accuracy: 0.01)

        var foundAttachment = false
        attributed.enumerateAttribute(.attachment, in: NSRange(location: 0, length: attributed.length)) { value, _, stop in
            if value is NSTextAttachment {
                foundAttachment = true
                stop.pointee = true
            }
        }
        XCTAssertTrue(foundAttachment)
    }

    // MARK: - ZhihuAppOpener URL scheme mapping

    func testZhihuAppOpenerMappings() {
        XCTAssertEqual(ZhihuAppOpener.appURL(for: ContentRef(kind: .answer, id: "1"))?.absoluteString, "zhihu://answers/1")
        XCTAssertEqual(ZhihuAppOpener.appURL(for: ContentRef(kind: .article, id: "2"))?.absoluteString, "zhihu://articles/2")
        XCTAssertEqual(ZhihuAppOpener.appURL(for: ContentRef(kind: .pin, id: "3"))?.absoluteString, "zhihu://pin/3")
        XCTAssertEqual(ZhihuAppOpener.appURL(for: ContentRef(kind: .question, id: "4"))?.absoluteString, "zhihu://questions/4")
        XCTAssertEqual(ZhihuAppOpener.appURL(for: ContentRef(kind: .video, id: "5"))?.absoluteString, "zhihu://zvideo/5")
        XCTAssertNil(ZhihuAppOpener.appURL(for: ContentRef(kind: .unknown, id: "6")))

        XCTAssertEqual(ZhihuAppOpener.webURL(for: ContentRef(kind: .answer, id: "1"), questionID: "9")?.absoluteString, "https://www.zhihu.com/question/9/answer/1")
        XCTAssertEqual(ZhihuAppOpener.webURL(for: ContentRef(kind: .video, id: "5"))?.absoluteString, "https://www.zhihu.com/zvideo/5")

        XCTAssertEqual(ZhihuAppOpener.appURL(forWebURL: URL(string: "https://www.zhihu.com/people/alice")!)?.absoluteString, "zhihu://people/alice")
        XCTAssertEqual(ZhihuAppOpener.appURL(forWebURL: URL(string: "https://www.zhihu.com/topic/19550517")!)?.absoluteString, "zhihu://topics/19550517")
        XCTAssertEqual(ZhihuAppOpener.appURL(forWebURL: URL(string: "https://zhuanlan.zhihu.com/my-col")!)?.absoluteString, "zhihu://columns/my-col")
        XCTAssertEqual(ZhihuAppOpener.appURL(forWebURL: URL(string: "https://www.zhihu.com/roundtable/abc")!)?.absoluteString, "zhihu://roundtable/abc")
        XCTAssertEqual(ZhihuAppOpener.appURL(forWebURL: URL(string: "https://link.zhihu.com/?target=https%3A//www.zhihu.com/pin/42")!)?.absoluteString, "zhihu://pin/42")
        XCTAssertNil(ZhihuAppOpener.appURL(forWebURL: URL(string: "https://example.com/article")!))
    }

    // MARK: - LinkCard images & external web metadata

    func testHTMLParserCapturesLinkCardDataImageAndNestedImg() {
        let html = """
        <a class="LinkCard" href="https://example.com/a" data-text="外链 A" data-image="https://img.example.com/cover.jpg">外链 A</a>
        <a class="LinkCard" href="https://example.com/b" data-text="外链 B"><img src="https://img.example.com/nested.png" />外链 B</a>
        """
        let blocks = ReaderHTMLParser.parse(html)
        XCTAssertEqual(blocks.count, 2)
        XCTAssertEqual(blocks[0], .linkCard(
            title: "外链 A",
            url: URL(string: "https://example.com/a")!,
            imageURL: URL(string: "https://img.example.com/cover.jpg")
        ))
        XCTAssertEqual(blocks[1], .linkCard(
            title: "外链 B",
            url: URL(string: "https://example.com/b")!,
            imageURL: URL(string: "https://img.example.com/nested.png")
        ))
    }

    func testWebLinkHTMLMetadataParserExtractsOGAndRelativeImage() {
        let base = URL(string: "https://blog.example.com/posts/hello")!
        let html = """
        <!doctype html>
        <html><head>
        <meta property="og:title" content="深入浅出 Swift 并发 &amp; 性能" />
        <meta property="og:description" content="一篇关于 Actor 与结构化并发的实战总结。" />
        <meta property="og:image" content="/assets/thumb.png" />
        <meta property="og:site_name" content="Example Blog" />
        <link rel="apple-touch-icon" href="/icons/apple.png" />
        <title>Fallback Title</title>
        </head><body><p>Body paragraph.</p></body></html>
        """
        let meta = WebLinkHTMLMetadataParser.parse(html: html, baseURL: base)
        XCTAssertEqual(meta?.title, "深入浅出 Swift 并发 & 性能")
        XCTAssertEqual(meta?.description, "一篇关于 Actor 与结构化并发的实战总结。")
        XCTAssertEqual(meta?.imageURL?.absoluteString, "https://blog.example.com/assets/thumb.png")
        XCTAssertEqual(meta?.siteName, "Example Blog")
        XCTAssertEqual(meta?.faviconURL?.absoluteString, "https://blog.example.com/icons/apple.png")
    }

    func testWebLinkHTMLMetadataParserBodyFallbackAndGBK() {
        let base = URL(string: "https://news.example.cn/story")!
        let html = """
        <html><head><meta charset="gbk"><title>中文财经要闻</title></head>
        <body>
        <nav>首页 新闻 体育</nav>
        <script>console.log('ignored');</script>
        <p>这是正文的第一段内容，用于验证在缺少 meta description 时能够自动提取摘要详情。</p>
        </body></html>
        """
        let gbEncoding = String.Encoding(
            rawValue: CFStringConvertEncodingToNSStringEncoding(
                CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)
            )
        )
        let data = html.data(using: gbEncoding)!
        let decoded = WebLinkHTMLMetadataParser.decodeHTML(data, textEncodingName: nil)
        let meta = WebLinkHTMLMetadataParser.parse(html: decoded, baseURL: base)
        XCTAssertEqual(meta?.title, "中文财经要闻")
        XCTAssertEqual(meta?.description, "这是正文的第一段内容，用于验证在缺少 meta description 时能够自动提取摘要详情。")
        XCTAssertNil(meta?.imageURL)
    }

    func testWebLinkHTMLMetadataParserRejectsPrivateHostsAndChallengePages() {
        XCTAssertFalse(WebLinkHTMLMetadataParser.isAllowedExternalURL(URL(string: "http://localhost:8080/a")!))
        XCTAssertFalse(WebLinkHTMLMetadataParser.isAllowedExternalURL(URL(string: "http://127.0.0.1/a")!))
        XCTAssertFalse(WebLinkHTMLMetadataParser.isAllowedExternalURL(URL(string: "http://192.168.1.1/a")!))
        XCTAssertFalse(WebLinkHTMLMetadataParser.isAllowedExternalURL(URL(string: "http://10.0.0.1/a")!))
        XCTAssertFalse(WebLinkHTMLMetadataParser.isAllowedExternalURL(URL(string: "ftp://example.com/file")!))
        XCTAssertTrue(WebLinkHTMLMetadataParser.isAllowedExternalURL(URL(string: "https://www.apple.com/iphone/")!))

        let challenge = "<html><head><title>Just a moment...</title></head><body>Checking browser</body></html>"
        XCTAssertNil(WebLinkHTMLMetadataParser.parse(html: challenge, baseURL: URL(string: "https://blocked.example.com")!))
    }

    func testPreviewFactoriesForPinFallbackColumnTopicPersonDailyAndWeb() {
        let origin = OriginPin(
            id: "o1",
            author: Author(id: "u2", urlToken: "bob", name: "Bob", avatarURL: nil),
            text: "转发的原想法正文内容",
            imageURLs: [URL(string: "https://pic1.zhimg.com/origin.jpg")!]
        )
        let pin = PinDetail(
            id: "p1",
            author: Author(id: "u1", urlToken: "alice", name: "Alice", avatarURL: nil),
            text: "",
            imageURLs: [],
            originPin: origin,
            createdAt: nil,
            likeCount: 12,
            commentCount: 3,
            topics: []
        )
        let pinPreview = ReaderLinkPreview.from(pin: pin, fallbackTitle: "想法")
        XCTAssertEqual(pinPreview.title, "转发 Bob 的想法")
        XCTAssertEqual(pinPreview.excerpt, "转发的原想法正文内容")
        XCTAssertEqual(pinPreview.thumbnailURL?.absoluteString, "https://pic1.zhimg.com/origin.jpg")
        XCTAssertEqual(pinPreview.sourceLabel, "知乎想法 · Alice")

        let col = ColumnDetail(
            id: "c1", title: "工程随笔", intro: "关于架构与性能", imageURL: URL(string: "https://pic1.zhimg.com/col.jpg"),
            author: nil, isPaid: true, itemsCount: 25, followerCount: 1200, voteupCount: 0, purchaseCount: 0, updatedAt: nil
        )
        let colPreview = ReaderLinkPreview.from(column: col, fallbackTitle: "专栏")
        XCTAssertEqual(colPreview.sourceLabel, "知乎付费专栏")
        XCTAssertEqual(colPreview.footerMeta, "25 篇内容 · 1,200 关注")

        let topic = TopicDetail(id: "t1", name: "Swift", intro: "苹果编程语言", avatarURL: nil, followerCount: 5000, questionCount: 800)
        let topicPreview = ReaderLinkPreview.from(topic: topic, fallbackTitle: "话题")
        XCTAssertEqual(topicPreview.sourceLabel, "知乎话题")
        XCTAssertEqual(topicPreview.title, "Swift")
        XCTAssertEqual(topicPreview.excerpt, "苹果编程语言")

        let person = Person(id: "u3", urlToken: "carol", name: "Carol", headline: "iOS 工程师", avatarURL: URL(string: "https://pic1.zhimg.com/c.jpg"), answerCount: 40, followerCount: 900)
        let personPreview = ReaderLinkPreview.from(person: person, fallbackTitle: "用户")
        XCTAssertEqual(personPreview.sourceLabel, "知乎用户")
        XCTAssertEqual(personPreview.title, "Carol")
        XCTAssertEqual(personPreview.footerMeta, "40 回答 · 900 关注者")

        let daily = DailyStoryDetail(id: "d1", title: "瞎扯 · 如何正确地吐槽", bodyHTML: "<p>今日精选合集。</p>", imageURL: URL(string: "https://pic1.zhimg.com/d.jpg"), shareURL: nil)
        let dailyPreview = ReaderLinkPreview.from(daily: daily, fallbackTitle: "日报")
        XCTAssertEqual(dailyPreview.sourceLabel, "知乎日报")
        XCTAssertEqual(dailyPreview.excerpt, "今日精选合集。")

        let web = WebLinkMetadata(title: "Example", description: "Desc", imageURL: nil, siteName: "ExSite", faviconURL: nil, fetchedAt: Date())
        let webPreview = ReaderLinkPreview.from(web: web, url: URL(string: "https://ex.com/x")!, fallbackTitle: "Fallback", fallbackImageURL: URL(string: "https://ex.com/fb.jpg"))
        XCTAssertEqual(webPreview.title, "Example")
        XCTAssertEqual(webPreview.excerpt, "Desc")
        XCTAssertEqual(webPreview.thumbnailURL?.absoluteString, "https://ex.com/fb.jpg")
        XCTAssertEqual(webPreview.sourceLabel, "ExSite")
    }
}
