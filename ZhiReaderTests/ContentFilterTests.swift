import XCTest
@testable import ZhiReader

final class ContentFilterTests: XCTestCase {
    private func item(_ id: String = "1", kind: ContentKind = .answer, title: String = "标题", votes: Int = 100) -> FeedItem {
        FeedItem(id: id, ref: ContentRef(kind: kind, id: id), title: title, voteCount: votes)
    }

    func testRegexKeyword() {
        XCTAssertTrue(ContentFilter.matches("/首单.*立减/", in: "首单立刻立减 10 元"))
        XCTAssertFalse(ContentFilter.matches("/首单.*立减/", in: "普通回答"))
    }

    func testRegexKeywordIsCaseInsensitiveLikePlainKeywords() {
        XCTAssertTrue(ContentFilter.matches("/chat ?gpt/", in: "聊聊 ChatGPT 的用法"))
        XCTAssertTrue(ContentFilter.matches("chatgpt", in: "聊聊 ChatGPT 的用法"))
        // Repeated checks hit the compiled-pattern cache and give the same answer.
        XCTAssertTrue(ContentFilter.matches("/chat ?gpt/", in: "CHAT GPT"))
    }

    func testInvalidRegexMatchesNothing() {
        XCTAssertFalse(ContentFilter.matches("/([a-z/", in: "([a-z"))
        XCTAssertFalse(ContentFilter.matches("/([a-z/", in: "anything"))
    }

    func testKeywordMatchesExcerptToo() {
        var filter = ContentFilter()
        filter.keywords = ["/私信/"]
        var row = item()
        row.excerpt = "有需要请私信我"
        XCTAssertFalse(filter.allows(row))
        XCTAssertTrue(filter.allows(item()))
    }

    func testMinVotesAppliesToAnswersOnly() {
        var filter = ContentFilter()
        filter.minVotes = 10
        XCTAssertFalse(filter.allows(item(votes: 9)))
        XCTAssertTrue(filter.allows(item(votes: 10)))
        XCTAssertTrue(filter.allows(item(kind: .article, votes: 0)))
    }

    func testHideSwitches() {
        var ad = item(); ad.isAd = true
        var paid = item(); paid.isPaid = true
        var promo = item(); promo.isPromotion = true
        let video = item(kind: .video)

        let defaults = ContentFilter()
        XCTAssertFalse(defaults.allows(ad))
        XCTAssertFalse(defaults.allows(paid))
        XCTAssertFalse(defaults.allows(promo))
        XCTAssertTrue(defaults.allows(video))

        var off = ContentFilter()
        off.hideAds = false
        off.hidePaid = false
        off.hidePromotion = false
        off.hideVideo = true
        XCTAssertTrue(off.allows(ad))
        XCTAssertTrue(off.allows(paid))
        XCTAssertTrue(off.allows(promo))
        XCTAssertFalse(off.allows(video))
    }

    func testTopicBlockKeepsName() {
        var filter = ContentFilter()
        var row = item()
        row.topicIDs = ["7", "8"]
        XCTAssertTrue(filter.allows(row))

        XCTAssertTrue(filter.blockTopic(id: "8", name: "人工智能"))
        XCTAssertFalse(filter.allows(row))
        XCTAssertEqual(filter.topicName(for: "8"), "人工智能")
        XCTAssertEqual(filter.topicDisplayName(for: "8"), "人工智能")
        XCTAssertFalse(filter.blockTopic(id: "8", name: "AI"), "already blocked")
        XCTAssertEqual(filter.topicName(for: "8"), "AI")

        // Topics blocked without a name (older data, or from the topic page) fall back to the id.
        XCTAssertTrue(filter.add(.topic(id: "9")))
        XCTAssertNil(filter.topicName(for: "9"))
        XCTAssertEqual(filter.topicDisplayName(for: "9"), "话题 9")

        filter.remove(.topic(id: "8"))
        XCTAssertNil(filter.topicName(for: "8"))
        XCTAssertTrue(filter.allows(row))
    }

    func testCanonicalKeywordAddTrimsAndDedupes() {
        var filter = ContentFilter()
        XCTAssertTrue(filter.addKeyword("  AI\n"))
        XCTAssertFalse(filter.addKeyword("ai"))
        XCTAssertFalse(filter.addKeyword(" \n "))
        XCTAssertTrue(filter.addKeyword("/首单.*立减/"))
        XCTAssertEqual(filter.keywords, ["AI", "/首单.*立减/"])
    }

    func testOldJSONMissingKeysKeepsPresentOnes() throws {
        let json = #"{"hideAds":false,"keywords":["考研"],"blockedTopicIDs":["1"],"blockedUserTokens":["moss"]}"#
        let filter = try JSONDecoder().decode(ContentFilter.self, from: Data(json.utf8))
        XCTAssertFalse(filter.hideAds)
        XCTAssertEqual(filter.keywords, ["考研"])
        XCTAssertEqual(filter.blockedTopicIDs, ["1"])
        XCTAssertEqual(filter.blockedUserTokens, ["moss"])
        // Missing keys take their defaults.
        XCTAssertTrue(filter.hidePaid)
        XCTAssertTrue(filter.hidePromotion)
        XCTAssertFalse(filter.hideVideo)
        XCTAssertEqual(filter.minVotes, 0)
        XCTAssertEqual(filter.blockedTopicNames, [:])
    }

    func testFieldWithWrongTypeFallsBackWithoutLosingOthers() throws {
        let json = #"{"minVotes":"lots","keywords":["考研"]}"#
        let filter = try JSONDecoder().decode(ContentFilter.self, from: Data(json.utf8))
        XCTAssertEqual(filter.minVotes, 0)
        XCTAssertEqual(filter.keywords, ["考研"])
    }

    func testRoundTrip() throws {
        var filter = ContentFilter()
        filter.minVotes = 30
        filter.addKeyword("x")
        filter.blockTopic(id: "5", name: "数码")
        filter.add(.author(token: "moss"))
        let decoded = try JSONDecoder().decode(ContentFilter.self, from: JSONEncoder().encode(filter))
        XCTAssertEqual(decoded, filter)
    }
}
