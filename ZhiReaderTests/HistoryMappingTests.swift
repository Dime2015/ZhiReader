import XCTest
@testable import ZhiReader

final class HistoryMappingTests: XCTestCase {
    private func json(_ s: String) -> JSONValue { JSONValue(jsonString: s) }

    func testCloudAnswerWithMetricsAndCover() {
        let item = ZhihuMapper.historyItem(json(#"""
        {"cardType":"read_history","data":{
          "header":{"title":"为什么纸质书读起来更容易记住内容？","icon":"x","action":{"type":"link","url":"https://www.zhihu.com/question/1"}},
          "content":{"author_name":"临川","summary":"我自己做过一个很粗糙的对比：\n同一本书","cover_image":"https://pic1.zhimg.com/v2-abc.jpg"},
          "action":{"type":"link","url":"https://www.zhihu.com/question/1/answer/2"},
          "matrix":[{"type":"text","data":{"text":"686 赞同 · 55 评论"}},{"type":"text","data":{"text":"已读 36%"}}],
          "extra":{"content_token":"2","content_type":"answer","read_time":1786858762,"question_token":"1"}}}
        """#))
        XCTAssertEqual(item?.ref, ContentRef(kind: .answer, id: "2"))
        XCTAssertEqual(item?.title, "为什么纸质书读起来更容易记住内容？")
        XCTAssertEqual(item?.authorName, "临川")
        XCTAssertEqual(item?.excerpt, "我自己做过一个很粗糙的对比： 同一本书")
        XCTAssertEqual(item?.thumbnailURL?.absoluteString, "https://pic1.zhimg.com/v2-abc.jpg")
        XCTAssertEqual(item?.metricsText, "686 赞同 · 55 评论")
        XCTAssertEqual(item?.displayMetrics, "686 赞同 · 55 评论")
        XCTAssertEqual(try XCTUnwrap(item?.progress), 0.36, accuracy: 0.0001)
        XCTAssertEqual(item?.readAt, Date(timeIntervalSince1970: 1786858762))
        XCTAssertNil(item?.personToken)
    }

    func testCloudProgressOnlyAndFinished() {
        let partial = HistoryMatrix.parse(["已读 5%"])
        XCTAssertNil(partial.metrics)
        XCTAssertEqual(try XCTUnwrap(partial.progress), 0.05, accuracy: 0.0001)
        let done = HistoryMatrix.parse(["412 回答 · 2.1 万关注", "已读完"])
        XCTAssertEqual(done.metrics, "412 回答 · 2.1 万关注")
        XCTAssertEqual(done.progress, 1)
        XCTAssertNil(HistoryMatrix.parse([]).metrics)
    }

    func testCloudPersonEntry() {
        let item = ZhihuMapper.historyItem(json(#"""
        {"data":{"header":{"title":"某用户","icon":""},"action":{"type":"link","url":"https://www.zhihu.com/people/some-token"},
          "extra":{"content_token":"abc123","content_type":"people","read_time":1700000000,"question_token":""}}}
        """#))
        XCTAssertEqual(item?.personToken, "some-token")
        XCTAssertEqual(item?.badge, .person)
        XCTAssertEqual(item?.route, .person(urlToken: "some-token"))
    }

    func testOldLocalHistoryStillDecodes() throws {
        let old = #"[{"ref":{"kind":"answer","id":"9"},"title":"T","authorName":"A","readAt":700000000}]"#
        let items = try JSONDecoder().decode([HistoryItem].self, from: Data(old.utf8))
        XCTAssertEqual(items.count, 1)
        XCTAssertNil(items[0].excerpt)
        XCTAssertNil(items[0].progress)
        XCTAssertNil(items[0].displayMetrics)
    }

    func testLocalMetricsFromCounts() {
        var item = HistoryItem(ref: ContentRef(kind: .answer, id: "1"), title: "t", authorName: "a", readAt: Date())
        item.voteCount = 2318
        item.commentCount = 186
        XCTAssertEqual(item.displayMetrics, "2,318 赞同 · 186 评论")
    }
}
