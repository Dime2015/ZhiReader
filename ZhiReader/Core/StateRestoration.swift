import Foundation
import UIKit

/// Everything the app remembers so a relaunch (swiped away, killed in the background, phone restarted)
/// comes back where the user left it.
///
/// * Small values (selected tab, home channel, per-tab navigation paths) live in `UserDefaults`.
/// * Per-screen scroll anchors ("first visible row" ids, reader block indexes) are one JSON file
///   (`positions.json`, LRU, capped at `maxAnchors`).
/// * Cached feed contents are separate JSON files so a big list never delays launch; they are read
///   off the main thread.
///
/// Writes are debounced and flushed immediately when the scene leaves the foreground. All file IO
/// (reads, writes, deletes, `clearAll`) runs in order on one serial queue, so a late debounced write
/// can't overwrite a newer flush, and nothing queued before `clearAll()` lands after it (epoch check).
/// Semantic bucket governing how long a saved scroll anchor remains valid.
enum ScrollRestoreKind: Equatable, Sendable {
    case home
    case homeDaily
    case dynamicFeed
    case history
    case library
    case document
}

/// Pure recency + frequency rules deciding whether a saved scroll position should be restored.
/// Expired positions are silently cleared so the screen opens at the newest top edge.
enum ScrollRestorePolicy {
    static let visitDedupeInterval: TimeInterval = 30 * 60
    static let dynamicFeedFrequencyWindow: TimeInterval = 7 * 86400
    static let dynamicFeedLowFreqTTL: TimeInterval = 6 * 3600
    static let dynamicFeedHighFreqTTL: TimeInterval = 48 * 3600
    static let dynamicFeedHardMaxAge: TimeInterval = 72 * 3600
    static let homeDailyMaxAge: TimeInterval = 24 * 3600
    static let historyMaxAge: TimeInterval = 30 * 60
    static let libraryFrequencyWindow: TimeInterval = 14 * 86400
    static let libraryLowFreqTTL: TimeInterval = 7 * 86400
    static let libraryHighFreqTTL: TimeInterval = 14 * 86400
    static let documentMaxAge: TimeInterval = 30 * 86400
    static let maxVisitRetention: TimeInterval = 14 * 86400

    static func kind(for key: String) -> ScrollRestoreKind {
        if key == "home.daily" { return .homeDaily }
        if key.hasPrefix("home.") { return .home }
        if key.hasPrefix("history.") { return .history }
        if key.hasPrefix("column.") || key.hasPrefix("collection.") { return .library }
        if key.hasPrefix("doc.") { return .document }
        if key.hasPrefix("person.") || key.hasPrefix("topic.") || key.hasPrefix("question.") {
            return .dynamicFeed
        }
        return .dynamicFeed
    }

    /// Collapses tab/sort sub-keys onto the owning page so visit frequency reflects the page itself.
    static func visitGroupKey(for key: String) -> String {
        if key.hasPrefix("person.") || key.hasPrefix("question.") {
            let parts = key.split(separator: ".", maxSplits: 2, omittingEmptySubsequences: false)
            if parts.count >= 2 {
                return "\(parts[0]).\(parts[1])"
            }
        }
        return key
    }

    static func maxAge(for kind: ScrollRestoreKind, recentVisits: [TimeInterval], now: Date = Date()) -> TimeInterval? {
        let nowTS = now.timeIntervalSince1970
        switch kind {
        case .home:
            // Managed by HomeSnapshotPolicy (hot 15 min / feed 6 h).
            return nil
        case .homeDaily:
            return homeDailyMaxAge
        case .history:
            return historyMaxAge
        case .document:
            return documentMaxAge
        case .dynamicFeed:
            let cutoff = nowTS - dynamicFeedFrequencyWindow
            let count = recentVisits.reduce(0) { $0 + ($1 >= cutoff && $1 <= nowTS + 300 ? 1 : 0) }
            if count >= 5 { return dynamicFeedHardMaxAge }
            if count >= 3 { return dynamicFeedHighFreqTTL }
            return dynamicFeedLowFreqTTL
        case .library:
            let cutoff = nowTS - libraryFrequencyWindow
            let count = recentVisits.reduce(0) { $0 + ($1 >= cutoff && $1 <= nowTS + 300 ? 1 : 0) }
            return count >= 3 ? libraryHighFreqTTL : libraryLowFreqTTL
        }
    }

    static func shouldRestore(key: String, savedAt: TimeInterval, recentVisits: [TimeInterval] = [], now: Date = Date()) -> Bool {
        let elapsed = now.timeIntervalSince1970 - savedAt
        if elapsed < 0 { return true }
        guard let limit = maxAge(for: kind(for: key), recentVisits: recentVisits, now: now) else {
            return true
        }
        return elapsed <= limit
    }

    static func appendVisit(_ timestamps: [TimeInterval], now: Date = Date(), maxCount: Int = 20) -> [TimeInterval] {
        let nowTS = now.timeIntervalSince1970
        let cutoff = nowTS - maxVisitRetention
        var kept = timestamps.filter { $0 >= cutoff && $0 <= nowTS + 300 }.sorted()
        if let last = kept.last, nowTS - last < visitDedupeInterval, nowTS >= last {
            return Array(kept.suffix(maxCount))
        }
        kept.append(nowTS)
        return Array(kept.suffix(maxCount))
    }
}

@MainActor
final class StateRestoration {
    static let shared = StateRestoration()

    static let maxAnchors = 1000
    static let maxVisitPages = 500

    private let defaults: UserDefaults
    private let directory: URL
    private var anchors: [String: Anchor] = [:]
    private var anchorsLoaded = false
    private var anchorsDirty = false
    private var visits: [String: [TimeInterval]] = [:]
    private var visitsLoaded = false
    private var visitsDirty = false
    private var pendingWrites: [String: (Bool) -> Void] = [:]
    private var pendingTasks: [String: Task<Void, Never>] = [:]
    /// Serial queue for every file read / write / delete under `directory`.
    private let io = DispatchQueue(label: "ZhiReader.StateRestoration.io", qos: .utility)
    private var activeBackgroundTask: UIBackgroundTaskIdentifier = .invalid
    /// Bumped by `clearAll()`; writes queued in an older epoch are dropped.
    private let epoch = RestorationEpoch()

    struct Anchor: Codable, Sendable {
        var value: String
        var at: TimeInterval
    }

    init(directory: URL? = nil, defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.directory = directory ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Restoration", isDirectory: true)
    }

    // MARK: Small values

    var selectedTab: String? {
        get { defaults.string(forKey: "restore.tab") }
        set { defaults.set(newValue, forKey: "restore.tab") }
    }

    var homeChannel: Int? {
        get { defaults.object(forKey: "restore.homeChannel") as? Int }
        set { defaults.set(newValue, forKey: "restore.homeChannel") }
    }

    /// Free-form small string (a segmented control, etc.).
    func string(for key: String) -> String? { defaults.string(forKey: "restore.s.\(key)") }
    func setString(_ value: String?, for key: String) { defaults.set(value, forKey: "restore.s.\(key)") }

    func pathData(for tab: String) -> Data? { defaults.data(forKey: "restore.path.\(tab)") }
    func setPathData(_ data: Data?, for tab: String) { defaults.set(data, forKey: "restore.path.\(tab)") }

    // MARK: Scroll anchors

    func anchor(for key: String) -> String? {
        loadAnchorsIfNeeded()
        return anchors[key]?.value
    }

    /// Returns the saved anchor only when allowed by `ScrollRestorePolicy`; otherwise silently clears it.
    func restorableAnchor(for key: String, now: Date = Date()) -> String? {
        loadAnchorsIfNeeded()
        guard let entry = anchors[key] else { return nil }
        let kind = ScrollRestorePolicy.kind(for: key)
        let recent: [TimeInterval]
        if kind == .dynamicFeed || kind == .library {
            loadVisitsIfNeeded()
            recent = visits[ScrollRestorePolicy.visitGroupKey(for: key)] ?? []
        } else {
            recent = []
        }
        if ScrollRestorePolicy.shouldRestore(key: key, savedAt: entry.at, recentVisits: recent, now: now) {
            return entry.value
        }
        setAnchor(nil, for: key, at: now)
        return nil
    }

    func recordVisit(for key: String, now: Date = Date()) {
        let kind = ScrollRestorePolicy.kind(for: key)
        guard kind == .dynamicFeed || kind == .library else { return }
        loadVisitsIfNeeded()
        let groupKey = ScrollRestorePolicy.visitGroupKey(for: key)
        let existing = visits[groupKey] ?? []
        let updated = ScrollRestorePolicy.appendVisit(existing, now: now)
        guard updated != existing else { return }
        visits[groupKey] = updated
        visitsDirty = true
        schedule("visits", delay: 2.0) { [weak self] sync in self?.writeVisits(sync: sync) }
    }

    func setAnchor(_ value: String?, for key: String, at date: Date = Date()) {
        loadAnchorsIfNeeded()
        if let value {
            if anchors[key]?.value == value { return }
            anchors[key] = Anchor(value: value, at: date.timeIntervalSince1970)
        } else {
            guard anchors.removeValue(forKey: key) != nil else { return }
        }
        anchorsDirty = true
        schedule("positions", delay: 1.0) { [weak self] sync in self?.writeAnchors(sync: sync) }
    }

    private var anchorsURL: URL { directory.appendingPathComponent("positions.json") }
    private var visitsURL: URL { directory.appendingPathComponent("visits.json") }

    /// Preloads `positions.json` and `visits.json` off the main thread at launch; falls back safely if queried earlier.
    func preloadAnchors() {
        guard !anchorsLoaded || !visitsLoaded else { return }
        let aURL = anchorsURL
        let vURL = visitsURL
        let needAnchors = !anchorsLoaded
        let needVisits = !visitsLoaded
        io.async(qos: .userInitiated) { [weak self] in
            let decodedAnchors: [String: Anchor]? = needAnchors
                ? (try? Data(contentsOf: aURL)).flatMap { try? JSONDecoder().decode([String: Anchor].self, from: $0) }
                : nil
            let decodedVisits: [String: [TimeInterval]]? = needVisits
                ? (try? Data(contentsOf: vURL)).flatMap { try? JSONDecoder().decode([String: [TimeInterval]].self, from: $0) }
                : nil
            Task { @MainActor [weak self] in
                guard let self else { return }
                if needAnchors, !self.anchorsLoaded {
                    self.anchorsLoaded = true
                    if let decodedAnchors { self.anchors = decodedAnchors }
                }
                if needVisits, !self.visitsLoaded {
                    self.visitsLoaded = true
                    if let decodedVisits { self.visits = decodedVisits }
                }
            }
        }
    }

    private func loadAnchorsIfNeeded() {
        guard !anchorsLoaded else { return }
        anchorsLoaded = true
        if let data = try? Data(contentsOf: anchorsURL),
           let decoded = try? JSONDecoder().decode([String: Anchor].self, from: data) {
            anchors = decoded
        }
    }

    private func loadVisitsIfNeeded() {
        guard !visitsLoaded else { return }
        visitsLoaded = true
        if let data = try? Data(contentsOf: visitsURL),
           let decoded = try? JSONDecoder().decode([String: [TimeInterval]].self, from: data) {
            visits = decoded
        }
    }

    private func writeAnchors(sync: Bool) {
        guard anchorsDirty else { return }
        anchorsDirty = false
        if anchors.count > Self.maxAnchors {
            let stale = anchors.sorted { $0.value.at < $1.value.at }.prefix(anchors.count - Self.maxAnchors)
            for (key, _) in stale { anchors.removeValue(forKey: key) }
        }
        // A value copy; encoded on the IO queue.
        enqueue(anchors, to: anchorsURL, sync: sync)
    }

    private func writeVisits(sync: Bool) {
        guard visitsDirty else { return }
        visitsDirty = false
        if visits.count > Self.maxVisitPages {
            let stale = visits.sorted { ($0.value.max() ?? 0) < ($1.value.max() ?? 0) }
                .prefix(visits.count - Self.maxVisitPages)
            for (key, _) in stale { visits.removeValue(forKey: key) }
        }
        enqueue(visits, to: visitsURL, sync: sync)
    }

    // MARK: Cached lists

    /// Reads a cached value off the main thread (on the IO queue, so it sees every write queued before it).
    func loadSnapshot<T: Decodable & Sendable>(_ name: String, as type: T.Type) async -> T? {
        let url = directory.appendingPathComponent("\(name).json")
        let io = io
        return await withCheckedContinuation { (continuation: CheckedContinuation<T?, Never>) in
            io.async(qos: .userInitiated) {
                let value = (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(T.self, from: $0) }
                continuation.resume(returning: value)
            }
        }
    }

    /// Debounced; `make` runs on the main actor when the write fires (or on `flush()`).
    /// Non-`Sendable` values are encoded on the main actor; `Sendable` ones use the overload below.
    func saveSnapshot<T: Encodable>(_ name: String, delay: TimeInterval = 1.5, _ make: @escaping @MainActor () -> T?) {
        let url = directory.appendingPathComponent("\(name).json")
        schedule("snapshot.\(name)", delay: delay) { [weak self] sync in
            guard let value = make(), let data = try? JSONEncoder().encode(value) else { return }
            self?.enqueue(data: data, to: url, sync: sync)
        }
    }

    /// Debounced; `make` runs on the main actor, the (value-type) result is JSON-encoded on the IO queue.
    func saveSnapshot<T: Encodable & Sendable>(_ name: String, delay: TimeInterval = 1.5, _ make: @escaping @MainActor () -> T?) {
        let url = directory.appendingPathComponent("\(name).json")
        schedule("snapshot.\(name)", delay: delay) { [weak self] sync in
            guard let value = make() else { return }
            self?.enqueue(value, to: url, sync: sync)
        }
    }

    func removeSnapshot(_ name: String) {
        pendingWrites["snapshot.\(name)"] = nil
        pendingTasks["snapshot.\(name)"]?.cancel()
        pendingTasks["snapshot.\(name)"] = nil
        let url = directory.appendingPathComponent("\(name).json")
        io.async { try? FileManager.default.removeItem(at: url) }
    }

    /// Forgets everything (logout): cached feeds are personal and the next account must not see them.
    func clearAll() {
        for task in pendingTasks.values { task.cancel() }
        pendingTasks = [:]
        pendingWrites = [:]
        anchors = [:]
        anchorsLoaded = true
        anchorsDirty = false
        visits = [:]
        visitsLoaded = true
        visitsDirty = false
        // Writes already queued for the previous account are dropped; the delete runs after them.
        epoch.bump()
        let directory = directory
        io.async { try? FileManager.default.removeItem(at: directory) }
        selectedTab = nil
        homeChannel = nil
        for key in defaults.dictionaryRepresentation().keys where key.hasPrefix("restore.") {
            defaults.removeObject(forKey: key)
        }
    }

    // MARK: Writing

    /// Runs every pending debounced write synchronously (used by tests and callers needing immediate durability).
    func flush() {
        let writes = pendingWrites
        pendingWrites = [:]
        for task in pendingTasks.values { task.cancel() }
        pendingTasks = [:]
        for (_, run) in writes { run(true) }
        writeAnchors(sync: true)
        writeVisits(sync: true)
        // The on-device reading history debounces its writes too; persist it on the same occasion.
        LocalHistoryStore.shared.flush()
    }

    /// Asynchronously flushes pending writes under a short background task without stalling `@MainActor`.
    func flushInBackground() {
        let hasWork = !pendingWrites.isEmpty || anchorsDirty || visitsDirty || LocalHistoryStore.shared.hasPendingWrite
        let writes = pendingWrites
        pendingWrites = [:]
        for task in pendingTasks.values { task.cancel() }
        pendingTasks = [:]
        for (_, run) in writes { run(false) }
        writeAnchors(sync: false)
        writeVisits(sync: false)

        guard hasWork else {
            LocalHistoryStore.shared.flushAsync()
            return
        }

        endActiveBackgroundTask()
        let app = UIApplication.shared
        activeBackgroundTask = app.beginBackgroundTask(withName: "ZhiReader.RestorationFlush") { [weak self] in
            MainActor.assumeIsolated { self?.endActiveBackgroundTask() }
        }

        let group = DispatchGroup()
        group.enter()
        io.async { group.leave() }

        group.enter()
        LocalHistoryStore.shared.flushAsync { group.leave() }

        group.enter()
        AnswerDraft.flushAsync { group.leave() }

        group.notify(queue: .main) { [weak self] in
            MainActor.assumeIsolated { self?.endActiveBackgroundTask() }
        }
    }

    private func endActiveBackgroundTask() {
        guard activeBackgroundTask != .invalid else { return }
        let id = activeBackgroundTask
        activeBackgroundTask = .invalid
        UIApplication.shared.endBackgroundTask(id)
    }

    private func schedule(_ id: String, delay: TimeInterval, _ run: @escaping (Bool) -> Void) {
        pendingWrites[id] = run
        pendingTasks[id]?.cancel()
        pendingTasks[id] = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled, let self, let run = self.pendingWrites.removeValue(forKey: id) else { return }
            self.pendingTasks[id] = nil
            run(false)
        }
    }

    /// Encodes `value` and writes it on the IO queue (waits for it when `sync`, e.g. on backgrounding).
    private func enqueue<T: Encodable & Sendable>(_ value: T, to url: URL, sync: Bool) {
        let directory = directory
        let epoch = epoch
        let expected = epoch.current
        if sync {
            io.sync { Self.persist(try? JSONEncoder().encode(value), to: url, directory: directory, epoch: epoch, expected: expected) }
        } else {
            io.async { Self.persist(try? JSONEncoder().encode(value), to: url, directory: directory, epoch: epoch, expected: expected) }
        }
    }

    /// Writes already-encoded `data` on the IO queue.
    private func enqueue(data: Data, to url: URL, sync: Bool) {
        let directory = directory
        let epoch = epoch
        let expected = epoch.current
        if sync {
            io.sync { Self.persist(data, to: url, directory: directory, epoch: epoch, expected: expected) }
        } else {
            io.async { Self.persist(data, to: url, directory: directory, epoch: epoch, expected: expected) }
        }
    }

    /// Runs on the IO queue. A write queued before the latest `clearAll()` is dropped.
    nonisolated private static func persist(_ data: Data?, to url: URL, directory: URL, epoch: RestorationEpoch, expected: Int) {
        guard epoch.current == expected, let data else { return }
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? data.write(to: url, options: .atomic)
    }
}

/// Lock-protected counter shared between the main actor and `StateRestoration`'s IO queue.
final class RestorationEpoch: @unchecked Sendable {
    private let lock = NSLock()
    private var value = 0

    var current: Int {
        lock.lock()
        defer { lock.unlock() }
        return value
    }

    func bump() {
        lock.lock()
        value += 1
        lock.unlock()
    }
}
