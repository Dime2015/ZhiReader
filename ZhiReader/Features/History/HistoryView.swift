import SwiftUI

/// Root of the 历史 tab: cloud reading history and on-device history.
struct HistoryView: View {
    var body: some View {
        LibraryEnv { zhihu, _ in HistoryContent(service: zhihu) }
    }
}

private enum HistoryScope: String, Hashable { case cloud, local }

private enum HistoryEntry: Identifiable {
    case header(day: Date, label: String)
    case item(HistoryItem)

    var id: String {
        switch self {
        case .header(let day, _): "h-\(Int(day.timeIntervalSince1970))"
        case .item(let item): "i-\(item.id)"
        }
    }
}

private struct HistoryContent: View {
    @Environment(ZhihuSession.self) private var session
    @Environment(\.layoutMetrics) private var layoutMetrics
    @Environment(\.openPadSearch) private var openPadSearch
    @State private var loader: PagedLoader<HistoryItem>
    @State private var scope: HistoryScope
    @State private var confirmClear = false
    /// When the cloud list was last loaded or refreshed (it loads when its segment is first shown).
    @State private var cloudLoadedAt: Date?
    @State private var cloudEntriesCache = HistoryEntriesCache()
    @State private var localEntriesCache = HistoryEntriesCache()
    private let local = LocalHistoryStore.shared

    init(service: any ZhihuService) {
        _scope = State(initialValue: StateRestoration.shared.string(for: "history.scope.v2").flatMap(HistoryScope.init(rawValue:)) ?? .local)
        _loader = State(initialValue: PagedLoader { next in try await service.readHistory(next: next) })
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 0) {
                LibraryHeader(title: "历史") {
                    if layoutMetrics.mode != .wideLandscape {
                        let searchFont: CGFloat = layoutMetrics.isPadIdiom ? 19 : 17
                        let searchWidth: CGFloat = layoutMetrics.isPadIdiom ? 44 : 40
                        if let openPadSearch {
                            Button { openPadSearch() } label: {
                                Image(systemName: "magnifyingglass").font(.system(size: searchFont))
                                    .frame(width: searchWidth, height: 44)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("搜索")
                        } else {
                            NavigationLink(value: Route.search) {
                                Image(systemName: "magnifyingglass").font(.system(size: searchFont))
                                    .frame(width: searchWidth, height: 44)
                            }
                            .accessibilityLabel("搜索")
                        }
                    }
                    // 清除 only touches this device's history, so it belongs to the local segment.
                    if scope == .local {
                        Button("清除") { confirmClear = true }
                            .font(.system(size: 13.5))
                            .padding(.horizontal, 4)
                            .frame(height: 44)
                            .disabled(local.items.isEmpty)
                    }
                }
                HStack {
                    UnderlineTabs(options: [(HistoryScope.local, "仅本机"), (HistoryScope.cloud, "知乎云端")], selection: $scope)
                    Spacer()
                }
                .padding(.horizontal, Metrics.gutter)
                .padding(.bottom, 6)
            }
            .centeredColumn(maxWidth: layoutMetrics.mode == .mediumPortrait ? LayoutMetrics.portraitContentMaxWidth : nil)
            Divider().overlay(Palette.hairline)
            Group {
                switch scope {
                case .cloud: cloudList
                case .local: localList
                }
            }
            .centeredColumn(maxWidth: layoutMetrics.mode == .mediumPortrait ? LayoutMetrics.portraitContentMaxWidth : nil)
            .background(Palette.groupedBackground)
        }
        .background(Palette.background)
        .toolbar(.hidden, for: .navigationBar)
        .onChange(of: scope) { _, new in StateRestoration.shared.setString(new.rawValue, for: "history.scope.v2") }
        .confirmationDialog("清除本机历史记录？", isPresented: $confirmClear, titleVisibility: .visible) {
            Button("清除本机历史", role: .destructive) { local.clear() }
            Button("取消", role: .cancel) {}
        }
        // The cloud list loads when its segment first shows (see `cloudList`); coming back to it after a
        // minute refreshes it.
        .task(id: "\(scope.rawValue)-\(session.isLoggedIn)") {
            guard scope == .cloud, session.isLoggedIn else { return }
            if let loaded = cloudLoadedAt, Date().timeIntervalSince(loaded) > 60 {
                await loader.refresh()
            }
            if !Task.isCancelled { cloudLoadedAt = Date() }
        }
    }

    // MARK: Lists

    @ViewBuilder
    private var cloudList: some View {
        if !session.isLoggedIn {
            StateMessage(title: "登录后查看云端历史", actionTitle: "去登录") {
                session.requireLogin()
            }
        } else {
            let rows = cloudEntriesCache.entries(for: loader.items, revision: loader.revision) {
                entries(for: $0)
            }
            List {
                ForEach(rows) { entry in
                    switch entry {
                    case .header(_, let label):
                        HistoryDayHeader(label: label).trackedRow(entry.id)
                    case .item(let item):
                        HistoryCard(item: item, isLocal: false, onDelete: nil)
                            .trackedRow(entry.id)
                            .historyRowStyle()
                            .libraryLink(item.route)
                            .onAppear { loader.loadMoreIfNeeded(after: item) }
                    }
                }
                PagingFooter(loader: loader)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
            .contentListStyle()
            .rememberingListPosition(key: "history.cloud", ids: rows.map(\.id), load: { await loader.loadFirst() }, ensure: { id in
                if id.hasPrefix("i-") { return await loader.loadUntil(id: String(id.dropFirst(2))) }
                return entries(for: loader.items).contains { $0.id == id }
            })
            .overlay { LibraryStateOverlay(loader: loader, emptyTitle: "还没有云端历史") }
            .refreshable { await loader.refresh() }
        }
    }

    @ViewBuilder
    private var localList: some View {
        let items = local.items
        if items.isEmpty {
            StateMessage(title: "本机还没有历史")
        } else {
            let rows = localEntriesCache.entries(for: items, revision: local.revision) {
                entries(for: $0)
            }
            List {
                ForEach(rows) { entry in
                    switch entry {
                    case .header(_, let label):
                        HistoryDayHeader(label: label).trackedRow(entry.id)
                    case .item(let item):
                        HistoryCard(item: item, isLocal: true, onDelete: { local.remove(item) })
                            .trackedRow(entry.id)
                            .historyRowStyle()
                            .libraryLink(item.route)
                            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                Button(role: .destructive) { local.remove(item) } label: {
                                    Label("删除", systemImage: "trash")
                                }
                            }
                    }
                }
            }
            .contentListStyle()
            .rememberingListPosition(key: "history.local", ids: rows.map(\.id), load: {}, ensure: { id in
                entries(for: local.items).contains { $0.id == id }
            })
        }
    }

    // MARK: Grouping

    private func entries(for items: [HistoryItem]) -> [HistoryEntry] {
        let calendar = Calendar.current
        let currentYear = calendar.component(.year, from: Date())
        var result: [HistoryEntry] = []
        var currentDay: Date?
        for item in items {
            let day = calendar.startOfDay(for: item.readAt)
            if day != currentDay {
                currentDay = day
                result.append(.header(day: day, label: Self.dayLabel(day, calendar: calendar, currentYear: currentYear)))
            }
            result.append(.item(item))
        }
        return result
    }

    private static func dayLabel(_ day: Date, calendar: Calendar, currentYear: Int) -> String {
        if calendar.isDateInToday(day) { return "今天" }
        if calendar.isDateInYesterday(day) { return "昨天" }
        let parts = calendar.dateComponents([.year, .month, .day], from: day)
        if parts.year == currentYear {
            return "\(parts.month ?? 0) 月 \(parts.day ?? 0) 日"
        }
        return "\(parts.year ?? 0) 年 \(parts.month ?? 0) 月 \(parts.day ?? 0) 日"
    }
}

private extension View {
    /// Cards fill the row edge to edge; the 6pt gap between them is part of the card view.
    func historyRowStyle() -> some View {
        listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
    }
}

private struct HistoryDayHeader: View {
    var label: String
    var body: some View {
        Text(label)
            .font(Typo.sans(12, weight: .medium))
            .foregroundStyle(Palette.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Metrics.gutter)
            .padding(.top, 10)
            .padding(.bottom, 6)
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            .accessibilityAddTraits(.isHeader)
    }
}

/// One history entry: a white card on the grey band, followed by a 6pt gap.
private struct HistoryCard: View {
    var item: HistoryItem
    var isLocal: Bool
    var onDelete: (() -> Void)?

    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "HH:mm"
        return formatter
    }()

    var body: some View {
        VStack(spacing: 0) {
            card
            Color.clear.frame(height: 6)
        }
    }

    private var card: some View {
        let badge = item.badge
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: badge.symbol)
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 18, height: 18)
                    .background(badge.color, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                    .accessibilityLabel(badge.label)
                Text(item.title)
                    .font(Typo.rowTitle)
                    .foregroundStyle(Palette.ink)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if hasSummary {
                HStack(alignment: .top, spacing: 12) {
                    summary
                        .lineLimit(2)
                        .lineSpacing(2)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if let thumb = item.thumbnailURL {
                        Color.clear
                            .frame(width: 68, height: 46)
                            .overlay { ZhihuImage(url: thumb) }
                            .background(Palette.chip)
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                            .padding(.top, 3)
                            .accessibilityHidden(true)
                    }
                }
                .padding(.top, 6)
            }
            footer.padding(.top, 7)
        }
        .padding(.horizontal, Metrics.gutter)
        .padding(.top, 12)
        .padding(.bottom, 9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.background)
        .contentShape(Rectangle())
    }

    private var hasSummary: Bool {
        !(item.excerpt ?? "").isEmpty || !item.authorName.isEmpty
    }

    private var summary: Text {
        let excerpt = Text(item.excerpt ?? "").font(Typo.rowExcerpt).foregroundStyle(Palette.body)
        guard !item.authorName.isEmpty else { return excerpt }
        let author = Text(item.authorName + ((item.excerpt ?? "").isEmpty ? "" : "：")).font(Typo.rowExcerpt).fontWeight(.semibold).foregroundStyle(Palette.ink)
        return author + excerpt
    }

    private var footer: some View {
        HStack(spacing: 8) {
            if let metrics = item.displayMetrics {
                Text(metrics).lineLimit(1)
            }
            if let progress = item.displayProgress(isLocal: isLocal) {
                progressPill(progress)
            }
            Spacer(minLength: 0)
            Text(Self.timeFormatter.string(from: item.readAt))
            Menu {
                if let onDelete {
                    Button(role: .destructive, action: onDelete) { Label("删除这条", systemImage: "trash") }
                }
                if let link = item.shareLink {
                    Button { LinkCopy.copy(link) } label: { Label("复制链接", systemImage: "link") }
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 14, weight: .semibold))
                    .frame(width: 28, height: 22)
                    .padding(.horizontal, 8).padding(.vertical, 11)
                    .contentShape(Rectangle())
                    .padding(.horizontal, -8).padding(.vertical, -11)
            }
            .padding(.trailing, -6)
            .accessibilityLabel("更多操作")
        }
        .font(Typo.meta.monospacedDigit())
        .foregroundStyle(Palette.secondary)
    }

    private func progressPill(_ progress: Double) -> some View {
        let done = progress >= HistoryProgress.finishedThreshold
        return Text(done ? "已读完" : "已读 \(max(1, Int((progress * 100).rounded())))%")
            .font(Typo.sans(11).monospacedDigit())
            .foregroundStyle(done ? Palette.blueText : Palette.secondary)
            .padding(.horizontal, 6)
            .padding(.vertical, 1)
            .background(done ? Palette.blueTint : Palette.chip, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
            .lineLimit(1)
            .fixedSize()
    }
}

@MainActor
private final class HistoryEntriesCache {
    private var revision = -1
    private var lastCount = -1
    private var cached: [HistoryEntry] = []

    func entries(for items: [HistoryItem], revision: Int, build: ([HistoryItem]) -> [HistoryEntry]) -> [HistoryEntry] {
        if revision != self.revision || items.count != lastCount {
            self.revision = revision
            self.lastCount = items.count
            cached = build(items)
        }
        return cached
    }
}
