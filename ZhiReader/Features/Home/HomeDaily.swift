import SwiftUI

/// Scroll-anchor ids of the daily list. Day headers share the scroll-target layout with the stories,
/// so they get their own prefix and are never mistaken for a story id.
enum HomeDailyAnchor {
    static let headerPrefix = "day-"

    enum Kind: Equatable {
        case header(date: String)
        case story
    }

    static func headerID(_ date: String) -> String { headerPrefix + date }

    /// `day-yyyyMMdd` is a header; so is a bare `yyyyMMdd` (saved by older versions, when the header
    /// was identified by its date string). Anything else is a story id.
    static func classify(_ id: String) -> Kind {
        if id.hasPrefix(headerPrefix) { return .header(date: String(id.dropFirst(headerPrefix.count))) }
        if id.count == 8, id.allSatisfy(\.isASCII), id.allSatisfy(\.isNumber), HomeDailyDate.parse(id) != nil {
            return .header(date: id)
        }
        return .story
    }
}

@MainActor
@Observable
final class HomeDailyModel {
    private(set) var days: [DailyDay] = []
    private(set) var isLoading = false
    private(set) var isEnd = false
    private(set) var error: Error?
    /// Stays false after a cancelled or failed first load, so the next appearance retries.
    private(set) var loaded = false
    private let latest: () async throws -> DailyDay
    private let before: (String) async throws -> DailyDay
    @ObservationIgnored private var loadWaiters: [(id: UUID, continuation: CheckedContinuation<Void, Never>)] = []

    init(latest: @escaping () async throws -> DailyDay, before: @escaping (String) async throws -> DailyDay) {
        self.latest = latest
        self.before = before
    }

    func loadFirst() async {
        guard !loaded else { return }
        await refresh()
    }

    /// Waits for a load already running (a refresh asked for meanwhile is not dropped), then reloads.
    func refresh() async {
        while isLoading, !Task.isCancelled {
            await waitForCurrentLoad()
        }
        guard !Task.isCancelled, !isLoading else { return }
        isLoading = true
        defer {
            isLoading = false
            resumeLoadWaiters()
        }
        do {
            let day = try await latest()
            days = [day]
            isEnd = false
            loaded = true
            error = nil
        } catch {
            guard !HomeLoadError.isCancellation(error) else { return }
            self.error = error
        }
    }

    /// Pages back through earlier days until `storyID` is listed (state restoration), at most `maxPages` times.
    func loadUntil(storyID: String, maxPages: Int = 5) async -> Bool {
        await loadUntil(maxPages: maxPages) { days in days.contains { $0.stories.contains { $0.id == storyID } } }
    }

    /// Same for a day header (`date` is yyyyMMdd).
    func loadUntil(date: String, maxPages: Int = 5) async -> Bool {
        await loadUntil(maxPages: maxPages) { days in days.contains { $0.date == date } }
    }

    private func loadUntil(maxPages: Int, found: ([DailyDay]) -> Bool) async -> Bool {
        var pages = 0
        while !found(days), !isEnd, error == nil, pages < maxPages, !Task.isCancelled {
            // A load already running isn't a page of ours: wait for it instead of burning the budget.
            if isLoading {
                await waitForCurrentLoad()
                continue
            }
            await loadMore()
            pages += 1
        }
        return found(days)
    }

    func loadMore() async {
        guard !isLoading, !isEnd, let last = days.last else { return }
        isLoading = true
        defer {
            isLoading = false
            resumeLoadWaiters()
        }
        do {
            let day = try await before(last.date)
            if day.stories.isEmpty || days.contains(where: { $0.date == day.date }) {
                isEnd = true
            } else {
                days.append(day)
            }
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

enum HomeDailyDate {
    private static let parser: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyyMMdd"
        return f
    }()

    private static let weekday: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "EEEE"
        return f
    }()

    static func parse(_ string: String) -> Date? { parser.date(from: string) }

    static func title(_ string: String) -> String {
        guard let date = parse(string) else { return string }
        let parts = Calendar.current.dateComponents([.month, .day], from: date)
        return "\(parts.month ?? 0) 月 \(parts.day ?? 0) 日"
    }

    static func subtitle(_ string: String) -> String {
        guard let date = parse(string) else { return "" }
        let name = weekday.string(from: date)
        let calendar = Calendar.current
        if calendar.isDateInToday(date) { return "\(name) · 今天" }
        if calendar.isDateInYesterday(date) { return "\(name) · 昨天" }
        return name
    }
}

struct HomeDailyChannel: View {
    let model: HomeDailyModel
    let command: HomeListCommand
    @Environment(AppSettings.self) private var settings
    @Environment(\.layoutMetrics) private var layoutMetrics
    @Environment(PadStageCoordinator.self) private var coordinator: PadStageCoordinator?

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 0) {
                    Color.clear.frame(height: 0).id(homeTopAnchor)
                    if model.days.isEmpty {
                        HomeStateBlock {
                            if let error = model.error {
                                StateMessage(error: error) {
                                    Task { await model.refresh() }
                                }
                            } else if model.loaded {
                                StateMessage(title: "今天还没有日报", actionTitle: "刷新") {
                                    Task { await model.refresh() }
                                }
                            } else {
                                ProgressView()
                            }
                        }
                    } else {
                        ForEach(model.days, id: \.date) { day in
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Text(HomeDailyDate.title(day.date))
                                    .font(Typo.title(1))
                                    .foregroundStyle(Palette.ink)
                                Text(HomeDailyDate.subtitle(day.date))
                                    .font(Typo.meta)
                                    .foregroundStyle(Palette.secondary)
                                Spacer()
                            }
                            .padding(.horizontal, Metrics.gutter)
                            .padding(.top, 14)
                            .padding(.bottom, 4)
                            .accessibilityAddTraits(.isHeader)
                            .id(HomeDailyAnchor.headerID(day.date))

                            ForEach(day.stories) { story in
                                HomeRowLink(route: .daily(id: story.id)) {
                                    HomeDailyRow(story: story, showsThumb: settings.showThumbnails)
                                }
                                .onAppear {
                                    if day.date == model.days.last?.date, story.id == day.stories.last?.id {
                                        Task { await model.loadMore() }
                                    }
                                }
                            }
                        }
                        footer
                    }
                }
                .scrollTargetLayout()
                .centeredColumn(maxWidth: layoutMetrics.mode == .mediumPortrait ? LayoutMetrics.portraitContentMaxWidth : nil)
            }
            .refreshable { await refreshDaily() }
            .rememberingScrollPosition(key: "home.daily", load: { await model.loadFirst() },
                                       ensure: { id in
                switch HomeDailyAnchor.classify(id) {
                case .header(let date):
                    // Only the new "day-…" ids match a header; a bare date from an older version doesn't.
                    guard id.hasPrefix(HomeDailyAnchor.headerPrefix) else { return false }
                    return await model.loadUntil(date: date)
                case .story:
                    return await model.loadUntil(storyID: id)
                }
            })
            .homeListControl(command, proxy: proxy) { await refreshDaily() }
            .onChange(of: model.days.count) { _, _ in seedInitialDailyIfNeeded() }
            .onChange(of: layoutMetrics.mode) { _, mode in
                if mode == .wideLandscape { seedInitialDailyIfNeeded() }
            }
            .onAppear {
                if layoutMetrics.mode == .wideLandscape { seedInitialDailyIfNeeded() }
            }
        }
    }

    private func seedInitialDailyIfNeeded() {
        guard layoutMetrics.mode == .wideLandscape,
              let first = model.days.first?.stories.first
        else { return }
        coordinator?.seedInitialDetailIfNeeded(.daily(id: first.id), for: .home)
    }

    /// The saved row position is dropped only when the refresh actually brought new content.
    private func refreshDaily() async {
        await model.refresh()
        guard !Task.isCancelled, model.error == nil else { return }
        StateRestoration.shared.setAnchor(nil, for: "home.daily")
    }

    @ViewBuilder
    private var footer: some View {
        if model.isLoading {
            ProgressView().frame(maxWidth: .infinity).padding(.vertical, 20)
        } else if let error = model.error {
            let state = ErrorState(error: error) { Task { await model.loadMore() } }
            VStack(spacing: 8) {
                Text(state.message).font(Typo.meta).foregroundStyle(Palette.secondary)
                Button(state.actionTitle, action: state.action)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Palette.blue)
            }
            .frame(maxWidth: .infinity).padding(.vertical, 20)
        } else if model.isEnd {
            Text("没有更多了").font(Typo.meta).foregroundStyle(Palette.secondary)
                .frame(maxWidth: .infinity).padding(.vertical, 20)
        }
    }
}

private struct HomeDailyRow: View {
    let story: DailyStory
    let showsThumb: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(story.title)
                    .font(Typo.rowTitle)
                    .foregroundStyle(Palette.ink)
                    .lineSpacing(2)
                    .multilineTextAlignment(.leading)
                if !story.hint.isEmpty {
                    Text(story.hint).font(Typo.meta).foregroundStyle(Palette.secondary).lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if showsThumb, let url = story.imageURL {
                ThumbView(url: url, size: 60)
            }
        }
        .padding(.vertical, Metrics.rowVertical)
        .contentShape(Rectangle())
    }
}
