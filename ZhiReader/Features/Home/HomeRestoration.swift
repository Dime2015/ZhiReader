import SwiftUI

/// How a restored snapshot should be treated, given when its data was fetched.
enum SnapshotFreshness: Equatable {
    /// Use as is.
    case fresh
    /// Show it, but refresh in the background right away (hot list).
    case stale
    /// Too old to be useful (feed cursors expire): throw it away and load fresh.
    case discard
}

/// Age policy for restored home snapshots. Pure, so it can be tested with fixed dates.
enum HomeSnapshotPolicy {
    /// The hot list is titled "每 10 分钟更新": older than this it is shown but refreshed at once.
    static let hotMaxAge: TimeInterval = 15 * 60
    /// 推荐 / 关注 snapshots older than this are discarded (their cursors and rows are days stale).
    static let feedMaxAge: TimeInterval = 6 * 3600

    /// `.fresh` or `.stale`. A snapshot without a timestamp (saved by an older version) is stale.
    static func hot(savedAt: Date?, now: Date = Date()) -> SnapshotFreshness {
        guard let savedAt else { return .stale }
        return now.timeIntervalSince(savedAt) > hotMaxAge ? .stale : .fresh
    }

    /// `.fresh` or `.discard`. A snapshot without a timestamp is discarded: its age is unknown.
    static func feed(savedAt: Date?, now: Date = Date()) -> SnapshotFreshness {
        guard let savedAt else { return .discard }
        return now.timeIntervalSince(savedAt) > feedMaxAge ? .discard : .fresh
    }
}

/// Disk cache of a home feed (推荐 / 关注) so a relaunch shows the same list at the same row
/// instead of fetching a new one. Pull-to-refresh replaces it.
@MainActor
final class HomeFeedCache {
    struct Snapshot: Codable, Sendable {
        var items: [FeedItem]
        var next: URL?
        var isEnd: Bool
        /// When the rows were fetched (nil in snapshots saved before this field existed).
        var savedAt: Date? = nil
    }

    /// Older rows are dropped first, so `next` stays valid.
    static let maxItems = 600

    let name: String
    let loader: PagedLoader<FeedItem>
    private let didRestore: ([FeedItem]) async -> Void
    private var restoreAttempted = false
    /// When the rows on screen were fetched: the snapshot's own date after a restore, else the last change.
    private var dataDate: Date?
    /// `loader.revision` right after a restore; later revisions mean fresh data was fetched.
    private var restoredRevision: Int?

    init(name: String, loader: PagedLoader<FeedItem>, didRestore: @escaping ([FeedItem]) async -> Void = { _ in }) {
        self.name = name
        self.loader = loader
        self.didRestore = didRestore
    }

    var anchorKey: String { "home.\(name)" }
    private var snapshotName: String { "feed-\(name)" }

    /// Shows the cached list (once per launch) unless something was already loaded or it is too old.
    func restoreIfNeeded() async {
        guard !restoreAttempted else { return }
        guard loader.items.isEmpty else { restoreAttempted = true; return }
        let snapshot = await StateRestoration.shared.loadSnapshot(snapshotName, as: Snapshot.self)
        // Cancelled while reading (the screen went away): try again when it reappears.
        guard !Task.isCancelled else { return }
        restoreAttempted = true
        guard let snapshot, !snapshot.items.isEmpty else { return }
        guard HomeSnapshotPolicy.feed(savedAt: snapshot.savedAt) == .fresh else {
            // Days-old rows and cursor: start over, and the saved row position no longer means anything.
            StateRestoration.shared.removeSnapshot(snapshotName)
            StateRestoration.shared.setAnchor(nil, for: anchorKey)
            return
        }
        guard loader.items.isEmpty, !loader.isLoading else { return }
        loader.restore(items: snapshot.items, next: snapshot.next, isEnd: snapshot.isEnd)
        dataDate = snapshot.savedAt ?? Date(timeIntervalSince1970: 0)   // unknown age stays "old" when re-saved
        restoredRevision = loader.revision
        await didRestore(snapshot.items)
    }

    func itemsChanged() {
        guard !loader.items.isEmpty else { return }
        // Restoring a snapshot bumps `revision` once; skip writing the exact same file right back to disk.
        if loader.revision == restoredRevision { return }
        dataDate = Date()
        StateRestoration.shared.saveSnapshot(snapshotName, delay: 4.0) { [weak self] () -> Snapshot? in
            guard let self, !self.loader.items.isEmpty else { return nil }
            return Snapshot(items: Array(self.loader.items.suffix(Self.maxItems)), next: self.loader.nextURL,
                            isEnd: self.loader.isEnd, savedAt: self.dataDate ?? Date())
        }
    }

    /// Fresh content: the old row position no longer means anything.
    func didRefresh() {
        StateRestoration.shared.setAnchor(nil, for: anchorKey)
        itemsChanged()
    }
}

/// Same idea for the hot list.
@MainActor
final class HomeHotCache {
    struct Snapshot: Codable, Sendable {
        var items: [HotItem]
        /// When the list was fetched (nil in snapshots saved before this field existed).
        var savedAt: Date? = nil
    }

    static let anchorKey = "home.hot"
    private let model: HomeHotModel
    private var restoreAttempted = false
    private var dataDate: Date?
    private var restoredRevision: Int?

    init(model: HomeHotModel) { self.model = model }

    func restoreIfNeeded() async {
        guard !restoreAttempted else { return }
        guard model.items.isEmpty else { restoreAttempted = true; return }
        let snapshot = await StateRestoration.shared.loadSnapshot("hot", as: Snapshot.self)
        guard !Task.isCancelled else { return }
        restoreAttempted = true
        guard let snapshot, !snapshot.items.isEmpty, model.items.isEmpty else { return }
        // Older than the update interval: shown right away, but the model refetches (`load()` follows).
        model.restore(snapshot.items, stale: HomeSnapshotPolicy.hot(savedAt: snapshot.savedAt) == .stale)
        dataDate = snapshot.savedAt ?? Date(timeIntervalSince1970: 0)   // unknown age stays "old" when re-saved
        restoredRevision = model.revision
    }

    func itemsChanged() {
        guard !model.items.isEmpty else { return }
        if model.revision == restoredRevision { return }
        dataDate = Date()
        StateRestoration.shared.saveSnapshot("hot", delay: 4.0) { [weak self] () -> Snapshot? in
            guard let self, !self.model.items.isEmpty else { return nil }
            return Snapshot(items: self.model.items, savedAt: self.dataDate ?? Date())
        }
    }

    func didRefresh() {
        StateRestoration.shared.setAnchor(nil, for: Self.anchorKey)
        itemsChanged()
    }
}
