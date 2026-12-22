import XCTest
@testable import ZhiReader

@MainActor
final class FeedBlockTests: XCTestCase {
    private func item(_ id: String, title: String = "标题", token: String = "moss", topic: FeedTopic? = nil) -> FeedItem {
        var item = FeedItem(id: id, ref: ContentRef(kind: .answer, id: id), title: title)
        item.author = Author(id: token, urlToken: token, name: token.capitalized)
        if let topic { item.topicIDs = [topic.id]; item.primaryTopic = topic }
        return item
    }

    private func makeCoordinator(_ filter: Box, suite: String = UUID().uuidString) -> FeedBlockCoordinator {
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return FeedBlockCoordinator(getFilter: { filter.value }, setFilter: { filter.value = $0 },
                                    defaults: defaults, toastDuration: .seconds(60))
    }

    final class Box { var value = ContentFilter() }

    func testFilterRulesAddRemoveAndDedupe() {
        var filter = ContentFilter()
        XCTAssertTrue(filter.add(.author(token: "moss")))
        XCTAssertFalse(filter.add(.author(token: "moss")))
        XCTAssertTrue(filter.add(.keyword("  考研 ")))
        XCTAssertFalse(filter.add(.keyword("考研")))
        XCTAssertFalse(filter.add(.keyword("   ")))
        XCTAssertTrue(filter.add(.topic(id: "42")))
        XCTAssertEqual(filter.keywords, ["考研"])
        XCTAssertFalse(filter.allows(item("1")))
        filter.remove(.author(token: "moss"))
        filter.remove(.topic(id: "42"))
        XCTAssertTrue(filter.allows(item("1")))
        XCTAssertFalse(filter.allows(item("2", title: "考研经验")))
        filter.remove(.keyword("考研"))
        XCTAssertTrue(filter.allows(item("2", title: "考研经验")))
    }

    func testBlockAuthorHidesAndUndoRestores() {
        let box = Box()
        let c = makeCoordinator(box)
        let a = item("1"), b = item("2", token: "other")
        c.blockAuthor(of: a)
        XCTAssertFalse(c.allows(a))
        XCTAssertTrue(c.allows(b))
        XCTAssertEqual(box.value.blockedUserTokens, ["moss"])
        XCTAssertEqual(c.toast?.message, "已屏蔽 Moss")
        c.undo()
        XCTAssertTrue(c.allows(a))
        XCTAssertTrue(box.value.blockedUserTokens.isEmpty)
        XCTAssertNil(c.toast)
    }

    func testBlockTopicAndKeyword() {
        let box = Box()
        let c = makeCoordinator(box)
        let a = item("1", title: "如何看待 AI", topic: FeedTopic(id: "7", name: "人工智能"))
        c.blockTopic(of: a)
        XCTAssertFalse(c.allows(a))
        XCTAssertEqual(box.value.topicName(for: "7"), "人工智能", "the name is stored so the blocked list can show it")
        c.undo()
        XCTAssertTrue(c.allows(a))
        XCTAssertNil(box.value.topicName(for: "7"), "undo forgets the name together with the rule")
        XCTAssertTrue(box.value.blockedTopicNames.isEmpty)

        c.promptKeyword()
        XCTAssertTrue(c.keywordPromptPresented)
        c.keywordDraft = " AI "
        c.commitKeyword()
        XCTAssertEqual(box.value.keywords, ["AI"])
        XCTAssertFalse(c.allows(a))
        c.undo()
        XCTAssertTrue(box.value.keywords.isEmpty)
        XCTAssertTrue(c.allows(a))
    }

    func testBlockingAlreadyBlockedTopicFillsInMissingName() {
        let box = Box()
        box.value.blockedTopicIDs = ["7"]   // blocked earlier, before names were kept
        let c = makeCoordinator(box)
        let a = item("1", topic: FeedTopic(id: "7", name: "人工智能"))
        c.blockTopic(of: a)
        XCTAssertNil(c.toast, "nothing newly blocked, nothing to announce")
        XCTAssertEqual(box.value.blockedTopicIDs, ["7"])
        XCTAssertEqual(box.value.topicName(for: "7"), "人工智能")
    }

    func testNoticeToastHasNoUndo() {
        let c = makeCoordinator(Box())
        c.notify("刷新失败，请检查网络")
        XCTAssertEqual(c.toast?.message, "刷新失败，请检查网络")
        XCTAssertNil(c.toast?.undo)
        c.undo()   // harmless: just dismisses
        XCTAssertNil(c.toast)
    }

    func testEmptyKeywordAndMissingTopicAreIgnored() {
        let box = Box()
        let c = makeCoordinator(box)
        c.promptKeyword()
        c.keywordDraft = "   "
        c.commitKeyword()
        XCTAssertNil(c.toast)
        c.blockTopic(of: item("1"))
        XCTAssertNil(c.toast)
        XCTAssertEqual(box.value, ContentFilter())
    }

    func testNotInterestedHidesPersistsAndUndoes() {
        let box = Box()
        let suite = UUID().uuidString
        let c = makeCoordinator(box, suite: suite)
        let a = item("1")
        c.notInterested(a)
        XCTAssertFalse(c.allows(a))
        XCTAssertTrue(c.allows(item("2")))
        // A new coordinator over the same defaults still hides it.
        let again = FeedBlockCoordinator(getFilter: { box.value }, setFilter: { box.value = $0 },
                                         defaults: UserDefaults(suiteName: suite)!)
        XCTAssertFalse(again.allows(a))
        c.undo()
        XCTAssertTrue(c.allows(a))
    }

    func testAnonymousAuthorCannotBeBlocked() {
        let box = Box()
        let c = makeCoordinator(box)
        var a = item("1")
        a.author = .anonymous
        XCTAssertNil(c.blockableAuthor(of: a))
        c.blockAuthor(of: a)
        XCTAssertNil(c.toast)
    }
}
