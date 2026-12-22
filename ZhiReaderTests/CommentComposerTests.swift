import XCTest
@testable import ZhiReader

final class CommentComposerTests: XCTestCase {
    func testStickerSegments() {
        XCTAssertEqual(ZhihuEmoji.segments("好[赞同]真的[不存在]"), [.text("好"), .sticker("[赞同]"), .text("真的[不存在]")])
        XCTAssertEqual(ZhihuEmoji.segments("[赞同][赞同]"), [.sticker("[赞同]"), .sticker("[赞同]")])
        XCTAssertEqual(ZhihuEmoji.segments("没有括号"), [.text("没有括号")])
        XCTAssertEqual(ZhihuEmoji.segments("半个[括号"), [.text("半个[括号")])
    }

    func testStickerAfterUnclosedBracket() {
        XCTAssertEqual(ZhihuEmoji.segments("[a[赞同]"), [.text("[a"), .sticker("[赞同]")])
        XCTAssertEqual(ZhihuEmoji.segments("[[赞同]]"), [.text("["), .sticker("[赞同]"), .text("]")])
        XCTAssertEqual(ZhihuEmoji.segments("[不存在][赞同]"), [.text("[不存在]"), .sticker("[赞同]")])
        XCTAssertEqual(ZhihuEmoji.segments("a]b[c"), [.text("a]b[c")])
        XCTAssertEqual(ZhihuEmoji.segments(""), [])
        XCTAssertEqual(ZhihuEmoji.segments("[赞同"), [.text("[赞同")])
    }

    func testDraftRuleAfterSend() {
        XCTAssertEqual(CommentDraftRule.remainder(current: "你好", sent: "你好"), "")
        XCTAssertEqual(CommentDraftRule.remainder(current: "你好，又补充了", sent: "你好"), "，又补充了")
        XCTAssertEqual(CommentDraftRule.remainder(current: "改过了", sent: "你好"), "改过了")
        XCTAssertEqual(CommentDraftRule.remainder(current: "", sent: "你好"), "")
        XCTAssertEqual(CommentDraftRule.remainder(current: "abc", sent: ""), "abc")
    }

    func testEveryStickerHasArtwork() {
        XCTAssertGreaterThan(ZhihuEmoji.all.count, 40)
        for sticker in ZhihuEmoji.all {
            XCTAssertNotNil(ZhihuEmoji.image(for: sticker.code), sticker.code)
        }
    }

    func testCommentHTMLIsEscaped() {
        XCTAssertEqual(LiveZhihuService.escapeCommentHTML("<b>&\"'"), "&lt;b&gt;&amp;&quot;&#39;")
        XCTAssertEqual(LiveZhihuService.escapeCommentHTML("你好[赞同]"), "你好[赞同]")
    }
}
