import XCTest
@testable import ZhiReader

final class CollectionsTests: XCTestCase {
    private func json(_ s: String) -> JSONValue { JSONValue(jsonString: s) }

    private func folder(_ id: String, count: Int = 1, updated: TimeInterval? = nil, isDefault: Bool = false) -> CollectionFolder {
        CollectionFolder(id: id, title: "F\(id)", itemCount: count, isPublic: true,
                         updatedAt: updated.map { Date(timeIntervalSince1970: $0) }, isDefault: isDefault)
    }

    private func item(_ id: String, at time: TimeInterval?) -> FeedItem {
        var i = FeedItem(id: id, ref: ContentRef(kind: .answer, id: id), title: "T\(id)")
        i.date = time.map { Date(timeIntervalSince1970: $0) }
        return i
    }

    func testFolderMappingCarriesDefaultAndCreator() {
        let page = CollectionsMapper.folders(json("""
        {"data":[
          {"id":"1","title":"默认收藏夹","item_count":86,"is_public":false,"is_default":true,"updated_time":1760000000},
          {"id":2,"title":"旅行","answer_count":18,"follower_count":5,"creator":{"name":"临川"},"updated_time":1750000000}
        ],"paging":{"is_end":true}}
        """))
        XCTAssertEqual(page.items.count, 2)
        XCTAssertTrue(page.items[0].isDefault)
        XCTAssertFalse(page.items[0].isPublic)
        XCTAssertEqual(page.items[0].itemCount, 86)
        XCTAssertNil(page.items[0].creatorName)
        XCTAssertFalse(page.items[1].isDefault)
        XCTAssertEqual(page.items[1].id, "2")
        XCTAssertEqual(page.items[1].itemCount, 18)
        XCTAssertEqual(page.items[1].followerCount, 5)
        XCTAssertEqual(page.items[1].creatorName, "临川")
        XCTAssertTrue(page.isEnd)
    }

    func testHeroPrefersDefaultElseFirst() {
        let a = folder("a"), b = folder("b", isDefault: true)
        XCTAssertEqual(CollectionsLayout.hero(in: [a, b])?.id, "b")
        XCTAssertEqual(CollectionsLayout.hero(in: [a, folder("c")])?.id, "a")
        XCTAssertNil(CollectionsLayout.hero(in: []))
        XCTAssertEqual(CollectionsLayout.grid([a, b], hero: b, sort: .updated).map(\.id), ["a"])
    }

    func testSortByUpdatedKeepsUndatedLastAndStable() {
        let sorted = CollectionSort.updated.apply([folder("a"), folder("b", updated: 10), folder("c", updated: 20), folder("d")])
        XCTAssertEqual(sorted.map(\.id), ["c", "b", "a", "d"])
        XCTAssertEqual(CollectionSort.count.apply([folder("a", count: 1), folder("b", count: 9), folder("c", count: 9)]).map(\.id), ["b", "c", "a"])
    }

    func testRecentSortsByCollectedTimeAndDeduplicates() {
        let f1 = folder("1"), f2 = folder("2")
        let rows = CollectionsLayout.recent(folders: [f1, f2], previews: [
            "1": [item("x", at: 100), item("y", at: 50)],
            "2": [item("x", at: 100), item("z", at: 200), item("w", at: nil)],
        ], limit: 3)
        XCTAssertEqual(rows.map(\.item.ref.id), ["z", "x", "y"])
        XCTAssertEqual(rows[1].folderTitle, "F1")
    }

    func testCaption() {
        XCTAssertNil(CollectionsLayout.caption(folders: [], isEnd: true))
        XCTAssertEqual(CollectionsLayout.caption(folders: [folder("a", count: 2), folder("b", count: 3)], isEnd: true), "2 个收藏夹 · 5 条内容")
        XCTAssertEqual(CollectionsLayout.caption(folders: [folder("a", count: 2)], isEnd: false), "1+ 个收藏夹 · 2+ 条内容")
    }

    func testUpdatedLabel() {
        let cal = Calendar(identifier: .gregorian)
        let now = cal.date(from: DateComponents(year: 2026, month: 11, day: 3, hour: 15))!
        func label(daysAgo: Int) -> String {
            CollectionsLayout.updatedLabel(cal.date(byAdding: .day, value: -daysAgo, to: now)!, now: now, calendar: cal)
        }
        XCTAssertEqual(label(daysAgo: 0), "今天")
        XCTAssertEqual(label(daysAgo: 1), "昨天")
        XCTAssertEqual(label(daysAgo: 3), "3 天前")
        XCTAssertEqual(label(daysAgo: 8), "上周")
        XCTAssertEqual(label(daysAgo: 30), "10 月 4 日")
    }

    @MainActor
    func testPreviewStoreFetchesOnceAndResets() async throws {
        var calls: [String] = []
        let store = CollectionPreviewStore { id, _ in
            calls.append(id)
            return [FeedItem(id: id, ref: ContentRef(kind: .answer, id: id), title: "T")]
        }
        store.ensure("a"); store.ensure("a"); store.ensure("b")
        await waitUntil { store.items(for: "a") != nil && store.items(for: "b") != nil }
        XCTAssertEqual(calls.sorted(), ["a", "b"])
        XCTAssertEqual(store.items(for: "a")?.count, 1)
        store.reset()
        XCTAssertNil(store.items(for: "a"))
        store.ensure("a")
        await waitUntil { store.items(for: "a") != nil }
        XCTAssertEqual(calls.count, 3)
    }

    /// Polls (up to ~2 s) instead of sleeping a fixed time.
    @MainActor
    private func waitUntil(_ condition: () -> Bool) async {
        for _ in 0..<100 where !condition() { try? await Task.sleep(for: .milliseconds(20)) }
    }
}
