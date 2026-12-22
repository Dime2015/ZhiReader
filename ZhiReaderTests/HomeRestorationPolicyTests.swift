import XCTest
@testable import ZhiReader

@MainActor
final class HomeRestorationPolicyTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func ago(_ seconds: TimeInterval) -> Date { now.addingTimeInterval(-seconds) }

    // MARK: Snapshot age policy

    func testHotListIsFreshWithinFifteenMinutesAndStaleAfter() {
        XCTAssertEqual(HomeSnapshotPolicy.hot(savedAt: ago(60), now: now), .fresh)
        XCTAssertEqual(HomeSnapshotPolicy.hot(savedAt: ago(15 * 60), now: now), .fresh)
        XCTAssertEqual(HomeSnapshotPolicy.hot(savedAt: ago(15 * 60 + 1), now: now), .stale)
        XCTAssertEqual(HomeSnapshotPolicy.hot(savedAt: ago(7 * 86400), now: now), .stale, "shown, but refreshed at once")
        XCTAssertEqual(HomeSnapshotPolicy.hot(savedAt: nil, now: now), .stale)
    }

    func testFeedSnapshotIsKeptUpToSixHoursThenDiscarded() {
        XCTAssertEqual(HomeSnapshotPolicy.feed(savedAt: ago(60), now: now), .fresh)
        XCTAssertEqual(HomeSnapshotPolicy.feed(savedAt: ago(20 * 60), now: now), .fresh, "15 min…6 h keeps the position")
        XCTAssertEqual(HomeSnapshotPolicy.feed(savedAt: ago(6 * 3600), now: now), .fresh)
        XCTAssertEqual(HomeSnapshotPolicy.feed(savedAt: ago(6 * 3600 + 1), now: now), .discard)
        XCTAssertEqual(HomeSnapshotPolicy.feed(savedAt: nil, now: now), .discard)
    }

    func testClockSkewIntoTheFutureCountsAsFresh() {
        let future = now.addingTimeInterval(3600)
        XCTAssertEqual(HomeSnapshotPolicy.hot(savedAt: future, now: now), .fresh)
        XCTAssertEqual(HomeSnapshotPolicy.feed(savedAt: future, now: now), .fresh)
    }

    // MARK: Snapshot coding

    func testOldSnapshotsWithoutSavedAtStillDecode() throws {
        let hot = try JSONDecoder().decode(HomeHotCache.Snapshot.self, from: Data(#"{"items":[]}"#.utf8))
        XCTAssertNil(hot.savedAt)
        let feed = try JSONDecoder().decode(HomeFeedCache.Snapshot.self, from: Data(#"{"items":[],"isEnd":true}"#.utf8))
        XCTAssertNil(feed.savedAt)
        XCTAssertTrue(feed.isEnd)
        XCTAssertNil(feed.next)
    }

    func testSavedAtRoundTrips() throws {
        let snapshot = HomeFeedCache.Snapshot(items: [], next: nil, isEnd: false, savedAt: now)
        let data = try JSONEncoder().encode(snapshot)
        let back = try JSONDecoder().decode(HomeFeedCache.Snapshot.self, from: data)
        XCTAssertEqual(back.savedAt, now)
    }

    // MARK: Hidden keys

    private func makeCoordinator(defaults: UserDefaults) -> (FeedBlockCoordinator, FeedBlockTests.Box) {
        let box = FeedBlockTests.Box()
        let c = FeedBlockCoordinator(getFilter: { box.value }, setFilter: { box.value = $0 },
                                     defaults: defaults, toastDuration: .seconds(60))
        return (c, box)
    }

    private func feedItem(_ id: String) -> FeedItem {
        FeedItem(id: id, ref: ContentRef(kind: .answer, id: id), title: "标题")
    }

    private func freshDefaults() -> UserDefaults {
        let suite = "HomeRestorationPolicyTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return defaults
    }

    func testHiddenKeySetMirrorsTheArray() {
        let defaults = freshDefaults()
        let (c, _) = makeCoordinator(defaults: defaults)
        let a = feedItem("1"), b = feedItem("2")
        c.notInterested(a)
        c.notInterested(b)
        XCTAssertEqual(c.hiddenKeys, [a.dedupeKey, b.dedupeKey], "persisted order is kept")
        XCTAssertEqual(c.hiddenKeySet, Set(c.hiddenKeys))
        c.undo()   // undoes the last one only
        XCTAssertEqual(c.hiddenKeys, [a.dedupeKey])
        XCTAssertEqual(c.hiddenKeySet, [a.dedupeKey])
        XCTAssertFalse(c.allows(a))
        XCTAssertTrue(c.allows(b))
        // A second coordinator over the same defaults rebuilds the set from the stored array.
        let (again, _) = makeCoordinator(defaults: defaults)
        XCTAssertEqual(again.hiddenKeySet, [a.dedupeKey])
        XCTAssertFalse(again.allows(a))
    }

    func testHiddenKeysKeepOnlyTheNewestWithTheSetInSync() {
        let (c, _) = makeCoordinator(defaults: freshDefaults())
        let total = FeedBlockCoordinator.maxHidden + 3
        for i in 0..<total { c.notInterested(feedItem("\(i)")) }
        XCTAssertEqual(c.hiddenKeys.count, FeedBlockCoordinator.maxHidden)
        XCTAssertEqual(c.hiddenKeySet.count, FeedBlockCoordinator.maxHidden)
        XCTAssertTrue(c.allows(feedItem("0")), "the oldest ones were dropped")
        XCTAssertFalse(c.allows(feedItem("\(total - 1)")))
    }

    // MARK: Daily anchors

    func testDailyAnchorClassification() {
        XCTAssertEqual(HomeDailyAnchor.headerID("20260105"), "day-20260105")
        XCTAssertEqual(HomeDailyAnchor.classify("day-20260105"), .header(date: "20260105"))
        XCTAssertEqual(HomeDailyAnchor.classify("20260105"), .header(date: "20260105"), "bare date from older versions")
        XCTAssertEqual(HomeDailyAnchor.classify("9771234"), .story)
        XCTAssertEqual(HomeDailyAnchor.classify("story-1"), .story)
        XCTAssertEqual(HomeDailyAnchor.classify("99999999"), .story, "8 digits that are not a date")
    }

    private func dailyModel(counter: Counter) -> HomeDailyModel {
        func day(_ date: String) -> DailyDay {
            DailyDay(date: date, stories: [DailyStory(id: "s-\(date)", title: "t", hint: "", imageURL: nil)])
        }
        let dates = ["20260105", "20260104", "20260103", "20260102", "20260101"]
        return HomeDailyModel(latest: { day(dates[0]) }, before: { current in
            counter.before += 1
            guard let index = dates.firstIndex(of: current), index + 1 < dates.count else {
                return DailyDay(date: current, stories: [])
            }
            return day(dates[index + 1])
        })
    }

    final class Counter { var before = 0 }

    func testDailyLoadUntilFindsStoryAndHeaderDays() async {
        let counter = Counter()
        let model = dailyModel(counter: counter)
        await model.loadFirst()
        let foundStory = await model.loadUntil(storyID: "s-20260103")
        XCTAssertTrue(foundStory)
        XCTAssertEqual(model.days.map(\.date), ["20260105", "20260104", "20260103"])
        let foundHeader = await model.loadUntil(date: "20260102")
        XCTAssertTrue(foundHeader)
        let missing = await model.loadUntil(storyID: "nope", maxPages: 2)
        XCTAssertFalse(missing)
        XCTAssertLessThanOrEqual(counter.before, 5, "bounded by the page budget")
    }

    func testDailyRefreshResetsToTheLatestDay() async {
        let model = dailyModel(counter: Counter())
        await model.loadFirst()
        _ = await model.loadUntil(date: "20260103")
        XCTAssertEqual(model.days.count, 3)
        await model.refresh()
        XCTAssertEqual(model.days.map(\.date), ["20260105"])
        XCTAssertNil(model.error)
    }

    // MARK: Cancellation and launch guard

    func testCancellationIsNotAFailure() {
        XCTAssertTrue(HomeLoadError.isCancellation(CancellationError()))
        XCTAssertTrue(HomeLoadError.isCancellation(URLError(.cancelled)))
        XCTAssertFalse(HomeLoadError.isCancellation(URLError(.notConnectedToInternet)))
    }

    func testLaunchRestoreGuardSkipsOnceAfterAnUnfinishedLaunch() {
        let defaults = freshDefaults()
        XCTAssertTrue(LaunchRestoreGuard.resolve(defaults: defaults), "first launch restores and sets the flag")
        XCTAssertTrue(defaults.bool(forKey: LaunchRestoreGuard.key))
        // The launch never reached `finish` (crash): the next one skips restoring…
        XCTAssertFalse(LaunchRestoreGuard.resolve(defaults: defaults))
        XCTAssertFalse(defaults.bool(forKey: LaunchRestoreGuard.key))
        // …and the one after restores again.
        XCTAssertTrue(LaunchRestoreGuard.resolve(defaults: defaults))
        LaunchRestoreGuard.finish(defaults: defaults)
        XCTAssertTrue(LaunchRestoreGuard.resolve(defaults: defaults), "a finished launch leaves no flag behind")
    }
}
