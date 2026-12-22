import SwiftUI

/// Drives an infinite list: first load, pull-to-refresh, load-more near the end.
///
///     @State private var loader = PagedLoader<FeedItem> { next in try await zhihu.recommendFeed(next: next) }
///     List { ForEach(loader.items) { item in Row(item).onAppear { loader.loadMoreIfNeeded(after: item) } } }
///         .task { await loader.loadFirst() }
///         .refreshable { await loader.refresh() }
@MainActor
@Observable
final class PagedLoader<Item: Identifiable> {
    typealias Fetch = (URL?) async throws -> Page<Item>

    private(set) var items: [Item] = []
    private(set) var isLoading = false
    private(set) var isEnd = false
    private(set) var error: Error?
    /// Bumped whenever `items` is replaced, so persistence can observe changes cheaply.
    private(set) var revision = 0
    private var next: URL?
    /// A load-more asked for while another load was running (e.g. rows appearing right as a refresh lands);
    /// it runs as soon as that load finishes instead of being dropped, which used to stall the list.
    private var wantsMore = false
    private var fetch: Fetch
    private let filter: (Item) -> Bool
    /// Bumped by `reset(fetch:)`; a load that started under an older generation discards its result.
    private var generation = 0
    /// Refreshes waiting for a running load to finish; load-mores are held back meanwhile so they
    /// can't continue the old list (old cursor) right before it is replaced.
    private var refreshesWaiting = 0
    /// At least one load finished successfully (distinguishes "never loaded" from "loaded, all filtered").
    private var hasLoaded = false
    /// Deduplication keys matching the current `items` array, updated incrementally.
    @ObservationIgnored private var knownKeys = Set<String>()
    /// Continuations waiting for the active load to finish without polling sleeps.
    @ObservationIgnored private var loadWaiters: [(id: UUID, continuation: CheckedContinuation<Void, Never>)] = []
    /// Pending `loadMore` task started from non-async view triggers.
    @ObservationIgnored private var pendingMoreTask: Task<Void, Never>?

    init(filter: @escaping (Item) -> Bool = { _ in true }, fetch: @escaping Fetch) {
        self.fetch = fetch
        self.filter = filter
    }

    /// Swap the fetch closure (e.g. when a sort option changes), then reload.
    func reset(fetch: @escaping Fetch) async {
        generation += 1
        pendingMoreTask?.cancel()
        pendingMoreTask = nil
        self.fetch = fetch
        await refresh()
    }

    /// Swap the fetch closure; reloads only if something was loaded already (otherwise `loadFirst` uses it).
    func replaceFetch(_ fetch: @escaping Fetch) async {
        if items.isEmpty && error == nil && !isLoading {
            self.fetch = fetch
        } else {
            await reset(fetch: fetch)
        }
    }

    /// Puts a just-created item (e.g. a comment the user posted) at the top.
    func prepend(_ item: Item) {
        var removedKeys: [String] = []
        items.removeAll {
            if $0.id == item.id {
                removedKeys.append(Self.dedupeKey($0))
                return true
            }
            return false
        }
        items.insert(item, at: 0)
        for key in removedKeys where !items.contains(where: { Self.dedupeKey($0) == key }) {
            knownKeys.remove(key)
        }
        knownKeys.insert(Self.dedupeKey(item))
        revision += 1
    }

    /// The server's cursor for the next page (persisted together with the items).
    var nextURL: URL? { next }

    /// Installs a cached list (state restoration) so `loadFirst` doesn't fetch; `loadMore` continues from `next`.
    func restore(items: [Item], next: URL?, isEnd: Bool) {
        guard self.items.isEmpty, !isLoading else { return }
        self.items = items
        self.knownKeys = Set(items.map(Self.dedupeKey))
        self.next = next
        self.isEnd = isEnd
        error = nil
        revision += 1
    }

    func loadFirst() async {
        guard items.isEmpty, !isLoading else { return }
        await refresh()
    }

    /// Reloads from the first page. Nothing (cursor, end flag, items) changes unless the fetch succeeds;
    /// a failed refresh keeps the current list and cursor and only sets `error`.
    func refresh() async {
        // A refresh asked for while a page is still loading waits for it instead of being dropped.
        refreshesWaiting += 1
        while isLoading, !Task.isCancelled {
            await waitForCurrentLoad()
        }
        refreshesWaiting -= 1
        guard !Task.isCancelled else { return }
        await load(replacing: true)
    }

    func loadMoreIfNeeded(after item: Item) {
        guard !isEnd, error == nil, items.suffix(5).contains(where: { $0.id == item.id }) else { return }
        requestMore()
    }

    /// The end of the list is on screen (the paging footer appeared): load the next page.
    /// Also continues a list whose pages so far were entirely filtered out (no items yet, not at the end).
    func loadMoreAtEnd() {
        guard !isEnd, error == nil, !items.isEmpty || hasLoaded else { return }
        requestMore()
    }

    /// Loaded, but every item so far was filtered or repeated and the server has more: nothing on screen
    /// would trigger a load-more, so the view should call `loadMore()` (or `loadMoreAtEnd()`).
    var isStalledEmpty: Bool {
        hasLoaded && items.isEmpty && !isLoading && !isEnd && error == nil
    }

    private func requestMore() {
        if isLoading || refreshesWaiting > 0 {
            wantsMore = true
        } else {
            pendingMoreTask?.cancel()
            pendingMoreTask = Task { [weak self] in await self?.load(replacing: false) }
        }
    }

    func loadMore() async { await load(replacing: false) }

    /// Suspends without polling until the current load finishes or this task is cancelled.
    func waitUntilIdle() async {
        while isLoading, !Task.isCancelled {
            await waitForCurrentLoad()
        }
    }

    private func load(replacing: Bool) async {
        guard !isLoading, replacing || (!isEnd && refreshesWaiting == 0) else { return }
        isLoading = true
        let startGeneration = generation
        // Local copies: nothing is written back unless this load succeeds and is still current.
        let fetch = self.fetch
        let cursor = replacing ? nil : next
        defer {
            isLoading = false
            resumeLoadWaiters()
            // With a refresh waiting, the pending load-more stays queued for after the refresh's load.
            if wantsMore, refreshesWaiting == 0 {
                wantsMore = false
                if !isEnd, error == nil, generation == startGeneration {
                    pendingMoreTask?.cancel()
                    pendingMoreTask = Task { [weak self] in await self?.load(replacing: false) }
                }
            }
        }
        do {
            var page = try await fetch(cursor)
            // Dedupe by content, not row id: feeds can return the same answer in a new row.
            var known: Set<String> = replacing ? [] : knownKeys
            var fresh = page.items.filter(filter).filter { known.insert(Self.dedupeKey($0)).inserted }
            // A page made entirely of filtered or repeated items would stall pagination; cap extra hops to 2.
            var guardCount = 0
            while fresh.isEmpty, !page.isEnd, let more = page.next, guardCount < 2 {
                page = try await fetch(more)
                fresh = page.items.filter(filter).filter { known.insert(Self.dedupeKey($0)).inserted }
                guardCount += 1
            }
            // The fetch closure was swapped (e.g. a new sort) while this page loaded: it belongs to the old list.
            guard generation == startGeneration else { return }
            items = replacing ? fresh : items + fresh
            knownKeys = known
            revision += 1
            next = page.next
            isEnd = page.isEnd || page.next == nil
            error = nil
            hasLoaded = true
        } catch {
            // Cancelled (view went away, task replaced): leave everything as it was before this load.
            guard !Self.isCancellation(error), generation == startGeneration else { return }
            self.error = error
        }
    }

    private func waitForCurrentLoad() async {
        guard isLoading else { return }
        let waiterID = UUID()
        await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                if !isLoading {
                    continuation.resume()
                } else {
                    loadWaiters.append((waiterID, continuation))
                }
            }
        } onCancel: {
            Task { @MainActor [weak self] in
                self?.cancelLoadWaiter(id: waiterID)
            }
        }
    }

    private func cancelLoadWaiter(id: UUID) {
        if let index = loadWaiters.firstIndex(where: { $0.id == id }) {
            let waiter = loadWaiters.remove(at: index)
            waiter.continuation.resume()
        }
    }

    private func resumeLoadWaiters() {
        guard !loadWaiters.isEmpty else { return }
        let waiters = loadWaiters
        loadWaiters.removeAll()
        waiters.forEach { $0.continuation.resume() }
    }

    private static func isCancellation(_ error: Error) -> Bool {
        if error is CancellationError { return true }
        if let urlError = error as? URLError, urlError.code == .cancelled { return true }
        return false
    }

    private static func dedupeKey(_ item: Item) -> String {
        (item as? ContentDedupable)?.dedupeKey ?? "\(item.id)"
    }
}

/// Items that can appear in several rows but represent the same content.
protocol ContentDedupable {
    var dedupeKey: String { get }
}

extension FeedItem: ContentDedupable {
    var dedupeKey: String {
        ref.kind == .unknown ? "row-\(id)" : "\(ref.kind.rawValue)-\(ref.id)"
    }
}

extension PagedLoader where Item.ID == String {
    /// Loads further pages until an item with `id` is present, giving up after `maxPages` pages.
    /// Returns whether the item is now in the list.
    @discardableResult
    func loadUntil(id: String, maxPages: Int = 5) async -> Bool {
        var pages = 0
        while !items.contains(where: { $0.id == id }), !isEnd, error == nil, pages < maxPages, !Task.isCancelled {
            if isLoading {
                await waitForCurrentLoad()
                continue
            }
            await loadMore()
            pages += 1
        }
        return items.contains { $0.id == id }
    }
}
