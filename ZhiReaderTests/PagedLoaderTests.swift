import XCTest
@testable import ZhiReader

private let n1 = URL(string: "https://example.com/p1")!
private let n2 = URL(string: "https://example.com/p2")!
private let n3 = URL(string: "https://example.com/p3")!
private let n4 = URL(string: "https://example.com/p4")!

@MainActor
final class PagedLoaderTests: XCTestCase {
    /// Records every requested cursor. Answers immediately through `respond`, or, when that is nil,
    /// parks the request until the test calls `resolve`.
    @MainActor
    final class FakeFeed {
        var requests: [URL?] = []
        var respond: ((URL?) throws -> Page<FeedItem>)?
        private var parked: [CheckedContinuation<Page<FeedItem>, Error>] = []

        var parkedCount: Int { parked.count }

        func fetch(_ url: URL?) async throws -> Page<FeedItem> {
            requests.append(url)
            if let respond { return try respond(url) }
            return try await withCheckedThrowingContinuation { parked.append($0) }
        }

        func resolve(_ result: Result<Page<FeedItem>, Error>) {
            parked.removeFirst().resume(with: result)
        }
    }

    final class Flag {
        var value = false
    }

    private func item(_ id: String, ref: String? = nil, title: String = "t") -> FeedItem {
        FeedItem(id: id, ref: ContentRef(kind: .answer, id: ref ?? id), title: title)
    }

    private func page(_ items: [FeedItem], next: URL?, isEnd: Bool = false) -> Page<FeedItem> {
        Page(items: items, next: next, isEnd: isEnd)
    }

    /// Bounded polling: yields (and now and then sleeps briefly) until `condition` holds.
    private func waitUntil(_ condition: () -> Bool, file: StaticString = #filePath, line: UInt = #line) async {
        for i in 0..<600 {
            if condition() { return }
            if i % 20 == 19 { try? await Task.sleep(for: .milliseconds(5)) } else { await Task.yield() }
        }
        XCTFail("condition not met", file: file, line: line)
    }

    func testFailedRefreshKeepsItemsAndCursor() async {
        let feed = FakeFeed()
        let loader = PagedLoader<FeedItem> { try await feed.fetch($0) }
        feed.respond = { _ in self.page([self.item("a"), self.item("b")], next: n1) }
        await loader.loadFirst()
        XCTAssertEqual(loader.items.map(\.id), ["a", "b"])

        feed.respond = { _ in throw URLError(.notConnectedToInternet) }
        await loader.refresh()
        XCTAssertEqual(loader.items.map(\.id), ["a", "b"])
        XCTAssertNotNil(loader.error)
        XCTAssertEqual(loader.nextURL, n1)
        XCTAssertFalse(loader.isEnd)

        feed.respond = { _ in self.page([self.item("c")], next: nil, isEnd: true) }
        await loader.loadMore()
        XCTAssertEqual(feed.requests.last, n1, "load-more after a failed refresh must continue from the old cursor")
        XCTAssertEqual(loader.items.map(\.id), ["a", "b", "c"])
        XCTAssertNil(loader.error)
    }

    func testFullyFilteredPagesDoNotStall() async {
        let feed = FakeFeed()
        let loader = PagedLoader<FeedItem>(filter: { $0.title != "x" }) { try await feed.fetch($0) }
        let cursors: [URL?: URL] = [nil: n1, n1: n2, n2: n3, n3: n4]
        feed.respond = { url in
            if let next = cursors[url] { return self.page([self.item(UUID().uuidString, title: "x")], next: next) }
            return self.page([self.item("good")], next: nil, isEnd: true)
        }
        await loader.loadFirst()
        XCTAssertTrue(loader.items.isEmpty)
        XCTAssertFalse(loader.isEnd)
        XCTAssertTrue(loader.isStalledEmpty)

        loader.loadMoreAtEnd()
        await waitUntil { !loader.items.isEmpty }
        XCTAssertEqual(feed.requests.last, n4)
        XCTAssertEqual(loader.items.map(\.id), ["good"])
        XCTAssertFalse(loader.isStalledEmpty)
    }

    func testNeverLoadedIsNotStalled() {
        let loader = PagedLoader<FeedItem> { _ in .empty }
        XCTAssertFalse(loader.isStalledEmpty)
    }

    func testResetDuringInFlightLoadDiscardsStalePage() async {
        let feed = FakeFeed()
        let loader = PagedLoader<FeedItem> { try await feed.fetch($0) }
        let first = Task { await loader.loadFirst() }
        await waitUntil { feed.parkedCount == 1 }

        let resetStarted = Flag()
        let reset = Task {
            resetStarted.value = true
            await loader.reset(fetch: { _ in self.page([self.item("new")], next: nil, isEnd: true) })
        }
        await waitUntil { resetStarted.value }
        // The old sort's page arrives after the fetch was swapped.
        feed.resolve(.success(page([item("old")], next: n1)))
        await first.value
        await reset.value
        XCTAssertEqual(loader.items.map(\.id), ["new"])
        XCTAssertTrue(loader.isEnd)
        XCTAssertNil(loader.nextURL)
    }

    func testCancellationLeavesNoError() async {
        let feed = FakeFeed()
        let loader = PagedLoader<FeedItem> { try await feed.fetch($0) }
        feed.respond = { _ in throw CancellationError() }
        await loader.loadFirst()
        XCTAssertNil(loader.error)
        XCTAssertTrue(loader.items.isEmpty)
        XCTAssertFalse(loader.isLoading)

        feed.respond = { _ in throw URLError(.cancelled) }
        await loader.loadFirst()
        XCTAssertNil(loader.error)

        feed.respond = { _ in self.page([self.item("a")], next: n1) }
        await loader.loadFirst()
        feed.respond = { _ in throw URLError(.cancelled) }
        await loader.loadMore()
        XCTAssertNil(loader.error)
        XCTAssertEqual(loader.items.map(\.id), ["a"])
        XCTAssertEqual(loader.nextURL, n1)
        XCTAssertFalse(loader.isEnd)
    }

    func testDedupesByContent() async {
        let feed = FakeFeed()
        let loader = PagedLoader<FeedItem> { try await feed.fetch($0) }
        feed.respond = { url in
            url == nil
                ? self.page([self.item("a", ref: "1"), self.item("b", ref: "2")], next: n1)
                : self.page([self.item("c", ref: "1"), self.item("d", ref: "3")], next: nil, isEnd: true)
        }
        await loader.loadFirst()
        await loader.loadMore()
        XCTAssertEqual(loader.items.map(\.id), ["a", "b", "d"])
    }

    func testLoadMoreIfNeededDoesNotRetryAfterError() async {
        let feed = FakeFeed()
        let loader = PagedLoader<FeedItem> { try await feed.fetch($0) }
        feed.respond = { _ in self.page((0..<10).map { self.item("i\($0)") }, next: n1) }
        await loader.loadFirst()
        feed.respond = { _ in throw URLError(.notConnectedToInternet) }
        await loader.loadMore()
        XCTAssertNotNil(loader.error)
        XCTAssertEqual(feed.requests.count, 2)

        loader.loadMoreIfNeeded(after: loader.items[loader.items.count - 1])
        loader.loadMoreAtEnd()
        for _ in 0..<50 { await Task.yield() }
        XCTAssertEqual(feed.requests.count, 2)
        XCTAssertFalse(loader.isLoading)
    }

    func testLoadMoreIfNeededOnlyNearTheEnd() async {
        let feed = FakeFeed()
        let loader = PagedLoader<FeedItem> { try await feed.fetch($0) }
        feed.respond = { url in
            url == nil
                ? self.page((0..<10).map { self.item("i\($0)") }, next: n1)
                : self.page([self.item("last")], next: nil, isEnd: true)
        }
        await loader.loadFirst()
        loader.loadMoreIfNeeded(after: loader.items[0])
        for _ in 0..<50 { await Task.yield() }
        XCTAssertEqual(feed.requests.count, 1)

        loader.loadMoreIfNeeded(after: loader.items[7])
        await waitUntil { loader.items.count == 11 }
        XCTAssertEqual(feed.requests.count, 2)
    }
}
