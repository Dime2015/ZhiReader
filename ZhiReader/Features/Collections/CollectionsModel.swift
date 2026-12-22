import Foundation
import Observation

/// Sort order of the folder grid.
enum CollectionSort: String, CaseIterable, Identifiable {
    case updated, count
    var id: String { rawValue }
    var label: String {
        switch self {
        case .updated: "最近更新"
        case .count: "内容最多"
        }
    }

    func apply(_ folders: [CollectionFolder]) -> [CollectionFolder] {
        switch self {
        case .updated:
            // Stable: folders without a date keep their server order, after the dated ones.
            return folders.enumerated().sorted { a, b in
                switch (a.element.updatedAt, b.element.updatedAt) {
                case let (x?, y?): return x != y ? x > y : a.offset < b.offset
                case (_?, nil): return true
                case (nil, _?): return false
                case (nil, nil): return a.offset < b.offset
                }
            }.map(\.element)
        case .count:
            return folders.enumerated().sorted { a, b in
                a.element.itemCount != b.element.itemCount ? a.element.itemCount > b.element.itemCount : a.offset < b.offset
            }.map(\.element)
        }
    }
}

/// One "最近收藏" row: an item, the folder it went into and when.
struct RecentCollected: Identifiable, Hashable {
    var item: FeedItem
    var folderTitle: String
    var id: String { item.ref.kind.rawValue + "-" + item.ref.id }
}

/// Pure layout decisions of the 收藏 tab, separated from the views so they can be tested.
enum CollectionsLayout {
    /// How many rows "最近收藏" shows; every folder preview fetches at least this many items so the newest
    /// ones across all folders are found no matter which folder they are in.
    static let recentLimit = 4

    /// The default folder (Zhihu's `is_default`), else the first one.
    static func hero(in folders: [CollectionFolder]) -> CollectionFolder? {
        folders.first(where: \.isDefault) ?? folders.first
    }

    /// Everything except the hero, in the requested order.
    static func grid(_ folders: [CollectionFolder], hero: CollectionFolder?, sort: CollectionSort) -> [CollectionFolder] {
        sort.apply(folders.filter { $0.id != hero?.id })
    }

    /// Newest collected items across the fetched folder previews (deduplicated, undated last).
    static func recent(folders: [CollectionFolder], previews: [String: [FeedItem]], limit: Int = CollectionsLayout.recentLimit) -> [RecentCollected] {
        var seen = Set<String>()
        var rows: [RecentCollected] = []
        for folder in folders {
            for item in previews[folder.id] ?? [] {
                let row = RecentCollected(item: item, folderTitle: folder.title)
                if seen.insert(row.id).inserted { rows.append(row) }
            }
        }
        let sorted = rows.enumerated().sorted { a, b in
            switch (a.element.item.date, b.element.item.date) {
            case let (x?, y?): return x != y ? x > y : a.offset < b.offset
            case (_?, nil): return true
            case (nil, _?): return false
            case (nil, nil): return a.offset < b.offset
            }
        }
        return Array(sorted.map(\.element).prefix(limit))
    }

    /// "7 个收藏夹 · 214 条内容"; `+` when more folders are still to load.
    static func caption(folders: [CollectionFolder], isEnd: Bool) -> String? {
        guard !folders.isEmpty else { return nil }
        let plus = isEnd ? "" : "+"
        let total = folders.reduce(0) { $0 + $1.itemCount }
        return "\(folders.count)\(plus) 个收藏夹 · \(total)\(plus) 条内容"
    }

    /// "今天", "昨天", "3 天前", "上周", "10 月 12 日".
    static func updatedLabel(_ date: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
        if calendar.isDate(date, inSameDayAs: now) { return "今天" }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)).day ?? 0
        switch days {
        case ..<0: return "今天"
        case 1: return "昨天"
        case 2..<7: return "\(days) 天前"
        case 7..<14: return "上周"
        default:
            let parts = calendar.dateComponents([.year, .month, .day], from: date)
            if parts.year == calendar.component(.year, from: now) { return "\(parts.month ?? 0) 月 \(parts.day ?? 0) 日" }
            return "\(parts.year ?? 0) 年 \(parts.month ?? 0) 月 \(parts.day ?? 0) 日"
        }
    }
}

/// In-memory cache of each folder's newest items, filled lazily as cards appear.
/// At most `maxConcurrent` requests run at once; the list never waits for them.
@MainActor
@Observable
final class CollectionPreviewStore {
    private(set) var previews: [String: [FeedItem]] = [:]
    @ObservationIgnored private var requested = Set<String>()
    @ObservationIgnored private var queue: [String] = []
    @ObservationIgnored private var running = 0
    @ObservationIgnored private var generation = 0
    private let maxConcurrent = 3
    private let limit = CollectionsLayout.recentLimit
    @ObservationIgnored private var tasks: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private var pendingPreviews: [String: [FeedItem]] = [:]
    @ObservationIgnored private var flushTask: Task<Void, Never>?
    @ObservationIgnored private let fetch: (String, Int) async throws -> [FeedItem]

    init(fetch: @escaping (String, Int) async throws -> [FeedItem]) {
        self.fetch = fetch
    }

    func items(for folderID: String) -> [FeedItem]? { previews[folderID] ?? pendingPreviews[folderID] }

    /// Queue a folder; no-op if already fetched or in flight.
    func ensure(_ folderID: String) {
        guard requested.insert(folderID).inserted else { return }
        queue.append(folderID)
        pump()
    }

    /// Queue several folders (e.g. the first ones after a refresh, whose cards don't re-appear).
    func ensure(_ folderIDs: [String]) {
        for id in folderIDs { ensure(id) }
    }

    /// Forget everything (pull to refresh); requests still running are cancelled.
    func reset() {
        clear()
    }

    /// Cancels in-flight preview fetches and releases cached preview items.
    func clear() {
        generation += 1
        flushTask?.cancel()
        flushTask = nil
        tasks.values.forEach { $0.cancel() }
        tasks.removeAll()
        pendingPreviews.removeAll()
        previews = [:]
        requested = []
        queue = []
        running = 0
    }

    private func pump() {
        while running < maxConcurrent, !queue.isEmpty {
            let id = queue.removeFirst()
            running += 1
            let gen = generation
            tasks[id] = Task { [weak self, fetch, limit] in
                let result = try? await fetch(id, limit)
                guard let self, gen == self.generation else { return }
                self.tasks[id] = nil
                self.running -= 1
                if let result {
                    self.pendingPreviews[id] = result
                    self.scheduleFlush(gen: gen)
                } else {
                    self.requested.remove(id) // allow a retry when the card appears again
                }
                self.pump()
            }
        }
    }

    private func scheduleFlush(gen: Int) {
        if running == 0, queue.isEmpty {
            flushPendingPreviews(gen: gen)
            return
        }
        guard flushTask == nil else { return }
        flushTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(120))
            guard let self, !Task.isCancelled else { return }
            self.flushPendingPreviews(gen: gen)
        }
    }

    private func flushPendingPreviews(gen: Int) {
        flushTask?.cancel()
        flushTask = nil
        guard gen == generation, !pendingPreviews.isEmpty else { return }
        var merged = previews
        for (id, items) in pendingPreviews {
            merged[id] = items
        }
        pendingPreviews.removeAll()
        previews = merged
    }
}
