import SwiftUI

/// Root of the 收藏 tab: the user's own folders (hero + cover grid + recent) and the folders they follow.
struct CollectionsView: View {
    var body: some View {
        LibraryEnv { zhihu, _ in CollectionsContent(service: zhihu) }
    }
}

private enum CollectionsTab: Hashable { case mine, followed }

private struct CollectionsContent: View {
    @Environment(ZhihuSession.self) private var session
    @Environment(\.layoutMetrics) private var layoutMetrics
    @Environment(\.openPadSearch) private var openPadSearch
    @Environment(\.selectedDetailRoute) private var selectedDetailRoute
    @Environment(PadStageCoordinator.self) private var coordinator: PadStageCoordinator?
    @State private var mine: PagedLoader<CollectionFolder>
    @State private var followed: PagedLoader<CollectionFolder>
    @State private var previews: CollectionPreviewStore
    @State private var tab: CollectionsTab = .mine
    @State private var sort: CollectionSort = .updated

    private let columns = [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]

    init(service: any ZhihuService) {
        _mine = State(initialValue: PagedLoader { next in try await service.myCollections(next: next) })
        _followed = State(initialValue: PagedLoader { next in try await service.followedCollections(next: next) })
        _previews = State(initialValue: CollectionPreviewStore { id, limit in
            try await service.collectionLatest(collectionID: id, limit: limit)
        })
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 0) {
                LibraryHeader(title: "收藏", caption: caption) {
                    if layoutMetrics.mode != .wideLandscape {
                        let searchFont: CGFloat = layoutMetrics.isPadIdiom ? 19 : 17
                        let searchWidth: CGFloat = layoutMetrics.isPadIdiom ? 44 : 40
                        if let openPadSearch {
                            Button { openPadSearch() } label: {
                                Image(systemName: "magnifyingglass").font(.system(size: searchFont, weight: .regular))
                                    .frame(width: searchWidth, height: 44)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("搜索")
                        } else {
                            NavigationLink(value: Route.search) {
                                Image(systemName: "magnifyingglass").font(.system(size: searchFont, weight: .regular))
                                    .frame(width: searchWidth, height: 44)
                            }
                            .accessibilityLabel("搜索")
                        }
                    }
                }
                HStack {
                    UnderlineTabs(options: [(CollectionsTab.mine, "我创建的"), (CollectionsTab.followed, "我关注的")], selection: $tab)
                    Spacer()
                }
                .padding(.horizontal, Metrics.gutter)
                .padding(.bottom, 4)
            }
            .centeredColumn(maxWidth: layoutMetrics.mode == .mediumPortrait ? LayoutMetrics.portraitContentMaxWidth : nil)
            Divider().overlay(Palette.hairline)
            if session.isLoggedIn {
                content
            } else {
                StateMessage(title: "登录后查看收藏夹", actionTitle: "去登录") {
                    session.requireLogin()
                }
            }
        }
        .background(Palette.background)
        .toolbar(.hidden, for: .navigationBar)
        .onChange(of: mine.revision) { _, _ in
            OwnedCollections.register(mine.items)
            seedInitialCollectionIfNeeded()
        }
        .onChange(of: layoutMetrics.mode) { _, mode in
            if mode == .wideLandscape { seedInitialCollectionIfNeeded() }
        }
        .task(id: session.state) {
            if session.isLoggedIn { await mine.loadFirst() }
        }
        .task(id: tab) {
            if session.isLoggedIn, tab == .followed { await followed.loadFirst() }
        }
    }

    private var caption: String? {
        guard session.isLoggedIn else { return nil }
        switch tab {
        case .mine:
            return CollectionsLayout.caption(folders: mine.items, isEnd: mine.isEnd)
        case .followed:
            return followed.items.isEmpty ? nil : "\(followed.items.count)\(followed.isEnd ? "" : "+") 个关注的收藏夹"
        }
    }

    private var loader: PagedLoader<CollectionFolder> { tab == .mine ? mine : followed }

    private var content: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                switch tab {
                case .mine: mineSections
                case .followed: followedSections
                }
                PagingFooter(loader: loader)
                if !loader.isEnd, loader.error == nil, !loader.items.isEmpty {
                    // Safety net: sorting can move the last cards away from the loader's "near the end" window.
                    Color.clear.frame(height: 1).onAppear { Task { await loader.loadMore() } }
                }
            }
            .padding(.horizontal, Metrics.gutter)
            .padding(.top, 12)
            .padding(.bottom, 24)
            .centeredColumn(maxWidth: layoutMetrics.mode == .mediumPortrait ? LayoutMetrics.portraitContentMaxWidth : nil)
        }
        .overlay {
            LibraryStateOverlay(
                loader: loader,
                emptyTitle: tab == .mine ? "还没有收藏夹" : "还没有关注的收藏夹"
            )
        }
        .refreshable {
            previews.reset()
            await loader.refresh()
            // Cards that stayed on screen don't appear again, so ask for their previews here.
            previews.ensure(loader.items.prefix(12).filter { $0.itemCount > 0 }.map(\.id))
        }
    }

    // MARK: 我创建的

    @ViewBuilder
    private var mineSections: some View {
        let hero = CollectionsLayout.hero(in: mine.items)
        let others = CollectionsLayout.grid(mine.items, hero: hero, sort: sort)
        if let hero {
            let route = Route.collection(id: hero.id, title: hero.title)
            let isSelected = selectedDetailRoute == route
            AdaptiveRouteLink(route: route) {
                CollectionHeroCard(folder: hero, latest: previews.items(for: hero.id))
                    .overlay {
                        if isSelected {
                            RoundedRectangle(cornerRadius: 14).strokeBorder(Palette.blue, lineWidth: 1.5)
                        }
                    }
            }
            .onAppear {
                if hero.itemCount > 0 { previews.ensure(hero.id) }
            }
        }
        if !others.isEmpty {
            CollectionSectionHeader(title: "收藏夹 · \(others.count)", sort: $sort)
            grid(others, detail: { _ in nil })
        }
        recentSection(hero.map { [$0] + others } ?? others)
    }

    @ViewBuilder
    private func recentSection(_ folders: [CollectionFolder]) -> some View {
        let rows = CollectionsLayout.recent(folders: folders, previews: previews.previews)
        if !rows.isEmpty {
            CollectionSectionHeader(title: "最近收藏", sort: nil).padding(.bottom, -4)
            ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                if let route = Route.open(row.item.ref) {
                    AdaptiveRouteLink(route: route) { RecentCollectedRow(row: row) }
                } else if let fallback = row.item.externalFallbackAction {
                    Button(action: fallback) { RecentCollectedRow(row: row) }
                        .buttonStyle(TactileRowButtonStyle())
                } else {
                    RecentCollectedRow(row: row)
                }
                if index < rows.count - 1 { Divider().overlay(Palette.hairline) }
            }
        }
    }

    // MARK: 我关注的

    @ViewBuilder
    private var followedSections: some View {
        if !followed.items.isEmpty {
            CollectionSectionHeader(title: "收藏夹 · \(followed.items.count)", sort: $sort).padding(.top, -6)
            grid(sort.apply(followed.items), detail: { folder in
                folder.creatorName ?? folder.updatedAt.map { CollectionsLayout.updatedLabel($0) }
            })
        }
    }

    private func grid(_ folders: [CollectionFolder], detail: @escaping (CollectionFolder) -> String?) -> some View {
        LazyVGrid(columns: columns, spacing: 10) {
            ForEach(folders) { folder in
                let route = Route.collection(id: folder.id, title: folder.title)
                let isSelected = selectedDetailRoute == route
                AdaptiveRouteLink(route: route) {
                    CollectionCoverCard(folder: folder, latest: previews.items(for: folder.id), footerDetail: detail(folder))
                        .overlay {
                            if isSelected {
                                RoundedRectangle(cornerRadius: 12).strokeBorder(Palette.blue, lineWidth: 1.5)
                            }
                        }
                }
                .onAppear {
                    if folder.itemCount > 0 { previews.ensure(folder.id) }
                    loader.loadMoreIfNeeded(after: folder)
                }
            }
        }
    }

    private func seedInitialCollectionIfNeeded() {
        guard layoutMetrics.mode == .wideLandscape,
              let first = CollectionsLayout.hero(in: mine.items) ?? mine.items.first
        else { return }
        coordinator?.seedInitialDetailIfNeeded(.collection(id: first.id, title: first.title), for: .collections)
    }
}
