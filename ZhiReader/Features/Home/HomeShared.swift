import SwiftUI


/// Highlights a pressed row without the system chevron / list chrome.
struct HomeRowButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(configuration.isPressed ? Palette.ink.opacity(0.06) : Color.clear)
    }
}

/// A row with gutter padding + hairline separator, optionally routing to detail or pushing on stack.
struct HomeRowLink<Content: View>: View {
    var route: Route?
    var fallbackAction: (() -> Void)? = nil
    @ViewBuilder var content: Content
    @Environment(\.openDetail) private var openDetail
    @Environment(\.selectedDetailRoute) private var selectedDetailRoute

    var body: some View {
        let isSelected = openDetail != nil && route != nil && selectedDetailRoute == route
        let row = content
            .padding(.horizontal, Metrics.gutter)
            .background(isSelected ? Palette.blueTint.opacity(0.45) : Color.clear)
            .overlay(alignment: .leading) {
                if isSelected {
                    Rectangle().fill(Palette.blue).frame(width: 3)
                }
            }
            .overlay(alignment: .bottom) {
                Rectangle().fill(Palette.hairline).frame(height: 0.5)
                    .padding(.horizontal, Metrics.gutter)
            }
        if let openDetail, let route {
            Button {
                openDetail(route)
            } label: {
                row
                    .contentShape(Rectangle())
            }
            .buttonStyle(TactileRowButtonStyle())
            .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        } else if let route {
            NavigationLink(value: route) { row }
                .buttonStyle(TactileRowButtonStyle())
        } else if let fallbackAction {
            Button(action: fallbackAction) {
                row
                    .contentShape(Rectangle())
            }
            .buttonStyle(TactileRowButtonStyle())
            .accessibilityAddTraits(.isButton)
        } else {
            row
        }
    }
}

/// Fixed-height centred state used inside scroll views.
struct HomeStateBlock<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        content.frame(maxWidth: .infinity, minHeight: 360)
    }
}

// MARK: - Feed channel (推荐 / 关注)

struct HomeFeedChannel: View {
    let cache: HomeFeedCache
    let blocker: FeedBlockCoordinator
    let emptyTitle: String
    let command: HomeListCommand

    private var loader: PagedLoader<FeedItem> { cache.loader }

    /// Consecutive load-mores that still left nothing to show; bounded so a feed whose every page is
    /// filtered out can't loop forever.
    @State private var emptyRounds = 0
    @State private var visibleCache = HomeVisibleCache()
    @Environment(\.layoutMetrics) private var layoutMetrics
    @Environment(PadStageCoordinator.self) private var coordinator: PadStageCoordinator?
    static let maxEmptyRounds = 6
    static let refreshFailedMessage = "刷新失败，请检查网络"

    var body: some View {
        let visible = visibleCache.items(
            from: loader.items,
            loaderRevision: loader.revision,
            blocker: blocker
        )
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 0) {
                    Color.clear.frame(height: 0).id(homeTopAnchor)
                    if visible.isEmpty {
                        stateView
                    } else {
                        ForEach(visible) { item in
                            HomeRowLink(route: Route.open(item.ref), fallbackAction: item.externalFallbackAction) {
                                FeedRow(item: item)
                            }
                            .transition(.opacity)
                            .onAppear { loader.loadMoreIfNeeded(after: item) }
                        }
                        PagingFooter(loader: loader)
                    }
                }
                .scrollTargetLayout()
                .centeredColumn(maxWidth: layoutMetrics.mode == .mediumPortrait ? LayoutMetrics.portraitContentMaxWidth : nil)
            }
            .refreshable { await refreshFeed() }
            .rememberingScrollPosition(key: cache.anchorKey, load: {
                await cache.restoreIfNeeded()
                await loader.loadFirst()
            }, ensure: { id in loader.items.contains { $0.id == id } })
            .onChange(of: loader.revision) {
                cache.itemsChanged()
                seedInitialDetail(from: visible)
            }
            .onChange(of: layoutMetrics.mode) { _, mode in
                if mode == .wideLandscape { seedInitialDetail(from: visible) }
            }
            .onAppear {
                if layoutMetrics.mode == .wideLandscape { seedInitialDetail(from: visible) }
            }
            .onChange(of: visible.isEmpty) { _, empty in
                if !empty { emptyRounds = 0 }
            }
            .homeListControl(command, proxy: proxy) { await refreshFeed() }
        }
    }

    private func seedInitialDetail(from visible: [FeedItem]) {
        guard layoutMetrics.mode == .wideLandscape,
              let first = visible.first,
              let route = Route.open(first.ref)
        else { return }
        coordinator?.seedInitialDetailIfNeeded(route, for: .home)
    }

    /// A failed refresh keeps the list, says so, and leaves the saved row position alone.
    private func refreshFeed() async {
        await loader.refresh()
        guard !Task.isCancelled else { return }
        if loader.error != nil {
            if !loader.items.isEmpty { blocker.notify(Self.refreshFailedMessage) }
        } else {
            cache.didRefresh()
        }
    }

    /// Nothing is visible yet the server has more (every page so far was filtered out, or a new rule hid
    /// everything loaded): nothing on screen would trigger a load-more, so do it here.
    private func continueIfStalled() async {
        let stalled = loader.isStalledEmpty
            || (!loader.items.isEmpty && !loader.isLoading && !loader.isEnd && loader.error == nil)
        guard stalled, emptyRounds < Self.maxEmptyRounds, !Task.isCancelled else { return }
        emptyRounds += 1
        await loader.loadMore()
    }

    @ViewBuilder
    private var stateView: some View {
        HomeStateBlock {
            if let error = loader.error {
                StateMessage(error: error) {
                    Task { await loader.refresh() }
                }
            } else if loader.isEnd && !loader.isLoading {
                if loader.items.isEmpty {
                    StateMessage(title: emptyTitle, actionTitle: "刷新") {
                        Task { await loader.refresh() }
                    }
                } else {
                    StateMessage(title: "内容都被过滤了", actionTitle: "刷新") {
                        Task { await loader.refresh() }
                    }
                }
            } else if emptyRounds >= Self.maxEmptyRounds && !loader.isLoading {
                StateMessage(title: "内容都被过滤了", actionTitle: "继续加载") {
                    emptyRounds = 0
                    Task { await loader.loadMore() }
                }
            } else {
                ProgressView()
            }
        }
        .task(id: loader.revision) { await continueIfStalled() }
    }
}

// MARK: - Hot list

/// Cancellation of a load (view went away, task replaced) is not a failure to show.
enum HomeLoadError {
    static func isCancellation(_ error: Error) -> Bool {
        if error is CancellationError { return true }
        if let urlError = error as? URLError, urlError.code == .cancelled { return true }
        return false
    }
}

@MainActor
@Observable
final class HomeHotModel {
    private(set) var items: [HotItem] = []
    private(set) var isLoading = false
    private(set) var error: Error?
    /// A load succeeded (or a fresh-enough cache was installed); `load()` without `force` then does nothing.
    /// Stays false after a cancelled or failed first load, so the next appearance retries.
    private(set) var loaded = false
    private(set) var revision = 0
    private let fetch: () async throws -> [HotItem]
    @ObservationIgnored private var loadWaiters: [(id: UUID, continuation: CheckedContinuation<Void, Never>)] = []

    init(fetch: @escaping () async throws -> [HotItem]) { self.fetch = fetch }

    /// Installs a cached list (state restoration) so `load()` doesn't fetch. With `stale` the list is
    /// shown, but `load()` still refetches it.
    func restore(_ items: [HotItem], stale: Bool = false) {
        guard self.items.isEmpty, !isLoading else { return }
        self.items = items
        loaded = !stale
        revision += 1
    }

    /// `force` (pull-to-refresh, retry) waits for a load already running and then loads again.
    func load(force: Bool = false) async {
        if force {
            while isLoading, !Task.isCancelled {
                await waitForCurrentLoad()
            }
        }
        guard !Task.isCancelled, !isLoading, force || !loaded else { return }
        isLoading = true
        defer {
            isLoading = false
            resumeLoadWaiters()
        }
        do {
            items = try await fetch()
            revision += 1
            loaded = true
            error = nil
        } catch {
            guard !HomeLoadError.isCancellation(error) else { return }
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
}

/// Caches the filtered feed array across SwiftUI body passes when neither the loader nor rules changed.
@MainActor
private final class HomeVisibleCache {
    private var loaderRevision = -1
    private var hiddenRevision = -1
    private var lastFilter: ContentFilter?
    private var cached: [FeedItem] = []

    func items(from source: [FeedItem], loaderRevision: Int, blocker: FeedBlockCoordinator) -> [FeedItem] {
        let filter = blocker.currentFilter
        let hiddenRev = blocker.hiddenRevision
        if loaderRevision != self.loaderRevision || hiddenRev != self.hiddenRevision || filter != self.lastFilter {
            self.loaderRevision = loaderRevision
            self.hiddenRevision = hiddenRev
            self.lastFilter = filter
            self.cached = source.filter { blocker.allows($0) }
        }
        return cached
    }
}

struct HomeHotChannel: View {
    let model: HomeHotModel
    let cache: HomeHotCache
    let command: HomeListCommand
    /// Shows a transient message (the home screen's toast).
    var notify: (String) -> Void = { _ in }
    @Environment(AppSettings.self) private var settings
    @Environment(\.layoutMetrics) private var layoutMetrics

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 0) {
                    Color.clear.frame(height: 0).id(homeTopAnchor)
                    Text("每 10 分钟更新")
                        .font(Typo.meta)
                        .foregroundStyle(Palette.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, Metrics.gutter)
                        .padding(.vertical, 6)
                    if model.items.isEmpty {
                        HomeStateBlock {
                            if let error = model.error {
                                StateMessage(error: error) {
                                    Task { await model.load(force: true) }
                                }
                            } else if model.loaded {
                                StateMessage(title: "热榜暂时为空", actionTitle: "刷新") {
                                    Task { await model.load(force: true) }
                                }
                            } else {
                                ProgressView()
                            }
                        }
                    } else {
                        ForEach(model.items) { item in
                            HomeRowLink(route: .question(id: item.questionID)) {
                                HomeHotRow(item: item, showsThumb: settings.showThumbnails)
                            }
                        }
                    }
                }
                .scrollTargetLayout()
                .centeredColumn(maxWidth: layoutMetrics.mode == .mediumPortrait ? LayoutMetrics.portraitContentMaxWidth : nil)
            }
            .refreshable { await refreshHot() }
            .rememberingScrollPosition(key: HomeHotCache.anchorKey, load: {
                await cache.restoreIfNeeded()
                await model.load()
            }, ensure: { id in model.items.contains { $0.id == id } })
            .onChange(of: model.revision) { cache.itemsChanged() }
            .homeListControl(command, proxy: proxy) { await refreshHot() }
        }
    }

    /// A failed refresh keeps the list, says so, and leaves the saved row position alone.
    private func refreshHot() async {
        await model.load(force: true)
        guard !Task.isCancelled else { return }
        if model.error != nil {
            if !model.items.isEmpty { notify(HomeFeedChannel.refreshFailedMessage) }
        } else {
            cache.didRefresh()
        }
    }
}

private struct HomeHotRow: View {
    let item: HotItem
    let showsThumb: Bool

    private var subtitle: String {
        let heat = item.heatText.replacingOccurrences(of: "热度", with: "").trimmingCharacters(in: .whitespaces)
        var text = heat.isEmpty ? "" : "\(heat) 热度"
        if item.answerCount > 0 { text += (text.isEmpty ? "" : " · ") + "\(item.answerCount) 个回答" }
        return text
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Text("\(item.rank)")
                .font(Typo.title(1, weight: item.rank <= 3 ? .bold : .regular))
                .foregroundStyle(item.rank <= 3 ? Palette.blue : Palette.secondary)
                .monospacedDigit()
                .frame(width: 20, alignment: .trailing)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title)
                    .font(Typo.rowTitle)
                    .foregroundStyle(Palette.ink)
                    .lineSpacing(2)
                    .multilineTextAlignment(.leading)
                if !subtitle.isEmpty {
                    Text(subtitle).font(Typo.meta).foregroundStyle(Palette.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if showsThumb, let url = item.thumbnailURL {
                ThumbView(url: url, size: 64, height: 42)
            }
        }
        .padding(.vertical, 9)
        .contentShape(Rectangle())
    }
}
