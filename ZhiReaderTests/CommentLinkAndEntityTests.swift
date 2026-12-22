import XCTest
@testable import ZhiReader

final class CommentLinkAndEntityTests: XCTestCase {
    // MARK: Excerpt entities

    func testNumericEntitiesInExcerpt() {
        XCTAssertEqual(ZhihuMapper.plain("这是准备要提前&#34;自杀&#34;做准备"), "这是准备要提前\"自杀\"做准备")
        XCTAssertEqual(ZhihuMapper.plain("&#x201C;引号&#x201D; &#39;单&#39;"), "\u{201C}引号\u{201D} '单'")
    }

    func testDoubleEscapedEntityInExcerpt() {
        XCTAssertEqual(ZhihuMapper.plain("提前&amp;#34;自杀&amp;#34;"), "提前\"自杀\"")
    }

    func testNamedEntitiesAndTagsStillWork() {
        XCTAssertEqual(ZhihuMapper.plain("<p>a&nbsp;&lt;b&gt; &amp; &ldquo;c&rdquo;&hellip;</p>"), "a <b> & \u{201C}c\u{201D}…")
        XCTAssertEqual(ZhihuMapper.plain("AT&T 和 &unknown; 保留"), "AT&T 和 &unknown; 保留")
    }

    // MARK: Comment links

    func testExternalLinkInComment() {
        let html = #"刷到一条 <a href="https://link.zhihu.com/?target=https%3A//www.bilibili.com/video/BV1xx" class=" wrap external" target="_blank" rel="nofollow noreferrer">黄仁勋突然辞职！</a> 细节"#
        let body = ZhihuMapper.commentBody(html)
        XCTAssertEqual(body.text, "刷到一条 黄仁勋突然辞职！ 细节")
        XCTAssertEqual(body.links, [CommentLink(text: "黄仁勋突然辞职！", url: URL(string: "https://www.bilibili.com/video/BV1xx")!)])
    }

    func testShortenedBareLinkKeepsVisibleText() {
        let html = #"看这个 <a href="https://www.example.com/very/long/path?id=1&amp;b=2" class=" external"><span class="invisible">https://www.</span><span class="visible">example.com/very/long</span><span class="invisible">/path?id=1</span><span class="ellipsis"></span></a>"#
        let body = ZhihuMapper.commentBody(html)
        XCTAssertEqual(body.links.first?.url, URL(string: "https://www.example.com/very/long/path?id=1&b=2"))
        XCTAssertTrue(body.text.contains(body.links.first!.text))
    }

    func testMentionAndUnsafeSchemes() {
        let html = #"<a href="https://www.zhihu.com/people/abc" class="member_mention">@张三</a> 你好 <a href="javascript:alert(1)">点我</a>"#
        let body = ZhihuMapper.commentBody(html)
        XCTAssertEqual(body.text, "@张三 你好 点我")
        XCTAssertEqual(body.links, [CommentLink(text: "@张三", url: URL(string: "https://www.zhihu.com/people/abc")!)])
    }

    func testStickersStillBecomeCodes() {
        let html = #"<a class="comment_sticker" href="https://pic1.zhimg.com/x.png" data-width="" data-height="">[赞同]</a>好"#
        let body = ZhihuMapper.commentBody(html)
        XCTAssertEqual(body.text, "[赞同]好")
        XCTAssertTrue(body.links.isEmpty)
        XCTAssertTrue(ZhihuMapper.commentAttachments(html).images.isEmpty)
    }

    func testCommentPictureAndUnknownStickerBecomeAttachments() {
        let html = #"看图<a class="comment_img" href="https://pic1.zhimg.com/v2-abc.jpg" data-width="1170" data-height="2532">[图片]</a><a class="comment_sticker" href="https://pic2.zhimg.com/v2-xyz.gif" data-width="" data-height="">[新表情]</a>"#
        let parsed = ZhihuMapper.commentAttachments(html)
        XCTAssertEqual(parsed.images, [
            CommentImage(url: URL(string: "https://pic1.zhimg.com/v2-abc.jpg")!, width: 1170, height: 2532),
            CommentImage(url: URL(string: "https://pic2.zhimg.com/v2-xyz.gif")!, width: nil, height: nil, isSticker: true),
        ])
        XCTAssertEqual(ZhihuMapper.commentBody(html).text, "看图")
    }

    // MARK: Short counts

    func testShortCountFormat() {
        XCTAssertEqual(CountFormat.short(0), "0")
        XCTAssertEqual(CountFormat.short(999), "999")
        XCTAssertEqual(CountFormat.short(1_000), "1k")
        XCTAssertEqual(CountFormat.short(1_639), "1.6k")
        XCTAssertEqual(CountFormat.short(9_960), "1w")
        XCTAssertEqual(CountFormat.short(12_345), "1.2w")
        XCTAssertEqual(CountFormat.short(1_284_000), "128w")
        XCTAssertEqual(CountFormat.short(123_000_000), "1.2亿")
    }

    // MARK: Paragraph-preserving HTML parsing

    func testFormattedPlainPreservesParagraphsAndLists() {
        let html = #"<DIV>引语</DIV><P>第一段第一行<br/>第一段第二行</P><p><br></p><p>第二段</p><ul><li>条目一</li><li>条目二</li></ul>"#
        XCTAssertEqual(ZhihuMapper.formattedPlain(html), "引语\n\n第一段第一行\n第一段第二行\n\n第二段\n\n• 条目一\n\n• 条目二")
    }

    func testPinSamplePreservesParagraphBreaks() {
        let detail = ZhihuMapper.pin(JSONValue(jsonString: Samples.pin))
        XCTAssertEqual(
            detail.text,
            "很多很多人忽略了极其重要的一点 |\n\n世界本质是人吃人的\n\n和非洲大草原一样\n\n别无二致\n\n丢掉幻想的人才能生存下来\n\n不相信的人会永远夹在牛角尖中\n\n无限循环"
        )
    }

    func testQuestionDetailRichTextBodyPreservesParagraphsAndLinks() {
        let html = #"<p>第一段背景。</p><p>参考 <a href="https://link.zhihu.com/?target=https%3A//example.com/doc">文档</a>。</p>"#
        let parsed = ZhihuMapper.richTextBody(html, preserveParagraphs: true)
        XCTAssertEqual(parsed.text, "第一段背景。\n\n参考 文档。")
        XCTAssertEqual(parsed.links, [CommentLink(text: "文档", url: URL(string: "https://example.com/doc")!)])
    }
}
