import XCTest
@testable import ZhiReader

final class ReaderExportTests: XCTestCase {
    private let url = URL(string: "https://www.zhihu.com/question/1/answer/2")!

    private func date(_ y: Int, _ m: Int, _ d: Int) -> Date {
        Calendar.current.date(from: DateComponents(year: y, month: m, day: d, hour: 12))!
    }

    private func meta(author: String? = "临川", date: Date? = nil, isDaily: Bool = false) -> ReaderExportMeta {
        ReaderExportMeta(title: "标题", author: author, date: date, url: url, isDaily: isDaily)
    }

    private func plain(_ text: String, _ style: ReaderTextStyle = ReaderTextStyle()) -> ReaderInline { .text(text, style) }

    func testPlainTextHeaderAndParagraphs() {
        let blocks: [ReaderBlock] = [.paragraph([plain("第一段")]), .paragraph([plain("第二段")])]
        let text = ReaderExport.plainText(blocks: blocks, meta: meta(date: date(2024, 10, 28)))
        XCTAssertEqual(text, "标题\n作者：临川 · 2024-10-28\nhttps://www.zhihu.com/question/1/answer/2\n\n第一段\n\n第二段")
    }

    func testIPInfoInByline() {
        var info = meta(date: date(2024, 10, 28))
        info.ipInfo = "上海"
        let text = ReaderExport.plainText(blocks: [], meta: info)
        XCTAssertTrue(text.contains("作者：临川 · 2024-10-28 · IP 属地 上海"))
    }

    func testDailyHasNoAuthor() {
        let text = ReaderExport.plainText(blocks: [.paragraph([plain("正文")])], meta: meta(author: nil, isDaily: true))
        XCTAssertTrue(text.hasPrefix("标题\n来源：知乎日报\n"))
    }

    func testHeadingsAndLists() {
        let blocks: [ReaderBlock] = [
            .heading(level: 2, [plain("小节")]),
            .listItem(ordered: false, number: 1, depth: 0, [plain("甲")]),
            .listItem(ordered: false, number: 2, depth: 1, [plain("乙")]),
            .listItem(ordered: true, number: 1, depth: 0, [plain("一")]),
            .listItem(ordered: true, number: 2, depth: 0, [plain("二")]),
        ]
        XCTAssertEqual(ReaderExport.plainBody(blocks), "小节\n\n• 甲\n  • 乙\n1. 一\n2. 二")
        XCTAssertEqual(ReaderExport.markdownBody(blocks), "## 小节\n\n- 甲\n  - 乙\n1. 一\n2. 二")
    }

    func testQuote() {
        let blocks: [ReaderBlock] = [.quote([.paragraph([plain("引用一")]), .paragraph([plain("引用二")])])]
        XCTAssertEqual(ReaderExport.plainBody(blocks), "> 引用一\n>\n> 引用二")
        XCTAssertEqual(ReaderExport.markdownBody(blocks), "> 引用一\n>\n> 引用二")
    }

    func testImageAndCaption() {
        let image = ReaderImage(url: URL(string: "https://pic1.zhimg.com/a.jpg")!, width: 100, height: 100, caption: "说明")
        let bare = ReaderImage(url: URL(string: "https://pic1.zhimg.com/b.jpg")!)
        XCTAssertEqual(ReaderExport.plainBody([.image(image), .image(bare)]), "[图片：说明]\n\n[图片]")
        XCTAssertEqual(
            ReaderExport.markdownBody([.image(image), .image(bare)]),
            "![说明](https://pic1.zhimg.com/a.jpg)\n\n![](https://pic1.zhimg.com/b.jpg)"
        )
    }

    func testInlineStylesAndLinkInMarkdown() {
        let link = URL(string: "https://example.com/x")!
        let runs: [ReaderInline] = [
            plain("前 "),
            plain("粗体 ", ReaderTextStyle(bold: true)),
            plain("斜体", ReaderTextStyle(italic: true)),
            plain("代码", ReaderTextStyle(code: true)),
            plain("链接", ReaderTextStyle(link: link)),
            .lineBreak,
            plain("后"),
        ]
        XCTAssertEqual(ReaderExport.markdownBody([.paragraph(runs)]), "前 **粗体** *斜体*`代码`[链接](https://example.com/x)  \n后")
        XCTAssertEqual(ReaderExport.plainBody([.paragraph(runs)]), "前 粗体 斜体代码链接\n后")
    }

    func testEquations() {
        let blocks: [ReaderBlock] = [.paragraph([plain("公式 "), .equation("a^2"), plain(" 成立")]), .equation(tex: "E=mc^2")]
        XCTAssertEqual(ReaderExport.plainBody(blocks), "公式 $a^2$ 成立\n\n$$E=mc^2$$")
        XCTAssertEqual(ReaderExport.markdownBody(blocks), "公式 $a^2$ 成立\n\n$$E=mc^2$$")
    }

    func testCodeBlockKeptVerbatim() {
        let code = "func f() {\n    return 1\n}\n"
        XCTAssertEqual(ReaderExport.plainBody([.code(code)]), "func f() {\n    return 1\n}")
        XCTAssertEqual(ReaderExport.markdownBody([.code(code)]), "```\nfunc f() {\n    return 1\n}\n```")
        // A fence inside the code needs a longer fence around it.
        XCTAssertEqual(ReaderExport.markdownBody([.code("```\nx\n```")]), "````\n```\nx\n```\n````")
    }

    func testLinkCardAndRule() {
        let card = ReaderBlock.linkCard(title: "文章", url: URL(string: "https://zhuanlan.zhihu.com/p/1")!)
        XCTAssertEqual(ReaderExport.plainBody([card, .rule]), "文章（https://zhuanlan.zhihu.com/p/1）\n\n---")
        XCTAssertEqual(ReaderExport.markdownBody([card]), "[文章](https://zhuanlan.zhihu.com/p/1)")
    }

    func testMarkdownHeader() {
        let md = ReaderExport.markdown(blocks: [.paragraph([plain("正文")])], meta: meta(date: date(2024, 1, 2)))
        XCTAssertEqual(
            md,
            "# 标题\n\n作者：临川 · 2024-01-02  \n来源：[原文链接](https://www.zhihu.com/question/1/answer/2)\n\n正文"
        )
    }

    func testCharacterCount() {
        let blocks: [ReaderBlock] = [.paragraph([plain("你好 世界")]), .quote([.paragraph([plain("引 用")])]), .rule]
        XCTAssertEqual(ReaderExport.characterCount(blocks), 6)
    }

    func testMarkdownEscapesInlineSyntax() {
        let runs: [ReaderInline] = [plain("a*b_c [x] `y` \\")]
        XCTAssertEqual(ReaderExport.markdownBody([.paragraph(runs)]), #"a\*b\_c \[x\] \`y\` \\"#)
        // Plain text stays as written.
        XCTAssertEqual(ReaderExport.plainBody([.paragraph(runs)]), "a*b_c [x] `y` \\")
    }

    func testInlineCodeFenceOutgrowsBackticksInside() {
        let code = ReaderTextStyle(code: true)
        XCTAssertEqual(ReaderExport.markdownBody([.paragraph([plain("a`b", code)])]), "``a`b``")
        XCTAssertEqual(ReaderExport.markdownBody([.paragraph([plain("``x", code)])]), "``` ``x ```")
        // Code is not backslash-escaped.
        XCTAssertEqual(ReaderExport.markdownBody([.paragraph([plain("a*b", code)])]), "`a*b`")
    }

    func testLinkTextWithBracketKeepsLinkIntact() {
        let link = URL(string: "https://example.com/a_(b)")!
        let runs: [ReaderInline] = [plain("见 [1]", ReaderTextStyle(link: link))]
        XCTAssertEqual(ReaderExport.markdownBody([.paragraph(runs)]), #"[见 \[1\]](https://example.com/a_%28b%29)"#)
    }

    func testLineLeadingMarkersAreEscaped() {
        XCTAssertEqual(ReaderExport.markdownBody([.paragraph([plain("# 不是标题")])]), ##"\# 不是标题"##)
        XCTAssertEqual(ReaderExport.markdownBody([.paragraph([plain("1. 不是列表")])]), #"1\. 不是列表"#)
        XCTAssertEqual(ReaderExport.markdownBody([.paragraph([plain("2024年")])]), "2024年")
        XCTAssertEqual(ReaderExport.markdownBody([.paragraph([plain("-5 度")])]), "-5 度")
        let runs: [ReaderInline] = [plain("上"), .lineBreak, plain("- 下"), .lineBreak, plain("> 引")]
        XCTAssertEqual(ReaderExport.markdownBody([.paragraph(runs)]), "上  \n\\- 下  \n\\> 引")
        XCTAssertEqual(
            ReaderExport.markdownBody([.listItem(ordered: false, number: 1, depth: 0, [plain("1. 项")])]),
            #"- 1\. 项"#
        )
    }
}
