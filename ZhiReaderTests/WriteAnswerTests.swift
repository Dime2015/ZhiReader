import XCTest
@testable import ZhiReader

final class WriteAnswerTests: XCTestCase {
    private let image = UploadedImage(url: "https://picx.zhimg.com/v2-abc.jpg", rawWidth: 1200, rawHeight: 800,
                                      watermark: true, watermarkURL: "https://picx.zhimg.com/v2-wm.jpg")
    private let imageTag = "<img src=\"https://picx.zhimg.com/v2-abc.jpg\" data-rawwidth=\"1200\" data-rawheight=\"800\""
        + " data-watermark=\"watermark\" data-watermark-src=\"https://picx.zhimg.com/v2-wm.jpg\">"

    private func p(_ text: String) -> AnswerNode { .paragraph([AnswerRun(text: text)]) }

    // MARK: HTML

    func testHTMLParagraphsEscapingAndImages() {
        let nodes: [AnswerNode] = [p("第一段 <b>"), p("   "), p("第二段 & \"结尾\""), .image(image)]
        let html = AnswerHTML.serialize(nodes)
        XCTAssertEqual(html, "<p>第一段 &lt;b&gt;</p><p>第二段 &amp; &quot;结尾&quot;</p>" + imageTag)
        XCTAssertEqual(AnswerHTML.parse(html), [p("第一段 <b>"), p("第二段 & \"结尾\""), .image(image)])
    }

    func testHTMLRoundTripOfEveryFormat() {
        let nodes: [AnswerNode] = [
            .heading([AnswerRun(text: "小标题")]),
            .paragraph([AnswerRun(text: "普通 "), AnswerRun(text: "加粗", bold: true), AnswerRun(text: " 结尾")]),
            .quote([AnswerRun(text: "引用一")]),
            .quote([AnswerRun(text: "引用", bold: true), AnswerRun(text: "二")]),
            .rule,
            .listItem(ordered: true, [AnswerRun(text: "第一")]),
            .listItem(ordered: true, [AnswerRun(text: "第二")]),
            .listItem(ordered: false, [AnswerRun(text: "要点")]),
            .paragraph([
                AnswerRun(text: "见 "),
                AnswerRun(text: "这里", link: "https://example.com/a?b=1&c=2"),
                AnswerRun(text: "，问 "),
                AnswerRun(text: "@张三", link: "https://www.zhihu.com/people/zhang-san", mentionID: "abc123"),
            ]),
            .image(image),
        ]
        let html = AnswerHTML.serialize(nodes)
        XCTAssertEqual(html, "<h2>小标题</h2>"
            + "<p>普通 <b>加粗</b> 结尾</p>"
            + "<blockquote>引用一<br><b>引用</b>二</blockquote>"
            + "<hr>"
            + "<ol><li>第一</li><li>第二</li></ol>"
            + "<ul><li>要点</li></ul>"
            + "<p>见 <a href=\"https://example.com/a?b=1&amp;c=2\">这里</a>，问 "
            + "<a class=\"member_mention\" href=\"https://www.zhihu.com/people/zhang-san\" data-hash=\"abc123\" data-hovercard=\"p$b$abc123\">@张三</a></p>"
            + imageTag)
        XCTAssertEqual(AnswerHTML.parse(html), nodes)
    }

    func testBoldLinkSharesOneAnchorAndHeadingDropsBold() {
        let nodes: [AnswerNode] = [
            .paragraph([AnswerRun(text: "半", link: "https://a.cn"), AnswerRun(text: "粗", bold: true, link: "https://a.cn")]),
            .heading([AnswerRun(text: "题", bold: true)]),
        ]
        XCTAssertEqual(AnswerHTML.serialize(nodes), "<p><a href=\"https://a.cn\">半<b>粗</b></a></p><h2>题</h2>")
    }

    func testParserIsLenientAboutZhihuMarkup() {
        let html = "<p data-pid=\"x\">一<br/>二</p><figure><img src=\"https://p.zhimg.com/a.jpg\" data-rawwidth=\"10\" data-rawheight=\"20\"/></figure>"
            + "<blockquote><p>甲</p><p>乙</p></blockquote><h3>三级</h3><ul>\n<li><strong>粗</strong></li>\n</ul>"
        XCTAssertEqual(AnswerHTML.parse(html), [
            p("一"), p("二"),
            .image(UploadedImage(url: "https://p.zhimg.com/a.jpg", rawWidth: 10, rawHeight: 20)),
            .quote([AnswerRun(text: "甲")]), .quote([AnswerRun(text: "乙")]),
            .heading([AnswerRun(text: "三级")]),
            .listItem(ordered: false, [AnswerRun(text: "粗", bold: true)]),
        ])
    }

    func testCountAndEmptiness() {
        XCTAssertTrue(AnswerHTML.isEmpty([p("  "), .rule]))
        XCTAssertFalse(AnswerHTML.isEmpty([.image(image)]))
        XCTAssertEqual(AnswerHTML.characterCount([p("你好 世界"), .quote([AnswerRun(text: "!")])]), 5)
    }

    // MARK: Attributed text

    func testAttributedTextRoundTrip() {
        let nodes: [AnswerNode] = [
            .heading([AnswerRun(text: "标题")]),
            .paragraph([AnswerRun(text: "甲"), AnswerRun(text: "乙", bold: true)]),
            .quote([AnswerRun(text: "引")]),
            .rule,
            .listItem(ordered: true, [AnswerRun(text: "一")]),
            .listItem(ordered: true, [AnswerRun(text: "二")]),
            .listItem(ordered: false, [AnswerRun(text: "点")]),
            .paragraph([AnswerRun(text: "@李四", link: "https://www.zhihu.com/people/li-si", mentionID: "id9"),
                        AnswerRun(text: " 看 "), AnswerRun(text: "链接", link: "https://example.com")]),
            .image(image),
        ]
        let text = AnswerAttributedText.make(nodes, style: AnswerTextStyle())
        XCTAssertEqual(AnswerAttributedText.nodes(text), nodes)
        // Ordered items are numbered; the picture ends its paragraph.
        let string = text.string as NSString
        let second = string.range(of: "二")
        XCTAssertEqual(text.attribute(.answerListNumber, at: second.location, effectiveRange: nil) as? Int, 2)
        XCTAssertTrue(text.string.hasSuffix("\u{FFFC}\n"))
        XCTAssertEqual(AnswerAttributedText.characterCount(text), AnswerHTML.characterCount(nodes))
    }

    func testNormalizeMakesParagraphsUniformAndLeavesUploadsOut() {
        let style = AnswerTextStyle()
        let text = NSMutableAttributedString(string: "标题\n正文", attributes: style.attributes(.paragraph, bold: false))
        text.addAttribute(.answerBlock, value: AnswerBlockKind.heading.rawValue, range: NSRange(location: 0, length: 1))
        let uploading = AnswerImageAttachment(uploading: UIImage(), jpeg: Data(), width: 10, height: 10)
        text.append(NSAttributedString(string: "\n"))
        text.append(AnswerAttributedText.attachment(uploading, style: style))
        style.normalize(text)
        XCTAssertEqual(AnswerAttributedText.nodes(text), [.heading([AnswerRun(text: "标题")]), p("正文")])
        XCTAssertEqual(AnswerAttributedText.uploadingImages(text).count, 1)
        uploading.finishUpload(image)
        XCTAssertEqual(AnswerAttributedText.nodes(text).last, .image(image))
    }

    // MARK: Drafts

    func testDraftRoundTripMigrationAndClearWhenEmpty() throws {
        let defaults = UserDefaults(suiteName: "WriteAnswerTests")!
        defaults.removePersistentDomain(forName: "WriteAnswerTests")
        var settings = AnswerSettings()
        settings.commentPermission = .followee
        let draft = AnswerDraft.Stored(html: "<h2>草稿</h2>" + imageTag, settings: settings)
        AnswerDraft.save(draft, questionID: "q1", defaults: defaults)
        XCTAssertEqual(AnswerDraft.load(questionID: "q1", defaults: defaults), draft)
        AnswerDraft.save(.init(html: "<p> </p>", settings: settings), questionID: "q1", defaults: defaults)
        XCTAssertNil(AnswerDraft.load(questionID: "q1", defaults: defaults))

        // A draft of the earlier block editor.
        let legacy = #"[{"id":"9C1F1E52-8C5D-4D4B-9B57-1D1C9C6E2B11","content":{"text":{"_0":"第一段\n\n 第二段 "}}},"#
            + #"{"id":"0B9C7C1E-3D37-4E0B-A1F4-6E5A3C2C9D10","content":{"image":{"_0":{"url":"https://picx.zhimg.com/v2-abc.jpg","rawWidth":1200,"rawHeight":800,"watermark":true,"watermarkURL":"https://picx.zhimg.com/v2-wm.jpg"}}}}]"#
        defaults.set(Data(legacy.utf8), forKey: "answerDraft.q2")
        let migrated = try XCTUnwrap(AnswerDraft.load(questionID: "q2", defaults: defaults))
        XCTAssertEqual(migrated.html, "<p>第一段</p><p>第二段</p>" + imageTag)
        XCTAssertEqual(migrated.settings, AnswerSettings())
        XCTAssertNil(defaults.data(forKey: "answerDraft.q2"))
        XCTAssertEqual(AnswerDraft.load(questionID: "q2", defaults: defaults), migrated)
        defaults.removePersistentDomain(forName: "WriteAnswerTests")
    }

    // MARK: Publishing

    func testSettingsPayloadValues() throws {
        var settings = AnswerSettings()
        let draftDefault = LiveZhihuService.answerDraftPayload(html: "<p>x</p>", settings: settings)["settings"] as? [String: Any]
        XCTAssertEqual(draftDefault?["comment_permission"] as? String, "all")
        XCTAssertEqual(draftDefault?["reshipment_settings"] as? String, "allowed")

        settings.commentPermission = .nobody
        settings.forbidReshipment = true
        let draft = LiveZhihuService.answerDraftPayload(html: "<p>x</p>", settings: settings)
        XCTAssertEqual(draft["content"] as? String, "<p>x</p>")
        let draftSettings = try XCTUnwrap(draft["settings"] as? [String: Any])
        XCTAssertEqual(draftSettings["comment_permission"] as? String, "nobody")
        XCTAssertEqual(draftSettings["reshipment_settings"] as? String, "disallowed")
        XCTAssertEqual(draftSettings["disclaimer_type"] as? String, "none")
        XCTAssertEqual(draftSettings["disclaimer_status"] as? String, "close")

        settings.commentPermission = .followee
        let publish = try LiveZhihuService.answerPublishPayload(questionID: "42", html: "<p>x</p>", settings: settings, traceID: "t")
        let data = try XCTUnwrap(publish["data"] as? [String: Any])
        XCTAssertEqual((data["commentsPermission"] as? [String: Any])?["comment_permission"] as? String, "followee")
        XCTAssertEqual((data["reprint"] as? [String: Any])?["reshipment_settings"] as? String, "disallowed")
        XCTAssertEqual((data["creationStatement"] as? [String: Any])?["disclaimer_type"] as? String, "none")
        XCTAssertEqual((data["hybrid"] as? [String: Any])?["html"] as? String, "<p>x</p>")
        let extra = try XCTUnwrap(data["extra_info"] as? [String: Any])
        XCTAssertEqual(extra["question_id"] as? String, "42")
        let business = try JSONValue(data: Data(try XCTUnwrap(extra["pc_business_params"] as? String).utf8))
        XCTAssertEqual(business["comment_permission"].string, "followee")
        XCTAssertEqual(business["reshipment_settings"].string, "disallowed")
        XCTAssertEqual(business["disclaimer_type"].string, "none")
        XCTAssertEqual(business["disclaimer_status"].string, "close")
    }

    func testImageURLNormalisation() {
        XCTAssertEqual(LiveZhihuService.normalizedImageURL("//picx.zhimg.com/v2-abc"), "https://picx.zhimg.com/v2-abc.jpg")
        XCTAssertEqual(LiveZhihuService.normalizedImageURL("https://pic1.zhimg.com/v2-abc.png?source=1"), "https://pic1.zhimg.com/v2-abc.png?source=1")
        XCTAssertEqual(LiveZhihuService.normalizedImageURL("https://pic1.zhimg.com/v2-abc?x=1"), "https://pic1.zhimg.com/v2-abc.jpg?x=1")
    }

    func testPublishResponse() throws {
        let ok = try JSONValue(data: Data(#"{"message":"success","data":{"result":"{\"publish\":{\"id\":\"123456\"}}"}}"#.utf8))
        XCTAssertEqual(try LiveZhihuService.publishedID(from: ok), "123456")
        let dup = try JSONValue(data: Data(#"{"message":"已回答","code":103003}"#.utf8))
        XCTAssertThrowsError(try LiveZhihuService.publishedID(from: dup))
    }
}
