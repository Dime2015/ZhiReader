import XCTest
@testable import ZhiReader

final class ReaderHTMLParserTests: XCTestCase {
    private func text(_ runs: [ReaderInline]) -> String { runs.map(\.plainText).joined() }

    func testParagraphsAndEntities() {
        let blocks = ReaderHTMLParser.parse("<p>A &amp; B &lt;tag&gt; &quot;q&quot; &#8220;中&#x6587;&#8221; &unknown; x</p><p>第二段</p>")
        XCTAssertEqual(blocks.count, 2)
        guard case .paragraph(let runs) = blocks[0] else { return XCTFail("expected paragraph") }
        XCTAssertEqual(text(runs), "A & B <tag> \"q\" “中文” &unknown; x")
    }

    func testNestedBoldAndLink() {
        let blocks = ReaderHTMLParser.parse("<p>前<b>粗<a href=\"//www.zhihu.com/question/1/answer/2\">链<i>接</i></a></b>后</p>")
        guard case .paragraph(let runs) = blocks.first else { return XCTFail("expected paragraph") }
        XCTAssertEqual(runs.count, 5)
        guard case .text("粗", let bold) = runs[1], case .text("链", let link) = runs[2], case .text("接", let both) = runs[3] else {
            return XCTFail("unexpected runs: \(runs)")
        }
        XCTAssertTrue(bold.bold)
        XCTAssertNil(bold.link)
        XCTAssertTrue(link.bold)
        XCTAssertEqual(link.link?.absoluteString, "https://www.zhihu.com/question/1/answer/2")
        XCTAssertTrue(both.italic && both.bold && both.link != nil)
        XCTAssertEqual(ReaderLinkRouter.route(for: link.link!), .answer(id: "2"))
    }

    func testFigureIgnoresNoscriptDuplicateAndPrefersOriginal() {
        let html = """
        <figure data-size="normal"><noscript><img src="https://pic1.zhimg.com/v2-a_720w.jpg" data-rawwidth="1280" data-rawheight="720"></noscript>
        <img src="data:image/svg+xml;utf8,&lt;svg/&gt;" data-rawwidth="1280" data-rawheight="720" data-original="//pic1.zhimg.com/v2-a_r.jpg" data-actualsrc="https://pic1.zhimg.com/v2-a_b.jpg" class="origin_image">
        <figcaption>图一：<b>说明</b></figcaption></figure>
        <figure><img src="data:image/png;base64,xx" data-actualsrc="https://pic2.zhimg.com/v2-b.jpg" data-rawwidth="400" data-rawheight="900"></figure>
        """
        let blocks = ReaderHTMLParser.parse(html)
        XCTAssertEqual(blocks.count, 2)
        guard case .image(let first) = blocks[0], case .image(let second) = blocks[1] else { return XCTFail("expected images") }
        XCTAssertEqual(first.url.absoluteString, "https://pic1.zhimg.com/v2-a_r.jpg")
        XCTAssertEqual(first.width, 1280)
        XCTAssertEqual(first.height, 720)
        XCTAssertEqual(first.caption, "图一：说明")
        XCTAssertTrue(first.isLandscape)
        XCTAssertEqual(second.url.absoluteString, "https://pic2.zhimg.com/v2-b.jpg")
        XCTAssertFalse(second.isLandscape)
        XCTAssertEqual(blocks.readerImages.count, 2)
    }

    func testListsOrderedAndUnordered() {
        let blocks = ReaderHTMLParser.parse("<ul><li>甲</li><li>乙<ol><li>一</li><li>二</li></ol></li></ul><ol start=\"3\"><li><p>三</p></li></ol>")
        XCTAssertEqual(blocks.count, 5)
        XCTAssertEqual(blocks[0], .listItem(ordered: false, number: 1, depth: 0, [.text("甲", ReaderTextStyle())]))
        XCTAssertEqual(blocks[1], .listItem(ordered: false, number: 2, depth: 0, [.text("乙", ReaderTextStyle())]))
        XCTAssertEqual(blocks[2], .listItem(ordered: true, number: 1, depth: 1, [.text("一", ReaderTextStyle())]))
        XCTAssertEqual(blocks[3], .listItem(ordered: true, number: 2, depth: 1, [.text("二", ReaderTextStyle())]))
        XCTAssertEqual(blocks[4], .listItem(ordered: true, number: 3, depth: 0, [.text("三", ReaderTextStyle())]))
    }

    func testHeadingQuoteRuleCode() {
        let html = "<h2>标题</h2><blockquote><p>引用<br>换行</p></blockquote><hr><pre lang=\"swift\"><code>let a = 1 &lt; 2\n  print(a)</code></pre>"
        let blocks = ReaderHTMLParser.parse(html)
        XCTAssertEqual(blocks.count, 4)
        XCTAssertEqual(blocks[0], .heading(level: 2, [.text("标题", ReaderTextStyle())]))
        guard case .quote(let inner) = blocks[1], case .paragraph(let runs) = inner.first else { return XCTFail("expected quote") }
        XCTAssertEqual(runs, [.text("引用", ReaderTextStyle()), .lineBreak, .text("换行", ReaderTextStyle())])
        XCTAssertEqual(blocks[2], .rule)
        XCTAssertEqual(blocks[3], .code("let a = 1 < 2\n  print(a)"))
    }

    func testEquationsAndLinkCard() {
        let html = """
        <p>设 <img eeimg="1" src="//www.zhihu.com/equation?tex=x%5E2" alt="x^2"> 为</p>
        <p><img eeimg="1" src="//www.zhihu.com/equation?tex=E%3Dmc%5E2" alt="E=mc^2"></p>
        <a class="LinkCard" href="https://link.zhihu.com/?target=https%3A//example.com/a" data-text="示例文章"><div>忽略</div></a>
        """
        let blocks = ReaderHTMLParser.parse(html)
        XCTAssertEqual(blocks.count, 3)
        guard case .paragraph(let runs) = blocks[0] else { return XCTFail("expected paragraph") }
        XCTAssertEqual(runs[1], .equation("x^2"))
        XCTAssertEqual(blocks[1], .equation(tex: "E=mc^2"))
        XCTAssertEqual(blocks[2], .linkCard(title: "示例文章", url: URL(string: "https://example.com/a")!))
    }

    func testToleratesBrokenMarkupAndSkipsScripts() {
        let blocks = ReaderHTMLParser.parse("<!-- c --><div><script>var x = '<p>no</p>';</script>裸文本<span>跨<b>标签</span>结束 <p>未闭合")
        XCTAssertEqual(blocks.count, 2)
        XCTAssertEqual(text({ if case .paragraph(let r) = blocks[0] { r } else { [] } }()), "裸文本跨标签结束")
        XCTAssertEqual(text({ if case .paragraph(let r) = blocks[1] { r } else { [] } }()), "未闭合")
    }

    func testLinkRouting() {
        XCTAssertEqual(ReaderLinkRouter.route(for: URL(string: "https://zhuanlan.zhihu.com/p/123")!), .article(id: "123"))
        XCTAssertEqual(ReaderLinkRouter.route(for: URL(string: "https://www.zhihu.com/question/9")!), .question(id: "9"))
        XCTAssertEqual(ReaderLinkRouter.route(for: URL(string: "https://www.zhihu.com/answer/77")!), .answer(id: "77"))
        XCTAssertEqual(ReaderLinkRouter.route(for: URL(string: "https://www.zhihu.com/people/abc")!), .person(urlToken: "abc"))
        XCTAssertEqual(ReaderLinkRouter.route(for: URL(string: "https://www.zhihu.com/pin/5")!), .pin(id: "5"))
        XCTAssertNil(ReaderLinkRouter.route(for: URL(string: "https://example.com/p/1")!))
    }

    func testReadingMinutes() {
        let body = String(repeating: "字", count: 1200)
        XCTAssertEqual(ReaderHTMLParser.parse("<p>\(body)</p>").readingMinutes, 3)
        XCTAssertEqual(ReaderHTMLParser.parse("<p>短</p>").readingMinutes, 1)
    }

    // MARK: Links

    func testOnlyWebHrefsBecomeLinks() {
        XCTAssertNil(ReaderHTMLParser.linkURL("#ref_1_0"))
        XCTAssertNil(ReaderHTMLParser.linkURL("tel:10086"))
        XCTAssertNil(ReaderHTMLParser.linkURL("sms:10086"))
        XCTAssertNil(ReaderHTMLParser.linkURL("zhihu://answers/1"))
        XCTAssertNil(ReaderHTMLParser.linkURL("https://link.zhihu.com/?target=javascript%3Avoid%200"))
        XCTAssertEqual(ReaderHTMLParser.linkURL("/question/1")?.absoluteString, "https://www.zhihu.com/question/1")
        XCTAssertEqual(ReaderHTMLParser.linkURL("question/2")?.absoluteString, "https://www.zhihu.com/question/2")
        XCTAssertEqual(ReaderHTMLParser.linkURL("//zhuanlan.zhihu.com/p/3")?.absoluteString, "https://zhuanlan.zhihu.com/p/3")
        XCTAssertEqual(
            ReaderHTMLParser.linkURL("https://link.zhihu.com/?target=https%3A//example.com/a")?.absoluteString,
            "https://example.com/a"
        )
    }

    func testFragmentHrefIsPlainText() {
        let blocks = ReaderHTMLParser.parse(##"<p>见<a href="#ref_1_0">注一</a></p>"##)
        guard case .paragraph(let runs) = blocks.first else { return XCTFail("expected paragraph") }
        XCTAssertEqual(text(runs), "见注一")
        for case .text(_, let style) in runs { XCTAssertNil(style.link) }
    }

    // MARK: Robustness

    func testCarriageReturnLineFeedCollapses() {
        let blocks = ReaderHTMLParser.parse("<p>甲\r\n乙\r\n\r\n</p><pre>a\r\nb</pre>")
        XCTAssertEqual(blocks.count, 2)
        guard case .paragraph(let runs) = blocks[0] else { return XCTFail("expected paragraph") }
        XCTAssertEqual(text(runs), "甲 乙")
        XCTAssertEqual(blocks[1], .code("a\nb"))
    }

    func testIconClassMatchesWholeClassNamesOnly() {
        let html = """
        <img class="lexicon-figure" src="https://pic1.zhimg.com/v2-a.jpg">
        <img class="icon" src="https://pic1.zhimg.com/v2-b.jpg">
        <img class="small icon" src="https://pic1.zhimg.com/v2-c.jpg">
        """
        let blocks = ReaderHTMLParser.parse(html)
        XCTAssertEqual(blocks.count, 1)
        guard case .image(let image) = blocks.first else { return XCTFail("expected image") }
        XCTAssertEqual(image.url.absoluteString, "https://pic1.zhimg.com/v2-a.jpg")
    }

    func testUnclosedIgnoredElementEndsWithItsBlock() {
        let blocks = ReaderHTMLParser.parse(#"<p>前<iframe src="https://example.com">吞</p><p>后<button>按钮</p><p>末</p>"#)
        XCTAssertEqual(blocks.map { b -> String in if case .paragraph(let r) = b { text(r) } else { "?" } }, ["前", "后", "末"])
    }

    func testUnclosedLinkCardAndPreEndWithTheirBlock() {
        let card = ReaderHTMLParser.parse(#"<p><a class="LinkCard" href="https://example.com/a" data-text="卡片"><span>x</span></p><p>后</p>"#)
        XCTAssertEqual(card.count, 2)
        XCTAssertEqual(card[0], .linkCard(title: "卡片", url: URL(string: "https://example.com/a")!))
        XCTAssertEqual(card[1], .paragraph([.text("后", ReaderTextStyle())]))

        let pre = ReaderHTMLParser.parse("<div><pre>code</div><p>后</p>")
        XCTAssertEqual(pre, [.code("code"), .paragraph([.text("后", ReaderTextStyle())])])
    }

    func testOrphanListItemDoesNotIndentLaterLists() {
        let blocks = ReaderHTMLParser.parse("<li>孤</li><p>段</p><ul><li>甲</li></ul>")
        XCTAssertEqual(blocks, [
            .listItem(ordered: false, number: 1, depth: 0, [.text("孤", ReaderTextStyle())]),
            .paragraph([.text("段", ReaderTextStyle())]),
            .listItem(ordered: false, number: 1, depth: 0, [.text("甲", ReaderTextStyle())]),
        ])
    }

    func testFigureWithoutImageKeepsCaption() {
        let blocks = ReaderHTMLParser.parse("<figure><figcaption>只有说明</figcaption></figure>")
        XCTAssertEqual(blocks, [.paragraph([.text("只有说明", ReaderTextStyle())])])
    }

    func testFigureKeepsDistinctImages() {
        let html = """
        <figure><img src="https://pic1.zhimg.com/v2-a.jpg"><img src="https://pic2.zhimg.com/v2-b.jpg">\
        <img src="https://pic3.zhimg.com/v2-a_r.jpg"><figcaption>两张</figcaption></figure>
        """
        let blocks = ReaderHTMLParser.parse(html)
        XCTAssertEqual(blocks.count, 2)
        guard case .image(let first) = blocks[0], case .image(let second) = blocks[1] else { return XCTFail("expected images") }
        XCTAssertEqual(first.url.absoluteString, "https://pic1.zhimg.com/v2-a.jpg")
        XCTAssertNil(first.caption)
        XCTAssertEqual(second.url.absoluteString, "https://pic2.zhimg.com/v2-b.jpg")
        XCTAssertEqual(second.caption, "两张")
    }

    func testTableRowsAreLinesWithCellSeparators() {
        let html = "<table><tbody><tr><th>名</th><th>值</th></tr><tr><td><p>甲</p></td><td>1</td></tr></tbody></table><p>后</p>"
        let blocks = ReaderHTMLParser.parse(html)
        XCTAssertEqual(blocks.count, 2)
        guard case .paragraph(let runs) = blocks[0] else { return XCTFail("expected paragraph") }
        XCTAssertEqual(text(runs), "名 | 值\n甲 | 1")
        XCTAssertEqual(blocks[1], .paragraph([.text("后", ReaderTextStyle())]))
    }
}
