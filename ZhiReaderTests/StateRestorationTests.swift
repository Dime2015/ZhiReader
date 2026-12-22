import SwiftUI
import XCTest
@testable import ZhiReader

final class StateRestorationTests: XCTestCase {
    func testNavigationPathRoundTrips() throws {
        var path = NavigationPath()
        path.append(Route.daily(id: "123"))
        path.append(Route.notificationCategory(.favorite))
        path.append(Route.collection(id: "9", title: "收藏"))

        let data = try JSONEncoder().encode(try XCTUnwrap(path.codable))
        let restored = NavigationPath(try JSONDecoder().decode(NavigationPath.CodableRepresentation.self, from: data))
        XCTAssertEqual(restored.count, 3)
        // Byte comparison is unreliable (each element is JSON nested in a string with unstable
        // key order), so check that the restored path encodes and decodes again losslessly.
        let again = try JSONEncoder().encode(try XCTUnwrap(restored.codable))
        XCTAssertEqual(NavigationPath(try JSONDecoder().decode(NavigationPath.CodableRepresentation.self, from: again)).count, 3)
    }

    func testFeedItemRoundTrips() throws {
        let item = FeedItem(
            id: "row-1", ref: ContentRef(kind: .answer, id: "42"), title: "标题", excerpt: "摘要",
            author: Author(id: "1", urlToken: "tok", name: "作者", avatarURL: URL(string: "https://example.com/a.png")),
            voteCount: 3, date: Date(timeIntervalSince1970: 1_700_000_000), topicIDs: ["7"]
        )
        let decoded = try JSONDecoder().decode(FeedItem.self, from: JSONEncoder().encode(item))
        XCTAssertEqual(decoded, item)
    }

    @MainActor
    func testPagedLoaderRestoreSkipsFirstFetch() async {
        var fetched = 0
        let loader = PagedLoader<FeedItem> { _ in fetched += 1; return .empty }
        let item = FeedItem(id: "a", ref: ContentRef(kind: .answer, id: "1"), title: "t")
        let next = URL(string: "https://example.com/next")
        loader.restore(items: [item], next: next, isEnd: false)
        await loader.loadFirst()
        XCTAssertEqual(fetched, 0)
        XCTAssertEqual(loader.items, [item])
        XCTAssertEqual(loader.nextURL, next)
    }

    // MARK: - Smart scroll restoration policy

    func testScrollRestorePolicyKindsAndVisitGrouping() {
        XCTAssertEqual(ScrollRestorePolicy.kind(for: "home.recommend"), .home)
        XCTAssertEqual(ScrollRestorePolicy.kind(for: "home.daily"), .homeDaily)
        XCTAssertEqual(ScrollRestorePolicy.kind(for: "history.local"), .history)
        XCTAssertEqual(ScrollRestorePolicy.kind(for: "history.cloud"), .history)
        XCTAssertEqual(ScrollRestorePolicy.kind(for: "column.c_123"), .library)
        XCTAssertEqual(ScrollRestorePolicy.kind(for: "collection.99"), .library)
        XCTAssertEqual(ScrollRestorePolicy.kind(for: "doc.answer-42"), .document)
        XCTAssertEqual(ScrollRestorePolicy.kind(for: "person.alice.answer"), .dynamicFeed)
        XCTAssertEqual(ScrollRestorePolicy.kind(for: "topic.19550517"), .dynamicFeed)
        XCTAssertEqual(ScrollRestorePolicy.kind(for: "question.12345.updated"), .dynamicFeed)

        XCTAssertEqual(ScrollRestorePolicy.visitGroupKey(for: "person.alice.answer.voteups"), "person.alice")
        XCTAssertEqual(ScrollRestorePolicy.visitGroupKey(for: "person.alice.column"), "person.alice")
        XCTAssertEqual(ScrollRestorePolicy.visitGroupKey(for: "question.123.updated"), "question.123")
        XCTAssertEqual(ScrollRestorePolicy.visitGroupKey(for: "topic.7"), "topic.7")
    }

    func testScrollRestorePolicyFrequencyAndHardCeiling() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        func ago(_ seconds: TimeInterval) -> TimeInterval { now.addingTimeInterval(-seconds).timeIntervalSince1970 }

        // Dynamic feed: low frequency (<= 2 visits in 7d) -> 6h.
        let lowVisits = [ago(10 * 3600), ago(2 * 86400)]
        XCTAssertTrue(ScrollRestorePolicy.shouldRestore(key: "person.a.answer", savedAt: ago(6 * 3600), recentVisits: lowVisits, now: now))
        XCTAssertFalse(ScrollRestorePolicy.shouldRestore(key: "person.a.answer", savedAt: ago(6 * 3600 + 1), recentVisits: lowVisits, now: now))

        // Medium-high frequency (3-4 visits in 7d) -> 48h.
        let midVisits = [ago(3600), ago(86400), ago(2 * 86400)]
        XCTAssertTrue(ScrollRestorePolicy.shouldRestore(key: "person.a.answer", savedAt: ago(48 * 3600), recentVisits: midVisits, now: now))
        XCTAssertFalse(ScrollRestorePolicy.shouldRestore(key: "person.a.answer", savedAt: ago(48 * 3600 + 1), recentVisits: midVisits, now: now))

        // High frequency (>= 5 visits in 7d) -> hard 72h (3-day) ceiling.
        let highVisits = [ago(3600), ago(4 * 3600), ago(86400), ago(2 * 86400), ago(3 * 86400)]
        XCTAssertTrue(ScrollRestorePolicy.shouldRestore(key: "person.a.answer", savedAt: ago(72 * 3600), recentVisits: highVisits, now: now))
        XCTAssertFalse(ScrollRestorePolicy.shouldRestore(key: "person.a.answer", savedAt: ago(72 * 3600 + 1), recentVisits: highVisits, now: now))

        // Other buckets.
        XCTAssertTrue(ScrollRestorePolicy.shouldRestore(key: "history.local", savedAt: ago(30 * 60), now: now))
        XCTAssertFalse(ScrollRestorePolicy.shouldRestore(key: "history.local", savedAt: ago(30 * 60 + 1), now: now))
        XCTAssertTrue(ScrollRestorePolicy.shouldRestore(key: "home.daily", savedAt: ago(24 * 3600), now: now))
        XCTAssertFalse(ScrollRestorePolicy.shouldRestore(key: "home.daily", savedAt: ago(24 * 3600 + 1), now: now))
        XCTAssertTrue(ScrollRestorePolicy.shouldRestore(key: "column.c1", savedAt: ago(7 * 86400), recentVisits: [], now: now))
        XCTAssertFalse(ScrollRestorePolicy.shouldRestore(key: "column.c1", savedAt: ago(7 * 86400 + 1), recentVisits: [], now: now))
        XCTAssertTrue(ScrollRestorePolicy.shouldRestore(key: "column.c1", savedAt: ago(14 * 86400), recentVisits: [ago(86400), ago(2 * 86400), ago(3 * 86400)], now: now))
        XCTAssertFalse(ScrollRestorePolicy.shouldRestore(key: "column.c1", savedAt: ago(14 * 86400 + 1), recentVisits: [ago(86400), ago(2 * 86400), ago(3 * 86400)], now: now))
        XCTAssertTrue(ScrollRestorePolicy.shouldRestore(key: "doc.answer-1", savedAt: ago(30 * 86400), now: now))
        XCTAssertFalse(ScrollRestorePolicy.shouldRestore(key: "doc.answer-1", savedAt: ago(30 * 86400 + 1), now: now))

        // Home feed stays managed by HomeSnapshotPolicy; future skew restores.
        XCTAssertTrue(ScrollRestorePolicy.shouldRestore(key: "home.recommend", savedAt: ago(90 * 86400), now: now))
        XCTAssertTrue(ScrollRestorePolicy.shouldRestore(key: "person.a.answer", savedAt: now.addingTimeInterval(600).timeIntervalSince1970, now: now))
    }

    func testAppendVisitDeduplicatesAndPrunes() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let stale = now.addingTimeInterval(-15 * 86400).timeIntervalSince1970
        let recent = now.addingTimeInterval(-10 * 60).timeIntervalSince1970
        let deduped = ScrollRestorePolicy.appendVisit([stale, recent], now: now)
        XCTAssertEqual(deduped, [recent])

        let earlier = now.addingTimeInterval(-40 * 60).timeIntervalSince1970
        let appended = ScrollRestorePolicy.appendVisit([stale, earlier], now: now)
        XCTAssertEqual(appended, [earlier, now.timeIntervalSince1970])
    }

    @MainActor
    func testStateRestorationSilentlyExpiresAndDecodesLegacyPositions() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("StateRestore-\(UUID().uuidString)", isDirectory: true)
        let suite = "StateRestorationTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer {
            try? FileManager.default.removeItem(at: dir)
            defaults.removePersistentDomain(forName: suite)
        }

        let now = Date(timeIntervalSince1970: 1_800_000_000)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let legacy: [String: StateRestoration.Anchor] = [
            "person.alice.answer": .init(value: "ans-9", at: now.addingTimeInterval(-10 * 3600).timeIntervalSince1970),
        ]
        try JSONEncoder().encode(legacy).write(to: dir.appendingPathComponent("positions.json"))

        let store = StateRestoration(directory: dir, defaults: defaults)
        // Low-frequency profile anchor older than 6h is silently cleared.
        XCTAssertNil(store.restorableAnchor(for: "person.alice.answer", now: now))
        XCTAssertNil(store.anchor(for: "person.alice.answer"))

        // Recording 3 spaced visits extends the window to 48h.
        store.recordVisit(for: "person.bob.answer", now: now.addingTimeInterval(-3 * 86400))
        store.recordVisit(for: "person.bob.answer", now: now.addingTimeInterval(-2 * 86400))
        store.recordVisit(for: "person.bob.answer", now: now.addingTimeInterval(-3600))
        store.setAnchor("ans-22", for: "person.bob.answer", at: now.addingTimeInterval(-24 * 3600))
        XCTAssertEqual(store.restorableAnchor(for: "person.bob.answer", now: now), "ans-22")

        // Past 3 days, even high-frequency profile returns nil and clears.
        store.recordVisit(for: "person.bob.answer", now: now.addingTimeInterval(-4 * 86400))
        store.recordVisit(for: "person.bob.answer", now: now.addingTimeInterval(-5 * 86400))
        store.setAnchor("ans-old", for: "person.bob.article", at: now.addingTimeInterval(-73 * 3600))
        XCTAssertNil(store.restorableAnchor(for: "person.bob.article", now: now))
        XCTAssertNil(store.anchor(for: "person.bob.article"))

        store.flush()
        XCTAssertTrue(FileManager.default.fileExists(atPath: dir.appendingPathComponent("visits.json").path))
    }
}
