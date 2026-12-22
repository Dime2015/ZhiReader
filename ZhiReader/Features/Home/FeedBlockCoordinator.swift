import SwiftUI

/// Drives the "…" menu on feed cards: hides single items, adds filter rules, and offers undo.
/// Lives in `HomeStore`; views read it through `\.feedBlocker`.
@MainActor
@Observable
final class FeedBlockCoordinator {
    struct Toast: Identifiable {
        let id = UUID()
        var message: String
        /// Nil for a plain notice (no 撤销 button).
        var undo: (() -> Void)? = nil
    }

    /// Items the user marked 不感兴趣, as `FeedItem.dedupeKey`s (oldest first, persisted).
    private(set) var hiddenKeys: [String] {
        didSet {
            hiddenKeySet = Set(hiddenKeys)
            hiddenRevision &+= 1
        }
    }
    /// Mirror of `hiddenKeys` for O(1) lookups in the per-row filter (kept in sync by `hiddenKeys.didSet`).
    private(set) var hiddenKeySet: Set<String>
    private(set) var hiddenRevision = 0
    private(set) var toast: Toast?
    var keywordPromptPresented = false
    var keywordDraft = ""

    static let maxHidden = 500
    static let defaultsKey = "feed.hiddenKeys"

    @ObservationIgnored private let getFilter: () -> ContentFilter
    @ObservationIgnored private let setFilter: (ContentFilter) -> Void
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let toastDuration: Duration
    @ObservationIgnored private var dismissTask: Task<Void, Never>?
    @ObservationIgnored private var cachedFilter: ContentFilter?
    @ObservationIgnored private var cachedCompiled: CompiledFilter?

    init(getFilter: @escaping () -> ContentFilter, setFilter: @escaping (ContentFilter) -> Void,
         defaults: UserDefaults = .standard, toastDuration: Duration = .seconds(6)) {
        self.getFilter = getFilter
        self.setFilter = setFilter
        self.defaults = defaults
        self.toastDuration = toastDuration
        let stored = defaults.stringArray(forKey: Self.defaultsKey) ?? []
        hiddenKeys = stored
        hiddenKeySet = Set(stored)
    }

    convenience init(settings: AppSettings) {
        self.init(getFilter: { settings.filter }, setFilter: { settings.filter = $0 })
    }

    // MARK: Visibility

    /// Current content filter snapshot (reads the underlying rule source once).
    var currentFilter: ContentFilter { getFilter() }

    /// Combined check used by list views and by the loaders' page filter.
    func allows(_ item: FeedItem) -> Bool {
        guard !hiddenKeySet.contains(item.dedupeKey) else { return false }
        return compiledFilter().allows(item)
    }

    private func compiledFilter() -> CompiledFilter {
        let filter = getFilter()
        if filter != cachedFilter || cachedCompiled == nil {
            cachedFilter = filter
            cachedCompiled = CompiledFilter(filter)
        }
        return cachedCompiled!
    }

    // MARK: Menu content

    func blockableAuthor(of item: FeedItem) -> Author? {
        guard let author = item.author, !author.urlToken.isEmpty else { return nil }
        return author
    }

    // MARK: Actions

    func notInterested(_ item: FeedItem) {
        let key = item.dedupeKey
        guard !hiddenKeySet.contains(key) else { return }
        withAnimation(.easeOut(duration: 0.25)) {
            hiddenKeys.append(key)
            if hiddenKeys.count > Self.maxHidden { hiddenKeys.removeFirst(hiddenKeys.count - Self.maxHidden) }
        }
        persistHidden()
        show("已隐藏这条内容。") { [weak self] in
            self?.hiddenKeys.removeAll { $0 == key }
            self?.persistHidden()
        }
    }

    func blockAuthor(of item: FeedItem) {
        guard let author = blockableAuthor(of: item) else { return }
        apply(.author(token: author.urlToken),
              message: "已屏蔽 \(author.name)")
    }

    func blockTopic(of item: FeedItem) {
        guard let topic = item.primaryTopic else { return }
        var filter = getFilter()
        let before = filter
        let added = filter.blockTopic(id: topic.id, name: topic.name)
        // Already blocked: nothing to announce, but a missing display name is still filled in.
        guard added else {
            if filter != before { setFilter(filter) }
            return
        }
        withAnimation(.easeOut(duration: 0.25)) { setFilter(filter) }
        show("已不看「\(topic.name)」") { [weak self] in
            guard let self else { return }
            var filter = self.getFilter()
            filter.remove(.topic(id: topic.id))   // also forgets the stored name
            self.setFilter(filter)
        }
    }

    func promptKeyword() {
        keywordDraft = ""
        keywordPromptPresented = true
    }

    func commitKeyword() {
        let word = keywordDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        keywordDraft = ""
        guard !word.isEmpty else { return }
        apply(.keyword(word), message: "已屏蔽「\(word)」")
    }

    func undo() {
        guard let toast else { return }
        withAnimation(.easeOut(duration: 0.25)) {
            toast.undo?()
            self.toast = nil
        }
        dismissTask?.cancel()
    }

    /// A plain transient message (no 撤销), e.g. "刷新失败，请检查网络".
    func notify(_ message: String) {
        show(message)
    }

    func dismissToast() {
        dismissTask?.cancel()
        withAnimation(.easeOut(duration: 0.2)) { toast = nil }
    }

    // MARK: Internals

    private func apply(_ rule: FilterRule, message: String) {
        var filter = getFilter()
        guard filter.add(rule) else {
            // Already blocked: nothing to undo, nothing to announce.
            return
        }
        withAnimation(.easeOut(duration: 0.25)) { setFilter(filter) }
        show(message) { [weak self] in
            guard let self else { return }
            var filter = self.getFilter()
            filter.remove(rule)
            self.setFilter(filter)
        }
    }

    private func show(_ message: String, undo: (() -> Void)? = nil) {
        dismissTask?.cancel()
        let toast = Toast(message: message, undo: undo)
        withAnimation(.spring(duration: 0.3)) { self.toast = toast }
        AccessibilityNotification.Announcement(message).post()
        dismissTask = Task { [weak self, toastDuration] in
            try? await Task.sleep(for: toastDuration)
            guard !Task.isCancelled, let self, self.toast?.id == toast.id else { return }
            self.dismissToast()
        }
    }

    private func persistHidden() {
        defaults.set(hiddenKeys, forKey: Self.defaultsKey)
    }
}

// MARK: - Environment

private struct FeedBlockerKey: EnvironmentKey {
    static let defaultValue: FeedBlockCoordinator? = nil
}

extension EnvironmentValues {
    /// Set by screens that support the card "…" menu; `FeedRow` shows no menu when nil.
    var feedBlocker: FeedBlockCoordinator? {
        get { self[FeedBlockerKey.self] }
        set { self[FeedBlockerKey.self] = newValue }
    }
}

// MARK: - Toast

/// Dark pill above the tab bar: message + 撤销.
struct UndoToastView: View {
    var toast: FeedBlockCoordinator.Toast
    var onUndo: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Text(toast.message)
                .font(Typo.sans(12.5))
                .foregroundStyle(Palette.background)
                .lineSpacing(2)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            if toast.undo != nil {
                Button(action: onUndo) {
                    Text("撤销")
                        .font(Typo.sans(13, weight: .semibold))
                        .foregroundStyle(Palette.inverseAccent)
                        .padding(.horizontal, 6)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.leading, 14).padding(.trailing, 8)
        .padding(.vertical, 2)
        .background(Palette.ink.opacity(0.94), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .padding(.horizontal, Metrics.gutter)
        .accessibilityElement(children: .combine)
    }
}
