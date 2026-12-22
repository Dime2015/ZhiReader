import SwiftUI

/// Id of the zero-height row at the top of the home lists; scrolling to it means "top".
let homeTopAnchor = "home-top-anchor"

/// Pure anchor-tracking state machine for `RememberedScrollPosition`.
/// Protects the logical topmost row ID from transient `nil` reports and mid-rotation layout churn.
struct ScrollAnchorState: Equatable {
    var stableAnchor: String?
    var dirty = false
    var isTracking = false
    var isResizing = false

    static func effectiveAnchor(for id: String?, protectedTopIDs: Set<String>) -> String? {
        guard let id, id != homeTopAnchor, !protectedTopIDs.contains(id) else { return nil }
        return id
    }

    mutating func didObserveTop(_ id: String?, isScrolling: Bool, protectedTopIDs: Set<String>) {
        guard isTracking, !isResizing else { return }
        if let id {
            let next = Self.effectiveAnchor(for: id, protectedTopIDs: protectedTopIDs)
            stableAnchor = next
            dirty = true
        } else if isScrolling {
            stableAnchor = nil
            dirty = true
        }
    }

    mutating func beginResize(currentTopID: String?, protectedTopIDs: Set<String>) -> String? {
        guard isTracking else { return nil }
        let anchor = stableAnchor ?? Self.effectiveAnchor(for: currentTopID, protectedTopIDs: protectedTopIDs)
        isResizing = true
        dirty = false
        if let anchor { stableAnchor = anchor }
        return anchor
    }

    mutating func endResize() {
        isResizing = false
    }

    mutating func consumeDirtyAnchor() -> (shouldSave: Bool, anchor: String?) {
        guard isTracking, !isResizing, dirty else { return (false, nil) }
        dirty = false
        return (true, stableAnchor)
    }
}

/// Remembers the first visible row of a scroll view (`List`, or a `LazyVStack` marked with
/// `.scrollTargetLayout()`) under `key` and scrolls back to it the next time the screen is created.
///
/// The screen's own first-load call goes into `load`; once it finished the saved anchor is passed to
/// `ensure`, which makes sure that row exists (loading further pages if needed) and returns whether it
/// does. Row ids must be the `ForEach` identities. Until the restore attempt is over nothing is saved,
/// so the transient "first row" the scroll view reports while laying out never overwrites the anchor.
///
/// The attempt counts as done only if it was not cancelled (e.g. the user switched tabs before the first
/// page arrived); otherwise it runs again when the screen reappears. It runs again for a new `key`, and
/// it never moves the list once the user has scrolled it themselves.
struct RememberedScrollPosition: ViewModifier {
    let key: String
    let protectedTopIDs: Set<String>
    let load: () async -> Void
    let ensure: (String) async -> Bool

    @State private var position = ScrollPosition(idType: String.self)
    @State private var anchorState = ScrollAnchorState()
    @State private var isScrolling = false
    @State private var reanchorTask: Task<Void, Never>?
    /// The key whose restore attempt completed (nil: none yet).
    @State private var restoredKey: String?
    @State private var userScrolled = false
    @Environment(\.layoutMetrics) private var layoutMetrics

    func body(content: Content) -> some View {
        content
            .scrollPosition($position, anchor: .top)
            .onScrollPhaseChange { _, phase in
                isScrolling = (phase == .interacting || phase == .decelerating)
                if phase == .interacting {
                    userScrolled = true
                    reanchorTask?.cancel()
                    reanchorTask = nil
                    if anchorState.isResizing { anchorState.endResize() }
                }
                if phase == .idle {
                    if anchorState.isTracking, !anchorState.isResizing,
                       let liveID = position.viewID(type: String.self) {
                        anchorState.didObserveTop(liveID, isScrolling: false, protectedTopIDs: protectedTopIDs)
                    }
                    let result = anchorState.consumeDirtyAnchor()
                    if result.shouldSave {
                        StateRestoration.shared.setAnchor(result.anchor, for: key)
                    }
                }
            }
            .onChange(of: position.viewID(type: String.self)) { _, newID in
                anchorState.didObserveTop(newID, isScrolling: isScrolling, protectedTopIDs: protectedTopIDs)
            }
            .onChange(of: layoutMetrics.mode) { oldMode, newMode in
                guard oldMode != newMode, restoredKey == key, anchorState.isTracking else { return }
                guard let anchor = anchorState.beginResize(
                    currentTopID: position.viewID(type: String.self),
                    protectedTopIDs: protectedTopIDs
                ) else {
                    anchorState.endResize()
                    return
                }
                userScrolled = false
                StateRestoration.shared.setAnchor(anchor, for: key)
                reanchorTask?.cancel()
                reanchorTask = Task {
                    try? await Task.sleep(for: .milliseconds(80))
                    guard !Task.isCancelled, !userScrolled else {
                        anchorState.endResize()
                        return
                    }
                    position.scrollTo(id: anchor, anchor: .top)
                    try? await Task.sleep(for: .milliseconds(240))
                    guard !Task.isCancelled, !userScrolled else {
                        anchorState.endResize()
                        return
                    }
                    if position.viewID(type: String.self) != anchor {
                        position.scrollTo(id: anchor, anchor: .top)
                    }
                    try? await Task.sleep(for: .milliseconds(80))
                    guard !Task.isCancelled else { return }
                    anchorState.endResize()
                }
            }
            .onDisappear {
                reanchorTask?.cancel()
                reanchorTask = nil
                let result = anchorState.consumeDirtyAnchor()
                if result.shouldSave {
                    StateRestoration.shared.setAnchor(result.anchor, for: key)
                }
                if anchorState.isResizing { anchorState.endResize() }
            }
            .task(id: key) {
                guard restoredKey != key else { return }
                let key = key
                anchorState = ScrollAnchorState()
                isScrolling = false
                userScrolled = false
                // Evaluate expiration against prior visits before recording the current visit.
                let saved = StateRestoration.shared.restorableAnchor(for: key)
                StateRestoration.shared.recordVisit(for: key)
                await load()
                guard !Task.isCancelled else { return }
                if !userScrolled, let saved {
                    if protectedTopIDs.contains(saved) {
                        StateRestoration.shared.setAnchor(nil, for: key)
                    } else if await ensure(saved) {
                        // Let the rows lay out before moving.
                        try? await Task.sleep(for: .milliseconds(60))
                        guard !Task.isCancelled else { return }
                        if !userScrolled { position.scrollTo(id: saved, anchor: .top) }
                        try? await Task.sleep(for: .milliseconds(160))
                        guard !Task.isCancelled else { return }
                        if !userScrolled, position.viewID(type: String.self) != saved {
                            position.scrollTo(id: saved, anchor: .top)
                        }
                        if !userScrolled { anchorState.stableAnchor = saved }
                    }
                }
                guard !Task.isCancelled else { return }
                restoredKey = key
                anchorState.isTracking = true
            }
    }
}

extension View {
    func rememberingScrollPosition(
        key: String,
        protectedTopIDs: Set<String> = [],
        load: @escaping () async -> Void,
        ensure: @escaping (String) async -> Bool
    ) -> some View {
        modifier(RememberedScrollPosition(key: key, protectedTopIDs: protectedTopIDs, load: load, ensure: ensure))
    }

    /// For paged lists whose row ids are strings: `loader.loadFirst()` then page in until the saved row exists.
    func rememberingScrollPosition<Item: Identifiable>(
        key: String,
        protectedTopIDs: Set<String> = [],
        loader: PagedLoader<Item>
    ) -> some View where Item.ID == String {
        rememberingScrollPosition(key: key, protectedTopIDs: protectedTopIDs, load: { await loader.loadFirst() }, ensure: { await loader.loadUntil(id: $0) })
    }
}

// MARK: - Lists

/// `List` doesn't report `scrollPosition(id:)`, so rows tell a tracker when they appear / disappear
/// (`.trackedRow(id)`) and the first visible id is derived from the list's row order.
final class RowVisibilityTracker {
    var ids: [String] = [] {
        didSet {
            guard ids != oldValue else { return }
            var index: [String: Int] = [:]
            index.reserveCapacity(ids.count)
            for (i, id) in ids.enumerated() where index[id] == nil { index[id] = i }
            indexByID = index
        }
    }
    var isTracking = false
    /// When true, being at the first row (`ids.first`) saves `nil` so restoration opens at the top
    /// (preserving any header above the first row) instead of scrolling past the header.
    var clearsOnFirstItem = true
    var onFirstVisibleChange: ((String?) -> Void)?
    private var visible: Set<String> = []
    private var last: String?
    private var hasReported = false
    /// Position of each id in `ids`, rebuilt only when `ids` changes.
    private var indexByID: [String: Int] = [:]

    var currentAnchor: String? {
        if hasReported { return last }
        guard let minIndex = visible.compactMap({ indexByID[$0] }).min() else { return nil }
        return (clearsOnFirstItem && minIndex == 0) ? nil : ids[minIndex]
    }

    func appeared(_ id: String) {
        visible.insert(id)
        update()
    }

    func disappeared(_ id: String) {
        visible.remove(id)
        update()
    }

    /// Reports the current topmost visible row (if any) once, e.g. when a scroll comes to rest.
    func flush() {
        update(force: true)
    }

    func reset() {
        visible.removeAll()
        last = nil
        hasReported = false
    }

    private func update(force: Bool = false) {
        guard (isTracking || force), !visible.isEmpty else { return }
        guard let minIndex = visible.compactMap({ indexByID[$0] }).min() else { return }
        let anchor: String? = (clearsOnFirstItem && minIndex == 0) ? nil : ids[minIndex]
        guard !hasReported || anchor != last else { return }
        hasReported = true
        last = anchor
        onFirstVisibleChange?(anchor)
    }
}

private struct RowTrackerKey: EnvironmentKey {
    static let defaultValue: RowVisibilityTracker? = nil
}

extension EnvironmentValues {
    var rowTracker: RowVisibilityTracker? {
        get { self[RowTrackerKey.self] }
        set { self[RowTrackerKey.self] = newValue }
    }
}

private struct TrackedRow: ViewModifier {
    let id: String
    @Environment(\.rowTracker) private var tracker

    func body(content: Content) -> some View {
        content
            .onAppear { tracker?.appeared(id) }
            .onDisappear { tracker?.disappeared(id) }
    }
}

struct RememberedListPosition: ViewModifier {
    let key: String
    /// Row ids in display order (the same ids the rows pass to `.trackedRow`).
    let ids: [String]
    let load: () async -> Void
    let ensure: (String) async -> Bool

    @State private var tracker = RowVisibilityTracker()
    /// The key whose restore attempt completed (nil: none yet). A cancelled attempt is retried on reappear;
    /// a new `key` (e.g. PersonView switching tabs) gets its own attempt and saves under the new key.
    @State private var restoredKey: String?
    @State private var userScrolled = false
    @State private var isScrolling = false
    @State private var reanchorTask: Task<Void, Never>?
    @Environment(\.layoutMetrics) private var layoutMetrics

    func body(content: Content) -> some View {
        tracker.ids = ids
        return ScrollViewReader { proxy in
            content
                .environment(\.rowTracker, tracker)
                .onScrollPhaseChange { _, phase in
                    if phase == .interacting {
                        userScrolled = true
                        reanchorTask?.cancel()
                        reanchorTask = nil
                    }
                    guard restoredKey == key else { return }
                    if phase == .idle {
                        if isScrolling {
                            tracker.flush()
                            isScrolling = false
                        }
                        // Ignore cell onDisappear cascades during navigation push/pop while idle.
                        tracker.isTracking = false
                    } else {
                        isScrolling = true
                        tracker.isTracking = true
                    }
                }
                .onChange(of: layoutMetrics.mode) { oldMode, newMode in
                    guard oldMode != newMode, restoredKey == key, let anchor = tracker.currentAnchor else { return }
                    userScrolled = false
                    reanchorTask?.cancel()
                    reanchorTask = Task {
                        try? await Task.sleep(for: .milliseconds(80))
                        guard !Task.isCancelled, !userScrolled else { return }
                        proxy.scrollTo(anchor, anchor: .top)
                        try? await Task.sleep(for: .milliseconds(240))
                        guard !Task.isCancelled, !userScrolled else { return }
                        proxy.scrollTo(anchor, anchor: .top)
                    }
                }
                .onDisappear {
                    reanchorTask?.cancel()
                    reanchorTask = nil
                    tracker.isTracking = false
                    isScrolling = false
                }
                .task(id: key) {
                    guard restoredKey != key else { return }
                    let key = key
                    tracker.isTracking = false
                    isScrolling = false
                    tracker.onFirstVisibleChange = { id in
                        StateRestoration.shared.setAnchor(id, for: key)
                    }
                    userScrolled = false
                    let saved = StateRestoration.shared.restorableAnchor(for: key)
                    StateRestoration.shared.recordVisit(for: key)
                    await load()
                    guard !Task.isCancelled else { return }
                    if !userScrolled, let saved, await ensure(saved) {
                        try? await Task.sleep(for: .milliseconds(80))
                        guard !Task.isCancelled else { return }
                        if !userScrolled { proxy.scrollTo(saved, anchor: .top) }
                        try? await Task.sleep(for: .milliseconds(250))
                    }
                    guard !Task.isCancelled else { return }
                    restoredKey = key
                }
        }
    }
}

extension View {
    func trackedRow(_ id: String) -> some View { modifier(TrackedRow(id: id)) }

    func rememberingListPosition(
        key: String,
        ids: [String],
        load: @escaping () async -> Void,
        ensure: @escaping (String) async -> Bool
    ) -> some View {
        modifier(RememberedListPosition(key: key, ids: ids, load: load, ensure: ensure))
    }

    func rememberingListPosition<Item: Identifiable>(key: String, ids: [String], loader: PagedLoader<Item>) -> some View where Item.ID == String {
        rememberingListPosition(key: key, ids: ids, load: { await loader.loadFirst() }, ensure: { await loader.loadUntil(id: $0) })
    }
}
