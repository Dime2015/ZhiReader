import XCTest
@testable import ZhiReader

final class ResponseMappingTests: XCTestCase {
    private func json(_ s: String) -> JSONValue { JSONValue(jsonString: s) }

    func testFollowFeedMoments() {
        let page = ZhihuMapper.feedPage(json(Samples.moments), following: true)
        XCTAssertEqual(page.items.count, 2)
        let answer = page.items[0]
        XCTAssertEqual(answer.ref, ContentRef(kind: .answer, id: "1955932881370223981"))
        XCTAssertEqual(answer.id, "3_1786865954680083299_1786858762221_4")
        XCTAssertEqual(answer.title, "周邦彦和姜夔在填词的才情不输于上苏辛，为什么如今其名气与苏辛不可同日而语？")
        XCTAssertEqual(answer.questionID, "421464371")
        XCTAssertEqual(answer.actionText, "赞同了回答")
        XCTAssertEqual(answer.actor?.name, "脱敏用户003")
        XCTAssertEqual(answer.voteCount, 5)
        XCTAssertEqual(answer.date, Date(timeIntervalSince1970: 1786858762))
        XCTAssertFalse(answer.isAd)
        XCTAssertFalse(answer.isPaid)
        XCTAssertEqual(answer.author?.urlToken, "redacted-person-token-002")
        XCTAssertEqual(answer.author?.headline, "脱敏简介")
        XCTAssertEqual(answer.author?.avatarURL?.scheme, "https")
        XCTAssertEqual(answer.author?.avatarURL?.host, "pic.example")
        XCTAssertEqual(answer.actor?.avatarURL?.scheme, "https")
        XCTAssertEqual(answer.commentCount, 1)
        // Content date is the answer's created_time; `date` is the action time.
        XCTAssertEqual(answer.contentDate, Date(timeIntervalSince1970: 1759110738))

        let article = page.items[1]
        XCTAssertEqual(article.ref.kind, .article)
        XCTAssertEqual(article.title, "十多年了，日本女生对中国总不能放弃的事情")
        XCTAssertEqual(article.voteCount, 112)
        XCTAssertEqual(article.commentCount, 34)
        XCTAssertEqual(article.actionText, "赞同了文章")
        XCTAssertEqual(article.author?.headline, "脱敏简介")
        XCTAssertNotNil(article.readMinutes)
        XCTAssertEqual(article.contentDate, Date(timeIntervalSince1970: 1770087956))
        XCTAssertEqual(article.date, Date(timeIntervalSince1970: 1786861154))
        XCTAssertEqual(article.actor?.name, "脱敏用户005")
        XCTAssertNotEqual(article.author?.name, article.actor?.name)
    }

    func testQuestionFeedCard() {
        let page = ZhihuMapper.page(json(Samples.questionFeed), items: json(Samples.questionFeed)["data"].array.compactMap(ZhihuMapper.answerSummary))
        XCTAssertEqual(page.items.count, 1)
        XCTAssertEqual(page.items[0].id, "3383115383")
        XCTAssertEqual(page.items[0].voteCount, 2334)
        XCTAssertEqual(page.items[0].commentCount, 738)
        XCTAssertEqual(page.items[0].author.name, "匿名作者")
        XCTAssertEqual(page.items[0].createdAt, Date(timeIntervalSince1970: 1706728133))
        XCTAssertEqual(page.items[0].author.avatarURL?.scheme, "https")
        XCTAssertTrue(page.items[0].author.avatarURL?.absoluteString.contains("_l.jpg") == true)
        XCTAssertFalse(page.isEnd)
        XCTAssertEqual(page.next?.scheme, "https")
        XCTAssertEqual(page.next?.host, "www.zhihu.com")

        let row = ZhihuMapper.feedItem(target: json(Samples.questionFeed)["data"][0]["target"])
        XCTAssertEqual(row?.title, "程序员未来是不是会大量失业？")
        XCTAssertEqual(row?.questionID, "593275984")
        XCTAssertEqual(row?.commentCount, 738)
        XCTAssertEqual(row?.contentDate, Date(timeIntervalSince1970: 1706728133))
    }

    func testQuestionTargetCountsAndPinDate() {
        let q = ZhihuMapper.feedItem(target: json(#"{"id":"42","type":"question","title":"为什么?","follower_count":1204,"answer_count":318,"created":1700000000}"#))
        XCTAssertEqual(q?.ref.kind, .question)
        XCTAssertEqual(q?.questionFollowerCount, 1204)
        XCTAssertEqual(q?.questionAnswerCount, 318)
        XCTAssertEqual(q?.contentDate, Date(timeIntervalSince1970: 1700000000))
        // Falls back to updated_time when there is no created time.
        let a = ZhihuMapper.feedItem(target: json(#"{"id":"1","type":"answer","question":{"id":"2","title":"Q"},"updated_time":1710000000}"#))
        XCTAssertEqual(a?.contentDate, Date(timeIntervalSince1970: 1710000000))
        let pin = ZhihuMapper.feedItem(target: json(Samples.pin))
        XCTAssertEqual(pin?.contentDate, Date(timeIntervalSince1970: 1786545496))
        XCTAssertEqual(pin?.author?.headline, "脱敏简介")
    }

    func testPersonCover() {
        let with = ZhihuMapper.person(json(#"{"id":"x","url_token":"t","name":"n","headline":"h","avatar_url":"http://pic.example/a_s.jpg","cover_url":"http://pic.example/cover.jpg"}"#))
        XCTAssertEqual(with.coverURL?.absoluteString, "https://pic.example/cover.jpg")
        XCTAssertEqual(with.avatarURL?.absoluteString, "https://pic.example/a_l.jpg")
        let without = ZhihuMapper.person(json(#"{"id":"x","url_token":"t","name":"n","cover_url":""}"#))
        XCTAssertNil(without.coverURL)
    }

    func testPinDetailAndRow() {
        let detail = ZhihuMapper.pin(json(Samples.pin))
        XCTAssertFalse(detail.id.isEmpty)
        XCTAssertEqual(detail.imageURLs.count, 1)
        XCTAssertEqual(detail.imageURLs[0].scheme, "https")
        XCTAssertTrue(detail.text.hasPrefix("很多很多人忽略了极其重要的一点"))
        XCTAssertGreaterThan(detail.likeCount, -1)
        let row = ZhihuMapper.feedItem(target: json(Samples.pin))
        XCTAssertEqual(row?.ref.kind, .pin)
        XCTAssertNotNil(row?.thumbnailURL)
        XCTAssertFalse(row?.title.isEmpty ?? true)
    }

    func testComment() {
        let c = ZhihuMapper.comment(json(Samples.comment))
        XCTAssertEqual(c.id, "11253652875")
        XCTAssertEqual(c.likeCount, 37)
        XCTAssertEqual(c.content, "我不在乎你其它的观点, 但是, 你骂Maven/Gradle的话, 那我们就是朋友.")
        XCTAssertEqual(c.author.name, "脱敏用户001")
        XCTAssertFalse(c.isAuthor)
        XCTAssertEqual(c.childCount, 0)
        XCTAssertNil(c.replyToName)
        XCTAssertEqual(c.createdAt, Date(timeIntervalSince1970: 1754550694))
    }

    func testCommentClosedStopsPaging() {
        let page = ZhihuMapper.commentPage(json(#"{"data":[],"paging":{"is_end":false,"next":"http://www.zhihu.com/x"},"comment_status":{"type":1,"text":"closed"}}"#))
        XCTAssertTrue(page.isEnd)
        XCTAssertNil(page.next)
    }

    func testDaily() {
        let day = ZhihuMapper.dailyDay(json(Samples.daily))
        XCTAssertEqual(day.date, "20260816")
        XCTAssertEqual(day.stories.count, 2)
        XCTAssertEqual(day.stories[0].id, "9791925")
        XCTAssertEqual(day.stories[0].hint, "脱敏作者 · 6 分钟阅读")
        XCTAssertEqual(day.stories[0].imageURL?.host, "picx.zhimg.com")
    }

    func testNotification() {
        let n = ZhihuMapper.notification(json(Samples.notification))
        XCTAssertEqual(n?.id, "message_thread_7812224000")
        XCTAssertEqual(n?.who, "脱敏用户001")
        XCTAssertEqual(n?.isUnread, false)
        XCTAssertTrue(n?.what.contains("邀请你加入") == true)
        XCTAssertEqual(n?.date, Date(timeIntervalSince1970: 1786841762))
    }

    func testAdsAndPaidMarkers() {
        let advert = ZhihuMapper.feedItems(entry: json(#"{"type":"feed_advert","id":"ad1","ad":{"creatives":[{"title":"买买买","description":"d"}]}}"#))
        XCTAssertEqual(advert.count, 1)
        XCTAssertTrue(advert[0].isAd)

        let paid = ZhihuMapper.feedItems(entry: json(#"{"type":"feed","id":"f1","target":{"type":"answer","id":"1","question":{"id":"2","title":"Q"},"voteup_count":1,"paid_info":{"type":"salt","content":"x"}}}"#))
        XCTAssertTrue(paid[0].isPaid)
        let free = ZhihuMapper.feedItems(entry: json(#"{"type":"feed","id":"f2","target":{"type":"answer","id":"1","question":{"id":"2","title":"Q"},"paid_info":{"type":"","content":"","has_purchased":false}}}"#))
        XCTAssertFalse(free[0].isPaid)
        let promo = ZhihuMapper.feedItems(entry: json(#"{"type":"feed","id":"f3","promotion_extra":{"a":1},"target":{"type":"article","id":"3","title":"T","content":"<a href=\"https://mp.weixin.qq.com/s/x\">x</a>"}}"#))
        XCTAssertTrue(promo[0].isAd)
        XCTAssertTrue(promo[0].isPromotion)
    }

    func testSearchHighlightAndPeople() {
        let page = ZhihuMapper.searchPage(json(#"{"data":[{"type":"search_result","index":1,"highlight":{"title":"如何学习<em>Swift</em>语言"},"object":{"type":"answer","id":99,"question":{"name":"如何学习<em>Swift</em>语言"},"excerpt":"abc","voteup_count":7,"author":{"id":"a","name":"n","url_token":"t"}}},{"type":"search_result","index":0,"object":{"type":"people","id":"p","url_token":"tok","name":"<em>张</em>三","headline":"h","follower_count":5}},{"type":"hot_timing"}],"paging":{"is_end":true}}"#))
        XCTAssertEqual(page.items.count, 2)
        guard case .person(let p) = page.items[0] else { return XCTFail("people should sort first by index") }
        XCTAssertEqual(p.name, "张三")
        XCTAssertEqual(p.urlToken, "tok")
        guard case .content(let item, let highlight) = page.items[1] else { return XCTFail() }
        XCTAssertEqual(highlight, "Swift")
        XCTAssertEqual(item.title, "如何学习Swift语言")
        XCTAssertEqual(item.ref, ContentRef(kind: .answer, id: "99"))
        XCTAssertTrue(page.isEnd)
    }

    func testContentLinks() {
        XCTAssertEqual(ContentLinks.ref(fromLink: "zhihu://comment/list/answer/123?anchor_comment_id=9"), ContentRef(kind: .answer, id: "123"))
        XCTAssertEqual(ContentLinks.ref(fromLink: "https://www.zhihu.com/question/1/answer/2"), ContentRef(kind: .answer, id: "2"))
        XCTAssertEqual(ContentLinks.ref(fromLink: "https://zhuanlan.zhihu.com/p/55"), ContentRef(kind: .article, id: "55"))
        XCTAssertEqual(ContentLinks.ref(fromLink: "https://www.zhihu.com/question/77"), ContentRef(kind: .question, id: "77"))
        XCTAssertEqual(ContentLinks.ref(fromLink: "https://api.zhihu.com/answers/5"), ContentRef(kind: .answer, id: "5"))
    }

    func testNextPageRewrite() {
        XCTAssertEqual(ZhihuURL.nextPage("http://www.zhihu.com/api/v4/a?b=1")?.absoluteString, "https://www.zhihu.com/api/v4/a?b=1")
        XCTAssertEqual(ZhihuURL.nextPage("http://172.16.201.121:80/api/v4/topics/1/feeds?offset=20")?.host, "www.zhihu.com")
    }

    // MARK: - Repins, link cards, quotes, unknown blocks & deletion

    func testOriginPinRepinAndTimelineSummary() {
        let payload = #"""
        {
          "id": "9001",
          "type": "pin",
          "source_pin_id": "8001",
          "content": [],
          "author": {"id": "a1", "url_token": "reposter", "name": "王家CFA"},
          "origin_pin": {
            "id": "8001",
            "author": {"id": "a2", "url_token": "orig", "name": "原作者"},
            "content": [
              {"type": "text", "content": "<p>原想法正文第一段</p><p>第二段</p>"},
              {"type": "image", "url": "https://pic1.zhimg.com/orig.jpg", "thumbnail": "https://pic1.zhimg.com/orig_thumb.jpg"}
            ]
          }
        }
        """#
        let detail = ZhihuMapper.pin(json(payload))
        XCTAssertEqual(detail.sourcePinID, "8001")
        XCTAssertTrue(detail.hasRenderableBody)
        XCTAssertFalse(detail.hasUnsupportedContent)
        XCTAssertEqual(detail.originPin?.id, "8001")
        XCTAssertEqual(detail.originPin?.author.name, "原作者")
        XCTAssertEqual(detail.originPin?.text, "原想法正文第一段\n\n第二段")
        XCTAssertEqual(detail.originPin?.imageURLs.count, 1)

        let row = ZhihuMapper.feedItem(target: json(payload))
        XCTAssertEqual(row?.title, "转发 @原作者：原想法正文第一段\n第二段")
        XCTAssertEqual(row?.thumbnailURL?.absoluteString, "https://pic1.zhimg.com/orig_thumb.jpg")
    }

    func testLinkCardQuoteAndOwnTextPins() {
        let linkPayload = #"""
        {
          "id": "9002",
          "type": "pin",
          "author": {"id": "a1", "url_token": "u", "name": "作者"},
          "content": [
            {"type": "link", "title": "深度研报标题", "url": "https://example.com/report", "image_url": "https://pic1.zhimg.com/card.jpg"},
            {"type": "quote", "content": "引用段落"}
          ]
        }
        """#
        let detail = ZhihuMapper.pin(json(linkPayload))
        XCTAssertEqual(detail.linkCards.count, 1)
        XCTAssertEqual(detail.linkCards[0].title, "深度研报标题")
        XCTAssertEqual(detail.linkCards[0].url.absoluteString, "https://example.com/report")
        XCTAssertEqual(detail.text, "引用段落")

        let row = ZhihuMapper.feedItem(target: json(linkPayload))
        XCTAssertEqual(row?.title, "深度研报标题")
        XCTAssertEqual(row?.thumbnailURL?.absoluteString, "https://pic1.zhimg.com/card.jpg")

        let ownTextPayload = #"""
        {
          "id": "9003",
          "type": "pin",
          "author": {"id": "a1", "url_token": "u", "name": "作者"},
          "content": [{"type": "text", "content": "", "own_text": "仅在 own_text 的想法"}]
        }
        """#
        XCTAssertEqual(ZhihuMapper.pin(json(ownTextPayload)).text, "仅在 own_text 的想法")
    }

    func testPinUnknownBlockAndDeletedState() {
        let unknown = ZhihuMapper.pin(json(#"{"id":"1","type":"pin","content":[{"type":"vote","title":"投票"}]}"#))
        XCTAssertTrue(unknown.hasUnsupportedContent)
        XCTAssertEqual(unknown.unsupportedKinds, ["vote"])
        XCTAssertEqual(unknown.text, "投票")

        let deleted = ZhihuMapper.pin(json(#"{"id":"2","type":"pin","is_deleted":true,"content":[]}"#))
        XCTAssertTrue(deleted.isDeleted)
        XCTAssertFalse(deleted.hasRenderableBody)
        XCTAssertEqual(ZhihuMapper.feedItem(target: json(#"{"id":"2","type":"pin","is_deleted":true,"content":[]}"#))?.title, "该想法已被删除")
    }

    // MARK: - Moments pagination & excerpt fallbacks

    func testMomentsPageURLPreservesDesktopAndServerInclude() {
        let first = URL(string: "https://www.zhihu.com/api/v3/moments?limit=10&desktop=true")!
        XCTAssertEqual(LiveZhihuService.momentsPageURL(next: nil, first: first), first)

        let apiNext = URL(string: "https://api.zhihu.com/moments?after_id=123&limit=10")!
        let rewritten = LiveZhihuService.momentsPageURL(next: apiNext, first: first, include: "data[*].excerpt")
        XCTAssertEqual(rewritten.host, "www.zhihu.com")
        XCTAssertEqual(rewritten.path, "/api/v3/moments")
        let comps = URLComponents(url: rewritten, resolvingAgainstBaseURL: false)
        XCTAssertEqual(comps?.queryItems?.first(where: { $0.name == "after_id" })?.value, "123")
        XCTAssertEqual(comps?.queryItems?.first(where: { $0.name == "desktop" })?.value, "true")
        XCTAssertEqual(comps?.queryItems?.first(where: { $0.name == "include" })?.value, "data[*].excerpt")

        let serverInclude = URL(string: "https://www.zhihu.com/api/v3/moments?desktop=true&include=custom_fields&offset=10")!
        let kept = LiveZhihuService.momentsPageURL(next: serverInclude, first: first, include: "fallback_fields")
        let keptComps = URLComponents(url: kept, resolvingAgainstBaseURL: false)
        XCTAssertEqual(keptComps?.queryItems?.filter { $0.name == "desktop" }.count, 1)
        XCTAssertEqual(keptComps?.queryItems?.first(where: { $0.name == "include" })?.value, "custom_fields")
    }

    func testFeedItemExcerptFallbacksAndFeedGroupInheritance() {
        let answerTarget = json(#"""
        {
          "id": "111",
          "type": "answer",
          "question": {"id": "222", "title": "测试问题"},
          "excerpt": "",
          "excerpt_new": "<p>来自 excerpt_new 的摘要</p>",
          "voteup_count": 38,
          "comment_count": 14
        }
        """#)
        let answer = ZhihuMapper.feedItem(target: answerTarget)
        XCTAssertEqual(answer?.excerpt, "来自 excerpt_new 的摘要")

        let previewAnswer = ZhihuMapper.feedItem(target: json(#"{"id":"112","type":"answer","question":{"id":"222","title":"Q"},"preview_text":"预览文本"}"#))
        XCTAssertEqual(previewAnswer?.excerpt, "预览文本")

        let groupEntry = json(#"""
        {
          "type": "feed_group",
          "actors": [{"id": "u1", "url_token": "father", "name": "奥特之父"}],
          "action_text_tpl": "{}赞同了回答",
          "created_time": 1700000000,
          "feeds": [
            {
              "type": "feed",
              "target": {"id": "333", "type": "answer", "question": {"id": "444", "title": "问题"}, "excerpt": "摘要内容"}
            }
          ]
        }
        """#)
        let flattened = ZhihuMapper.feedItems(entry: groupEntry, following: true)
        XCTAssertEqual(flattened.count, 1)
        XCTAssertEqual(flattened[0].actor?.name, "奥特之父")
        XCTAssertEqual(flattened[0].actionText, "赞同了回答")
        XCTAssertEqual(flattened[0].date, Date(timeIntervalSince1970: 1_700_000_000))
    }
}
