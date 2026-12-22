import XCTest
@testable import ZhiReader

final class MeTests: XCTestCase {
    private func json(_ s: String) -> JSONValue { JSONValue(jsonString: s) }

    func testCountFormat() {
        XCTAssertEqual(MeFormat.count(nil), "–")
        XCTAssertEqual(MeFormat.count(0), "0")
        XCTAssertEqual(MeFormat.count(128), "128")
        XCTAssertEqual(MeFormat.count(3402), "3,402")
        XCTAssertEqual(MeFormat.count(9999), "9,999")
        XCTAssertEqual(MeFormat.count(10_000), "1 万")
        XCTAssertEqual(MeFormat.count(12_345), "1.2 万")
        XCTAssertEqual(MeFormat.count(19_999), "2 万")
        XCTAssertEqual(MeFormat.count(230_000_000), "2.3 亿")
    }

    func testTilesAreTheFourPersonalCategories() {
        XCTAssertEqual(MeFormat.tileCategories, [.comment, .like, .follow, .favorite])
        XCTAssertEqual(MeFormat.tileLabel(.favorite), "收藏了我")
        XCTAssertEqual(MeFormat.tileLabel(.comment), "评论与@")
    }

    func testPersonFollowingCounts() {
        let p = ZhihuMapper.person(json("""
        {"id":"1","url_token":"me","name":"我","follower_count":3402,"following_count":128,"voteup_count":12345,
         "following_question_count":7,"following_topic_count":19,"following_favlists_count":4}
        """))
        XCTAssertEqual(p.followingCount, 128)
        XCTAssertEqual(p.followingQuestionCount, 7)
        XCTAssertEqual(p.followingTopicCount, 19)
        XCTAssertEqual(p.followingCollectionCount, 4)
        let bare = ZhihuMapper.person(json(#"{"id":"2","url_token":"x","name":"x"}"#))
        XCTAssertNil(bare.followingCount)
        XCTAssertNil(bare.followingCollectionCount)
    }

    func testFolloweesMapping() {
        let page = MeMapper.people(json("""
        {"data":[{"id":"a","url_token":"aa","name":"甲","headline":"简介","avatar_url":"https://pic.example/a.jpg"},
                 {"id":"b","url_token":"bb","name":"乙"}],
         "paging":{"is_end":false,"next":"https://www.zhihu.com/api/v4/members/me/followees?offset=20&limit=20"}}
        """))
        XCTAssertEqual(page.items.map(\.urlToken), ["aa", "bb"])
        XCTAssertEqual(page.items[0].headline, "简介")
        XCTAssertFalse(page.isEnd)
        XCTAssertNotNil(page.next)
    }

    func testFollowingQuestionsMapping() {
        let page = MeMapper.questions(json("""
        {"data":[{"id":123,"type":"question","title":"为什么？","created":1760000000,"answer_count":42,"follower_count":9000},
                 {"id":124,"title":""}],
         "paging":{"is_end":true}}
        """))
        XCTAssertEqual(page.items.count, 1)
        let q = page.items[0]
        XCTAssertEqual(q.ref, ContentRef(kind: .question, id: "123"))
        XCTAssertEqual(q.title, "为什么？")
        XCTAssertEqual(q.questionAnswerCount, 42)
        XCTAssertEqual(q.questionFollowerCount, 9000)
        XCTAssertEqual(q.contentDate, Date(timeIntervalSince1970: 1760000000))
        XCTAssertTrue(page.isEnd)
    }

    func testFollowingTopicsMappingWrappedAndBare() {
        let page = MeMapper.topics(json("""
        {"data":[{"contributions_count":3,"topic":{"id":"19550517","name":"互联网","introduction":"互联网话题","avatar_url":"https://pic.example/t.png"}},
                 {"id":"1","name":"心理学","followers_count":100},
                 {"topic":{"id":"","name":""}}],
         "paging":{"is_end":true}}
        """))
        XCTAssertEqual(page.items.map(\.name), ["互联网", "心理学"])
        XCTAssertEqual(page.items[0].id, "19550517")
        XCTAssertEqual(page.items[0].intro, "互联网话题")
        XCTAssertEqual(page.items[1].followerCount, 100)
    }

    func testRecentConversationsNewestTwoWithoutMarketing() {
        func convo(_ id: String, _ kind: ConversationKind, _ t: TimeInterval?) -> Conversation {
            Conversation(id: id, peerID: id, peer: Author(id: id, urlToken: id, name: id), lastMessage: "", date: t.map { Date(timeIntervalSince1970: $0) },
                         unreadCount: 0, kind: kind)
        }
        let center = MessageCenter(unread: [:], conversations: [
            convo("old", .user, 100), convo("ad", .marketing, 900), convo("new", .official, 500), convo("mid", .user, 300), convo("none", .user, nil),
        ])
        XCTAssertEqual(MeMessagesCard.recentConversations(center).map(\.id), ["new", "mid"])
        XCTAssertTrue(MeMessagesCard.recentConversations(nil).isEmpty)
    }
}
