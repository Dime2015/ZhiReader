import AVFoundation
import UIKit
import WebKit
import XCTest
@testable import ZhiReader

final class PerformanceAndMotionTests: XCTestCase {

    // MARK: - Image downsampling & cache trim

    func testDecodedSideTallAspectVsCropped() {
        let tallPreserved = ReaderImageLoader.decodedSide(width: 800, height: 4800, maxPixel: 400, preserveTallAspect: true)
        XCTAssertGreaterThan(tallPreserved, 400)

        let tallCropped = ReaderImageLoader.decodedSide(width: 800, height: 4800, maxPixel: 400, preserveTallAspect: false)
        XCTAssertEqual(tallCropped, 400)

        let landscapeCropped = ReaderImageLoader.decodedSide(width: 2400, height: 1200, maxPixel: 400, preserveTallAspect: false)
        XCTAssertEqual(landscapeCropped, 400)

        ReaderImageLoader.clearMemoryCache()
    }

    // MARK: - ReaderScrollModel stored isDocked & quantized progress

    func testReaderScrollModelStoredDockedAndProgressQuantization() {
        let scroll = ReaderScrollModel()
        XCTAssertFalse(scroll.isDocked)
        XCTAssertEqual(scroll.progress, 0)

        scroll.setFloatingBar(minY: 700)
        scroll.setDockSlot(minY: 699)
        XCTAssertTrue(scroll.isDocked)

        scroll.setDockSlot(minY: 710)
        XCTAssertFalse(scroll.isDocked)

        scroll.update(
            from: ReaderScrollMetrics(),
            to: ReaderScrollMetrics(offset: 254, maxOffset: 1000, visibleBottom: 600, contentBottom: 1600, viewportHeight: 600)
        )
        XCTAssertEqual(scroll.progress, 0.25, accuracy: 0.0001)

        scroll.update(
            from: ReaderScrollMetrics(),
            to: ReaderScrollMetrics(offset: 1000, maxOffset: 1000, visibleBottom: 1600, contentBottom: 1600, viewportHeight: 600)
        )
        XCTAssertEqual(scroll.progress, 1.0, accuracy: 0.0001)

        scroll.reset()
        XCTAssertFalse(scroll.isDocked)
        XCTAssertEqual(scroll.progress, 0)
    }

    // MARK: - CompiledFilter equivalence

    func testCompiledFilterMatchesContentFilter() {
        var filter = ContentFilter()
        filter.minVotes = 50
        filter.blockedUserTokens = ["blocked-user"]
        filter.blockedTopicIDs = ["t-spam"]
        filter.keywords = ["推广", "/首单.*立减/"]

        let compiled = CompiledFilter(filter)

        var ok = FeedItem(id: "ok", ref: ContentRef(kind: .answer, id: "ok"), title: "深度技术长文", voteCount: 120)
        ok.author = Author(id: "u1", urlToken: "good-user", name: "甲")
        ok.topicIDs = ["t-swift"]

        var ad = ok
        ad.id = "ad"
        ad.isAd = true

        var lowVotes = ok
        lowVotes.id = "low"
        lowVotes.voteCount = 12

        var blockedAuthor = ok
        blockedAuthor.id = "author"
        blockedAuthor.author = Author(id: "u2", urlToken: "blocked-user", name: "乙")

        var blockedTopic = ok
        blockedTopic.id = "topic"
        blockedTopic.topicIDs = ["t-swift", "t-spam"]

        var plainKeyword = ok
        plainKeyword.id = "kw"
        plainKeyword.excerpt = "这是一条 推广 内容"

        var regexKeyword = ok
        regexKeyword.id = "regex"
        regexKeyword.title = "点击首单立减"

        for sample in [ok, ad, lowVotes, blockedAuthor, blockedTopic, plainKeyword, regexKeyword] {
            XCTAssertEqual(compiled.allows(sample), filter.allows(sample), "Mismatch for \(sample.id)")
        }
        XCTAssertTrue(compiled.allows(ok))
        XCTAssertFalse(compiled.allows(ad))
        XCTAssertFalse(compiled.allows(lowVotes))
        XCTAssertFalse(compiled.allows(blockedAuthor))
        XCTAssertFalse(compiled.allows(blockedTopic))
        XCTAssertFalse(compiled.allows(plainKeyword))
        XCTAssertFalse(compiled.allows(regexKeyword))
    }

    // MARK: - CommentLikeStore per-cell isolation & rollback

    @MainActor
    func testCommentLikeStorePerCellIsolationAndRollback() async {
        final class LikeServiceStub: PreviewZhihuService {
            var shouldFail = false
            override func setCommentLiked(_ commentID: String, liked: Bool) async throws {
                try? await Task.sleep(for: .milliseconds(30))
                if shouldFail {
                    throw ZhihuError.notLoggedIn
                }
            }
        }

        let service = LikeServiceStub()
        let store = CommentLikeStore()
        let author = Author(id: "u1", urlToken: "u1", name: "测试")
        let commentA = Comment(id: "cA", author: author, content: "A", likeCount: 10, isLiked: false)
        let commentB = Comment(id: "cB", author: author, content: "B", likeCount: 20, isLiked: true)

        store.toggle(commentA, using: service)
        XCTAssertEqual(store.state(for: commentA), .init(liked: true, count: 11))
        XCTAssertEqual(store.state(for: commentB), .init(liked: true, count: 20))

        try? await Task.sleep(for: .milliseconds(80))
        XCTAssertEqual(store.state(for: commentA), .init(liked: true, count: 11))

        service.shouldFail = true
        store.toggle(commentA, using: service)
        XCTAssertEqual(store.state(for: commentA), .init(liked: false, count: 10))
        try? await Task.sleep(for: .milliseconds(80))
        // Failed un-like rolls back A cleanly without affecting B.
        XCTAssertEqual(store.state(for: commentA), .init(liked: true, count: 11))
        XCTAssertEqual(store.state(for: commentB), .init(liked: true, count: 20))
    }

    // MARK: - AnswerDraft file-backed persistence & migration

    func testAnswerDraftFileStorageAndMigration() throws {
        let suiteName = "ZhiReader.DraftTest.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("DraftFiles-\(UUID().uuidString)", isDirectory: true)
        defer {
            defaults.removePersistentDomain(forName: suiteName)
            try? FileManager.default.removeItem(at: tempDir)
        }

        let draft = AnswerDraft.Stored(html: "<p>测试草稿内容</p>", settings: AnswerSettings())
        AnswerDraft.save(draft, questionID: "q-file", account: "acc1", isEmpty: false, defaults: defaults, directory: tempDir)
        AnswerDraft.flush()

        // Stored as file on disk, not inside UserDefaults.
        let key = AnswerDraft.key("q-file", account: "acc1")
        XCTAssertNil(defaults.data(forKey: key))
        XCTAssertEqual(AnswerDraft.load(questionID: "q-file", account: "acc1", defaults: defaults, directory: tempDir), draft)

        // Pre-existing shared UserDefaults entry migrates cleanly into the file store.
        let sharedDraft = AnswerDraft.Stored(html: "<p>旧默认迁移</p>", settings: AnswerSettings())
        let sharedKey = AnswerDraft.key("q-migrate")
        defaults.set(try JSONEncoder().encode(sharedDraft), forKey: sharedKey)
        let migrated = AnswerDraft.load(questionID: "q-migrate", account: "acc1", defaults: defaults, directory: tempDir)
        AnswerDraft.flush()
        XCTAssertEqual(migrated, sharedDraft)
        XCTAssertNil(defaults.data(forKey: sharedKey))

        AnswerDraft.clear(questionID: "q-file", account: "acc1", defaults: defaults, directory: tempDir)
        AnswerDraft.flush()
        XCTAssertNil(AnswerDraft.load(questionID: "q-file", account: "acc1", defaults: defaults, directory: tempDir))

        AnswerDraft.removeAll(defaults: defaults, directory: tempDir)
        AnswerDraft.flush()
        XCTAssertNil(AnswerDraft.load(questionID: "q-migrate", account: "acc1", defaults: defaults, directory: tempDir))
    }

    // MARK: - Lock-free CountFormat boundaries

    func testCountFormatBoundariesAndGrouping() {
        XCTAssertEqual(CountFormat.string(0), "0")
        XCTAssertEqual(CountFormat.string(999), "999")
        XCTAssertEqual(CountFormat.string(1_000), "1,000")
        XCTAssertEqual(CountFormat.string(1_005), "1,005")
        XCTAssertEqual(CountFormat.string(1_050), "1,050")
        XCTAssertEqual(CountFormat.string(3_402), "3,402")
        XCTAssertEqual(CountFormat.string(9_999), "9,999")
        XCTAssertEqual(CountFormat.string(-3_402), "-3,402")
        XCTAssertEqual(CountFormat.string(10_000), "1 万")
        XCTAssertEqual(CountFormat.string(100_000_000), "1 亿")
    }

    // MARK: - Background suspension & zero-polling waiters

    @MainActor
    func testVideoCoordinatorPauseForBackgroundIsSafeWhenIdle() {
        ReaderVideoCoordinator.shared.pauseForBackground()
        ReaderVideoCoordinator.shared.pauseForBackground()

        let player = AVPlayer()
        ReaderVideoCoordinator.shared.willPlay(player)
        ReaderVideoCoordinator.shared.pauseForBackground()
        ReaderVideoCoordinator.shared.didStop(player)
    }

    @MainActor
    func testPagedLoaderWaitUntilIdleDoesNotSpin() async {
        let loader = PagedLoader<FeedItem> { _ in
            try? await Task.sleep(for: .milliseconds(60))
            let item = FeedItem(id: "p1", ref: ContentRef(kind: .answer, id: "p1"), title: "标题")
            return Page(items: [item], next: nil, isEnd: true)
        }

        let loadTask = Task { await loader.loadFirst() }
        await Task.yield()
        XCTAssertTrue(loader.isLoading)
        await loader.waitUntilIdle()
        XCTAssertFalse(loader.isLoading)
        XCTAssertEqual(loader.items.map(\.id), ["p1"])
        await loadTask.value
    }

    @MainActor
    func testHomeDailyModelRefreshCoalescesWithoutPolling() async {
        var calls = 0
        let model = HomeDailyModel(
            latest: {
                calls += 1
                try? await Task.sleep(for: .milliseconds(60))
                return DailyDay(date: "20261218-\(calls)", stories: [DailyStory(id: "d1", title: "日报", hint: "", imageURL: nil)])
            },
            before: { _ in DailyDay(date: "", stories: []) }
        )

        let first = Task { await model.loadFirst() }
        await Task.yield()
        await model.refresh()
        await first.value
        XCTAssertEqual(calls, 2)
        XCTAssertEqual(model.days.first?.date, "20261218-2")
    }

    func testLocalHistoryStoreHasPendingWriteAndFlushAsync() {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("HistoryAsync-\(UUID().uuidString)", isDirectory: true)
        let url = dir.appendingPathComponent("history.json")
        defer { try? FileManager.default.removeItem(at: dir) }

        let store = LocalHistoryStore(url: url, writeDelay: 60)
        XCTAssertFalse(store.hasPendingWrite)

        let item = HistoryItem(ref: ContentRef(kind: .answer, id: "h1"), title: "标题", authorName: "作者", readAt: Date())
        store.record(item)
        XCTAssertTrue(store.hasPendingWrite)

        let exp = expectation(description: "flushAsync completion")
        store.flushAsync { exp.fulfill() }
        XCTAssertFalse(store.hasPendingWrite)
        wait(for: [exp], timeout: 2.0)
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
    }

    // MARK: - Screen idle timer & media sleep prevention

    @MainActor
    func testScreenIdleTimerCoordinatorLifecycleAndDefaultOff() {
        let center = NotificationCenter()
        var recorded: [Bool] = []
        let coordinator = ScreenIdleTimerCoordinator(
            notificationCenter: center,
            initiallyActive: true,
            isKeepAwakeEnabled: false,
            setIdleTimerDisabled: { recorded.append($0) }
        )

        let readerA = UUID()
        let readerB = UUID()

        // Default off: entering reader never disables auto-lock.
        coordinator.beginReadingSession(readerA)
        XCTAssertFalse(coordinator.shouldDisableIdleTimer)
        XCTAssertTrue(recorded.isEmpty)

        // Enabling while active + reading disables auto-lock.
        coordinator.setKeepAwakeEnabled(true)
        XCTAssertTrue(coordinator.shouldDisableIdleTimer)
        XCTAssertEqual(recorded, [true])

        // Entering willResignActive / didEnterBackground synchronously releases.
        center.post(name: UIApplication.willResignActiveNotification, object: nil)
        XCTAssertFalse(coordinator.shouldDisableIdleTimer)
        XCTAssertEqual(recorded, [true, false])

        center.post(name: UIApplication.didEnterBackgroundNotification, object: nil)
        XCTAssertFalse(coordinator.shouldDisableIdleTimer)
        XCTAssertEqual(recorded, [true, false, false])

        // Returning active while still in reader restores keep-awake.
        center.post(name: UIApplication.didBecomeActiveNotification, object: nil)
        XCTAssertTrue(coordinator.shouldDisableIdleTimer)
        XCTAssertEqual(recorded, [true, false, false, true])

        // Overlapping reader tokens keep awake until the last reader leaves.
        coordinator.beginReadingSession(readerB)
        coordinator.endReadingSession(readerA)
        XCTAssertTrue(coordinator.shouldDisableIdleTimer)
        XCTAssertEqual(recorded, [true, false, false, true])

        coordinator.endReadingSession(readerB)
        XCTAssertFalse(coordinator.shouldDisableIdleTimer)
        XCTAssertEqual(recorded, [true, false, false, true, false])
    }

    @MainActor
    func testVideoCoordinatorClearsPreventDisplaySleepOnPauseAndBackground() {
        let coordinator = ReaderVideoCoordinator.shared
        defer { coordinator.setForegroundActive(UIApplication.shared.applicationState == .active) }

        let player = AVPlayer()
        player.preventsDisplaySleepDuringVideoPlayback = true
        coordinator.setForegroundActive(false)
        coordinator.willPlay(player)
        XCTAssertFalse(player.preventsDisplaySleepDuringVideoPlayback)

        coordinator.setForegroundActive(true)
        player.preventsDisplaySleepDuringVideoPlayback = true
        coordinator.willPlay(player)
        XCTAssertFalse(player.preventsDisplaySleepDuringVideoPlayback)

        player.preventsDisplaySleepDuringVideoPlayback = true
        coordinator.pauseForBackground()
        XCTAssertFalse(player.preventsDisplaySleepDuringVideoPlayback)

        player.preventsDisplaySleepDuringVideoPlayback = true
        coordinator.didEndPlayback(player)
        XCTAssertFalse(player.preventsDisplaySleepDuringVideoPlayback)

        player.preventsDisplaySleepDuringVideoPlayback = true
        coordinator.didStop(player)
        XCTAssertFalse(player.preventsDisplaySleepDuringVideoPlayback)
    }

    @MainActor
    func testWebSheetsDisableInlineAutoplay() {
        let payModel = ReaderPayWebModel()
        defer { payModel.teardown() }
        XCTAssertFalse(payModel.webView.configuration.allowsInlineMediaPlayback)
        XCTAssertEqual(payModel.webView.configuration.mediaTypesRequiringUserActionForPlayback, .all)

        let loginModel = LoginWebModel()
        defer { loginModel.stop() }
        XCTAssertFalse(loginModel.webView.configuration.allowsInlineMediaPlayback)
        XCTAssertEqual(loginModel.webView.configuration.mediaTypesRequiringUserActionForPlayback, .all)
    }
}
