import SwiftUI

enum HomeChannel: Int, CaseIterable, Identifiable, Hashable {
    case recommend, follow, hot, daily
    var id: Int { rawValue }
    var title: String {
        switch self {
        case .recommend: "推荐"
        case .follow: "关注"
        case .hot: "热榜"
        case .daily: "日报"
        }
    }
}

/// Root of the 首页 tab: compact channel header + horizontally paged channels.
struct HomeView: View {
    @Environment(\.zhihu) private var zhihu
    @Environment(AppSettings.self) private var settings

    var body: some View {
        HomeContent(zhihu: zhihu, settings: settings)
    }
}

private struct HomeContent: View {
    @State private var store: HomeStore
    @State private var selected: HomeChannel
    @State private var activatedChannels: Set<HomeChannel>
    @State private var commands: [HomeChannel: HomeListCommand] = [:]
    private let tabSignal = HomeTabSignal.shared
    @Environment(ZhihuSession.self) private var session
    @Environment(\.openPadSearch) private var openPadSearch
    @Environment(\.layoutMetrics) private var layoutMetrics
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var channelNS

    init(zhihu: any ZhihuService, settings: AppSettings) {
        _store = State(initialValue: HomeStore(zhihu: zhihu, settings: settings))
        let initialChannel = StateRestoration.shared.homeChannel.flatMap(HomeChannel.init(rawValue:)) ?? .recommend
        _selected = State(initialValue: initialChannel)
        _activatedChannels = State(initialValue: [initialChannel])
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Rectangle().fill(Palette.hairline).frame(height: 0.5)
            TabView(selection: $selected) {
                ForEach(HomeChannel.allCases) { channel in
                    Group {
                        if activatedChannels.contains(channel) {
                            page(for: channel)
                        } else {
                            Color.clear.frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                    }
                    .tag(channel)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
        }
        .background(Palette.background)
        .environment(\.feedBlocker, store.blocker)
        .overlay(alignment: .bottom) {
            if let toast = store.blocker.toast {
                UndoToastView(toast: toast) { store.blocker.undo() }
                    .padding(.bottom, 10)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
            }
        }
        .alert("屏蔽关键词", isPresented: Binding(get: { store.blocker.keywordPromptPresented },
                                                 set: { store.blocker.keywordPromptPresented = $0 })) {
            TextField("输入要屏蔽的词", text: Binding(get: { store.blocker.keywordDraft },
                                                      set: { store.blocker.keywordDraft = $0 }))
            Button("取消", role: .cancel) { store.blocker.keywordDraft = "" }
            Button("屏蔽", role: .destructive) { store.blocker.commitKeyword() }
        }
        .toolbar(.hidden, for: .navigationBar)
        .onChange(of: selected) { _, new in
            activatedChannels.insert(new)
            StateRestoration.shared.homeChannel = new.rawValue
        }
        // 首页 tab taps act on the channel on screen.
        .onChange(of: tabSignal.tap) { _, tap in
            let id = (commands[selected]?.id ?? 0) + 1
            commands[selected] = HomeListCommand(id: id, action: tap.action)
        }
        .onAppear { tabSignal.feedVisible = true }
        .onDisappear { tabSignal.feedVisible = false }
    }

    private var header: some View {
        HStack(spacing: 0) {
            HStack(spacing: 18) {
                ForEach(HomeChannel.allCases) { channel in
                    let isSelected = channel == selected
                    Button {
                        if isSelected {
                            let id = (commands[channel]?.id ?? 0) + 1
                            commands[channel] = HomeListCommand(id: id, action: .top)
                        } else {
                            Haptics.selection()
                            withAnimation(Motion.springOrFade(Motion.snappy, reduceMotion: reduceMotion)) {
                                selected = channel
                            }
                        }
                    } label: {
                        Text(channel.title)
                            .font(Typo.channel(selected: isSelected))
                            .foregroundStyle(isSelected ? Palette.blue : Palette.secondary)
                            .frame(height: 44)
                            .overlay(alignment: .bottom) {
                                if isSelected {
                                    Capsule()
                                        .fill(Palette.blue)
                                        .frame(width: 18, height: 2.5)
                                        .padding(.bottom, 4)
                                        .matchedGeometryEffect(id: "home-channel", in: channelNS)
                                }
                            }
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
            Spacer(minLength: 8)
            if layoutMetrics.mode != .wideLandscape {
                let searchFont: CGFloat = layoutMetrics.isPadIdiom ? 19 : 17
                let searchWidth: CGFloat = layoutMetrics.isPadIdiom ? 44 : 40
                if let openPadSearch {
                    Button { openPadSearch() } label: {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: searchFont))
                            .foregroundStyle(Palette.ink)
                            .frame(width: searchWidth, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("搜索")
                } else {
                    NavigationLink(value: Route.search) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: searchFont))
                            .foregroundStyle(Palette.ink)
                            .frame(width: searchWidth, height: 44)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel("搜索")
                }
            }
        }
        .padding(.horizontal, Metrics.gutter)
        .padding(.trailing, layoutMetrics.mode == .wideLandscape ? 0 : -8)
        .centeredColumn(maxWidth: layoutMetrics.mode == .mediumPortrait ? LayoutMetrics.portraitContentMaxWidth : nil)
    }

    @ViewBuilder
    private func page(for channel: HomeChannel) -> some View {
        let command = commands[channel] ?? HomeListCommand()
        switch channel {
        case .recommend:
            HomeFeedChannel(cache: store.recommendCache, blocker: store.blocker, emptyTitle: "暂时没有推荐内容", command: command)
        case .follow:
            if session.state == .loggedIn {
                HomeFeedChannel(cache: store.followCache, blocker: store.blocker, emptyTitle: "关注的人还没有新动态", command: command)
            } else {
                StateMessage(title: "登录后查看关注", actionTitle: "去登录") { session.requireLogin() }
            }
        case .hot:
            HomeHotChannel(model: store.hot, cache: store.hotCache, command: command) { store.blocker.notify($0) }
        case .daily:
            HomeDailyChannel(model: store.daily, command: command)
        }
    }
}

/// Owns every channel's loader so scroll position and data survive paging.
@MainActor
@Observable
final class HomeStore {
    let recommend: PagedLoader<FeedItem>
    let follow: PagedLoader<FeedItem>
    let hot: HomeHotModel
    let daily: HomeDailyModel
    @ObservationIgnored let recommendCache: HomeFeedCache
    @ObservationIgnored let followCache: HomeFeedCache
    @ObservationIgnored let hotCache: HomeHotCache
    let blocker: FeedBlockCoordinator

    init(zhihu: any ZhihuService, settings: AppSettings) {
        let blocker = FeedBlockCoordinator(settings: settings)
        self.blocker = blocker
        recommend = PagedLoader(filter: { blocker.allows($0) }) { next in
            try await zhihu.recommendFeed(next: next)
        }
        follow = PagedLoader(filter: { blocker.allows($0) }) { next in
            try await zhihu.followFeed(next: next)
        }
        hot = HomeHotModel { try await zhihu.hotList() }
        daily = HomeDailyModel(latest: { try await zhihu.dailyLatest() },
                               before: { try await zhihu.dailyBefore(date: $0) })
        recommendCache = HomeFeedCache(name: "recommend", loader: recommend) { items in
            // The restored rows count as shown, so the next page doesn't repeat them.
            await zhihu.seedRecommendShown(items.map(\.ref))
        }
        followCache = HomeFeedCache(name: "follow", loader: follow)
        hotCache = HomeHotCache(model: hot)
    }
}
