import XCTest
@testable import ZhiReader

final class ReaderBarTests: XCTestCase {
    func testBadgeHasNoSpace() {
        XCTAssertEqual(ReaderBarStyle.badge(65), "65")
        XCTAssertEqual(ReaderBarStyle.badge(2300), "2,300")
        XCTAssertEqual(ReaderBarStyle.badge(21000), "2.1万")
    }

    func testFirstLineAndCleanedExcerpt() {
        XCTAssertEqual(ReaderEndSection.firstLine("\n  \n 封号这件事 \n第二行"), "封号这件事")
        XCTAssertNil(ReaderEndSection.firstLine(" \n "))
        XCTAssertEqual(ReaderEndSection.cleanedExcerpt("\n 第一行 \n\n 第二行 \n 第三行 "), "第一行 第二行 第三行")
        XCTAssertNil(ReaderEndSection.cleanedExcerpt(" \n \t "))
    }

    func testSelectTopCommentsPicksTopThreeAndPreservesTieOrder() {
        let author = Author(id: "u1", urlToken: "u1", name: "用户")
        let make: (String, Int) -> Comment = { id, likes in
            Comment(id: id, author: author, content: id, likeCount: likes)
        }
        let items = [
            make("c1", 12),
            make("c2", 80),
            make("c3", 45),
            make("c4", 80),
            make("c5", 30)
        ]
        XCTAssertEqual(ReaderViewModel.selectTopComments(items).map(\.id), ["c2", "c4", "c3"])
        XCTAssertEqual(ReaderViewModel.selectTopComments([make("only", 5)]).map(\.id), ["only"])
        XCTAssertTrue(ReaderViewModel.selectTopComments([]).isEmpty)
    }

    func testStampMentionsEditOnlyWhenEdited() {
        let created = Date(timeIntervalSince1970: 1_700_000_000)
        var doc = ReaderDocument(
            ref: ContentRef(kind: .answer, id: "1"), title: "t", author: nil, createdAt: created, updatedAt: nil,
            blocks: [], images: [], minutes: 1, voteCount: 0, commentCount: 0, isVoted: false, isFavorited: false
        )
        XCTAssertTrue(ReaderEndSection.stamp(for: doc)!.hasPrefix("发布于 "))
        doc.updatedAt = created.addingTimeInterval(3600)
        doc.ipInfo = "北京"
        let stamp = ReaderEndSection.stamp(for: doc)!
        XCTAssertTrue(stamp.hasPrefix("编辑于 "))
        XCTAssertTrue(stamp.hasSuffix(" · IP 属地 北京"))
        doc.createdAt = nil
        doc.updatedAt = nil
        doc.ipInfo = nil
        XCTAssertNil(ReaderEndSection.stamp(for: doc))
    }

    /// One distance drives everything: floating far from the dock, morphing over the last stretch,
    /// docked once the slot reaches the bar, and floating again when scrolled back up.
    func testBarDocksIntoSlot() {
        let scroll = ReaderScrollModel()
        XCTAssertFalse(scroll.isDocked)
        XCTAssertEqual(scroll.dockProgress, 0)
        scroll.setFloatingBar(minY: 700)
        // Slot not laid out yet / far below: floating, no morph.
        XCTAssertFalse(scroll.isDocked)
        scroll.setDockSlot(minY: 2000)
        XCTAssertFalse(scroll.isDocked)
        XCTAssertEqual(scroll.dockProgress, 0)
        // Halfway through the morph.
        scroll.setDockSlot(minY: 700 + ReaderScrollModel.morphDistance / 2)
        XCTAssertFalse(scroll.isDocked)
        XCTAssertEqual(scroll.dockProgress, 0.5, accuracy: 0.02)
        // Reaches the bar: docked, fully inline.
        scroll.setDockSlot(minY: 700)
        XCTAssertTrue(scroll.isDocked)
        XCTAssertEqual(scroll.dockProgress, 1)
        // Short answer: the slot starts above the floating position.
        scroll.setDockSlot(minY: 420)
        XCTAssertTrue(scroll.isDocked)
        // Scrolling back up past it floats again.
        scroll.setDockSlot(minY: 760)
        XCTAssertFalse(scroll.isDocked)
        XCTAssertEqual(scroll.dockProgress, 0)
        scroll.setDockSlot(minY: 600)
        scroll.reset()
        XCTAssertFalse(scroll.isDocked)
    }
}

@MainActor
final class ReaderViewModelBarTests: XCTestCase {
    private final class Stub: PreviewZhihuService {
        var followCalls: [(String, Bool)] = []
        var failFollow = false
        override func answer(id: String) async throws -> AnswerDetail {
            AnswerDetail(
                id: id, questionID: "q1", questionTitle: "问题", author: Author(id: "a", urlToken: "tok", name: "甲"),
                contentHTML: "<p>正文</p>", voteCount: 1, commentCount: 0, favoriteCount: 7
            )
        }
        override func question(id: String) async throws -> QuestionDetail {
            QuestionDetail(id: id, title: "问题", detailHTML: "", followerCount: 0, answerCount: 3, visitCount: 0, topics: [], isFollowing: false)
        }
        override func questionAnswers(questionID: String, sort: AnswerSort, next: URL?) async throws -> Page<AnswerSummary> {
            let items = ["a1", "a2", "a3"].map {
                AnswerSummary(id: $0, author: Author(id: $0, urlToken: "t\($0)", name: "作者\($0)"), excerpt: "摘要", voteCount: 0, commentCount: 0)
            }
            return Page(items: items, next: nil, isEnd: true)
        }
        override func person(urlToken: String) async throws -> Person {
            Person(id: "p", urlToken: urlToken, name: "甲", headline: "", isFollowing: false)
        }
        override func followPerson(urlToken: String, follow: Bool) async throws {
            if failFollow { throw ZhihuError.notLoggedIn }
            followCalls.append((urlToken, follow))
        }
    }

    private func waitUntil(_ condition: () -> Bool) async {
        for _ in 0..<100 where !condition() { try? await Task.sleep(for: .milliseconds(20)) }
    }

    func testLoadsNextAnswerTotalAndFollowState() async {
        let stub = Stub()
        let model = ReaderViewModel(source: .answer("a1"))
        await model.reload(stub)
        await waitUntil { model.nextState != .unknown && model.followed["tok"] != nil }
        guard case .available(let next) = model.nextState else { return XCTFail("next answer not found: \(model.nextState)") }
        XCTAssertEqual(next.id, "a2")
        XCTAssertEqual(model.answerTotal, 3)
        XCTAssertEqual(model.followed["tok"], false)
        XCTAssertEqual(model.document?.favoriteCount, 7)
    }

    func testLastAnswerHasNoNext() async {
        let model = ReaderViewModel(source: .answer("a3"))
        await model.reload(Stub())
        await waitUntil { model.nextState != .unknown }
        XCTAssertEqual(model.nextState, .none)
    }

    func testFollowIsOptimisticAndRollsBack() async {
        let stub = Stub()
        let model = ReaderViewModel(source: .answer("a1"))
        await model.reload(stub)
        await waitUntil { model.followed["tok"] != nil }
        await model.setFollowing(true, stub)
        XCTAssertEqual(model.followed["tok"], true)
        XCTAssertEqual(stub.followCalls.count, 1)
        stub.failFollow = true
        await model.setFollowing(false, stub)
        XCTAssertEqual(model.followed["tok"], true, "rolled back after the request failed")
        XCTAssertNotNil(model.toast)
    }
}

final class ReaderPaywallGateTests: XCTestCase {
    private let free = "<p>试读部分</p>"
    private let full = "<p>试读部分</p><p>付费正文付费正文</p>"

    func testLockedContentNeverGetsFullHTML() {
        for kind in [PaidAccess.Kind.paid, .paidColumn] {
            let paid = PaidAccess(kind: kind, hasPurchased: false, fullHTML: full)
            let unlocked = ReaderPaywallGate.isUnlocked(paid, cardOwnership: false, isVip: false)
            XCTAssertFalse(unlocked)
            XCTAssertEqual(ReaderPaywallGate.readableHTML(content: free, paid: paid, unlocked: unlocked), free)
            XCTAssertFalse(ReaderPaywallGate.isUnlocked(paid, cardOwnership: nil, isVip: false))
        }
    }

    func testPurchaseUnlocks() {
        let paid = PaidAccess(kind: .paidColumn, hasPurchased: true, fullHTML: full)
        XCTAssertTrue(ReaderPaywallGate.isUnlocked(paid, cardOwnership: nil, isVip: false))
        XCTAssertEqual(ReaderPaywallGate.readableHTML(content: free, paid: paid, unlocked: true), full)
    }

    func testCardOwnershipUnlocks() {
        let paid = PaidAccess(kind: .paidColumn, hasPurchased: false, fullHTML: full)
        XCTAssertTrue(ReaderPaywallGate.isUnlocked(paid, cardOwnership: true, isVip: false))
    }

    func testVipUnlocksOnlyPaidNotPaidColumn() {
        let salt = PaidAccess(kind: .paid, hasPurchased: false, fullHTML: full)
        let column = PaidAccess(kind: .paidColumn, hasPurchased: false, fullHTML: full)
        XCTAssertTrue(ReaderPaywallGate.isUnlocked(salt, cardOwnership: false, isVip: true))
        XCTAssertFalse(ReaderPaywallGate.isUnlocked(column, cardOwnership: false, isVip: true))
        XCTAssertTrue(ReaderPaywallGate.needsVipCheck(salt, cardOwnership: false))
        XCTAssertFalse(ReaderPaywallGate.needsVipCheck(column, cardOwnership: false))
    }

    func testUnlockedKeepsFreePartWhenFullTextIsMissingOrShorter() {
        XCTAssertEqual(ReaderPaywallGate.readableHTML(content: free, paid: PaidAccess(kind: .paid, hasPurchased: true, fullHTML: nil), unlocked: true), free)
        XCTAssertEqual(ReaderPaywallGate.readableHTML(content: full, paid: PaidAccess(kind: .paid, hasPurchased: true, fullHTML: free), unlocked: true), full)
    }
}

@MainActor
final class ReaderViewModelStateTests: XCTestCase {
    private final class Stub: PreviewZhihuService {
        var answerIDs = ["a1", "a2", "a3"]
        var isFavorited = false
        var html = "<p>正文</p>"
        var failAnswer = false
        var failVote = false
        var commentCount = 0
        var stubComments: [Comment] = []
        var failComments = false
        var pageDelay: Duration = .zero
        var pageRequests = 0
        override func answer(id: String) async throws -> AnswerDetail {
            if failAnswer { throw ZhihuError.notLoggedIn }
            return AnswerDetail(
                id: id, questionID: "q1", questionTitle: "问题", author: Author(id: "a", urlToken: "tok", name: "甲"),
                contentHTML: html, voteCount: 10, commentCount: commentCount, isFavorited: isFavorited, favoriteCount: 5
            )
        }
        override func comments(for ref: ContentRef, sort: CommentSort, next: URL?) async throws -> Page<Comment> {
            if failComments { throw ZhihuError.notLoggedIn }
            return Page(items: stubComments, next: nil, isEnd: true)
        }
        override func questionAnswers(questionID: String, sort: AnswerSort, next: URL?) async throws -> Page<AnswerSummary> {
            pageRequests += 1
            if pageDelay > .zero { try await Task.sleep(for: pageDelay) }
            let items = answerIDs.map {
                AnswerSummary(id: $0, author: Author(id: $0, urlToken: "t\($0)", name: "作者\($0)"), excerpt: "摘要", voteCount: 0, commentCount: 0)
            }
            return Page(items: items, next: nil, isEnd: true)
        }
        override func person(urlToken: String) async throws -> Person {
            Person(id: "p", urlToken: urlToken, name: "甲", headline: "", isFollowing: false)
        }
        override func setVote(_ ref: ContentRef, _ value: VoteValue) async throws {
            if failVote { throw ZhihuError.notLoggedIn }
        }
    }

    private func waitUntil(_ condition: () -> Bool) async {
        for _ in 0..<100 where !condition() { try? await Task.sleep(for: .milliseconds(20)) }
    }

    func testRefreshWithNewBlocksBumpsRevisionAndFailedRefreshKeepsDocument() async {
        let stub = Stub()
        let model = ReaderViewModel(source: .answer("a1"))
        await model.reload(stub)
        let first = model.contentRevision
        await model.reload(stub)
        XCTAssertEqual(model.contentRevision, first, "same blocks: the body is not re-rendered")
        stub.html = "<p>正文</p><p>解锁后的全文</p>"
        await model.reload(stub)
        XCTAssertEqual(model.contentRevision, first + 1)
        XCTAssertEqual(model.document?.blocks.count, 2)

        stub.failAnswer = true
        await model.reload(stub)
        XCTAssertNotNil(model.document, "the article stays on screen")
        guard case .loaded = model.phase else { return XCTFail("phase should go back to loaded: \(model.phase)") }
        XCTAssertNotNil(model.toast)
    }

    func testCollectRemovalKeepsStarWhenFavoritedBeforeOpening() async {
        let stub = Stub()
        stub.isFavorited = true
        let model = ReaderViewModel(source: .answer("a1"))
        await model.reload(stub)
        XCTAssertTrue(model.wasFavoritedAtLoad)
        let folder = CollectionFolder(id: "B", title: "B", itemCount: 0, isPublic: true)
        await model.setCollected(folder, collected: true, stub)
        await model.setCollected(folder, collected: false, stub)
        XCTAssertEqual(model.document?.isFavorited, true, "still in the folder it was in before")
        XCTAssertEqual(model.document?.favoriteCount, 5)
    }

    func testCollectCountFollowsThisSessionWhenNotFavoritedBefore() async {
        let stub = Stub()
        let model = ReaderViewModel(source: .answer("a1"))
        await model.reload(stub)
        let folder = CollectionFolder(id: "B", title: "B", itemCount: 0, isPublic: true)
        await model.setCollected(folder, collected: true, stub)
        XCTAssertEqual(model.document?.isFavorited, true)
        XCTAssertEqual(model.document?.favoriteCount, 6)
        await model.setCollected(folder, collected: false, stub)
        XCTAssertEqual(model.document?.isFavorited, false)
        XCTAssertEqual(model.document?.favoriteCount, 5)
    }

    func testFailedVoteRollsBack() async {
        let stub = Stub()
        stub.failVote = true
        let model = ReaderViewModel(source: .answer("a1"))
        await model.reload(stub)
        await model.vote(.up, stub)
        XCTAssertEqual(model.document?.isVoted, false)
        XCTAssertEqual(model.document?.voteCount, 10)
        XCTAssertNotNil(model.toast)
    }

    func testCurrentAnswerNotFoundDoesNotJumpElsewhere() async {
        let stub = Stub()
        stub.answerIDs = ["x1", "x2"]
        let model = ReaderViewModel(source: .answer("a1"))
        await model.reload(stub)
        await waitUntil { model.nextState != .unknown }
        XCTAssertEqual(model.nextState, .none)
        await model.nextAnswer(stub)
        XCTAssertEqual(model.source, .answer("a1"))
        XCTAssertEqual(model.toast, "没有找到下一个回答")
    }

    func testPrefetchAndTapShareOneLookup() async {
        let stub = Stub()
        stub.pageDelay = .milliseconds(150)
        let model = ReaderViewModel(source: .answer("a1"))
        await model.reload(stub)
        // The prefetch started by the load is still waiting for its page.
        try? await Task.sleep(for: .milliseconds(30))
        await model.nextAnswer(stub)
        XCTAssertEqual(model.source, .answer("a2"))
        XCTAssertEqual(stub.pageRequests, 1)
    }

    func testTopCommentsLoadZeroPopulatedFailedAndPosted() async {
        let author = Author(id: "u1", urlToken: "u1", name: "甲")
        let make: (String, Int) -> Comment = { id, likes in
            Comment(id: id, author: author, content: id, likeCount: likes)
        }

        // 0 comments skips network and resolves directly to empty loaded state.
        let zeroStub = Stub()
        zeroStub.commentCount = 0
        let zeroModel = ReaderViewModel(source: .answer("a1"))
        await zeroModel.reload(zeroStub)
        XCTAssertEqual(zeroModel.topCommentsState, .loaded([]))

        // Posting first comment adds it inline immediately.
        let posted = make("new", 0)
        zeroModel.commentPosted(posted, showToast: false)
        XCTAssertEqual(zeroModel.document?.commentCount, 1)
        XCTAssertEqual(zeroModel.topCommentsState, .loaded([posted]))

        // Non-zero comment count picks top 3 sorted by likeCount.
        let listStub = Stub()
        listStub.commentCount = 42
        listStub.stubComments = [make("c1", 5), make("c2", 90), make("c3", 30), make("c4", 120)]
        let listModel = ReaderViewModel(source: .answer("a1"))
        await listModel.reload(listStub)
        await waitUntil {
            if case .loaded = listModel.topCommentsState { return true }
            return false
        }
        guard case .loaded(let loaded) = listModel.topCommentsState else {
            return XCTFail("expected loaded top comments, got \(listModel.topCommentsState)")
        }
        XCTAssertEqual(loaded.map(\.id), ["c4", "c2", "c3"])

        // Failed comment fetch falls back to `.failed`.
        let failStub = Stub()
        failStub.commentCount = 10
        failStub.failComments = true
        let failModel = ReaderViewModel(source: .answer("a1"))
        await failModel.reload(failStub)
        await waitUntil { failModel.topCommentsState == .failed }
        XCTAssertEqual(failModel.topCommentsState, .failed)
    }
}
