import SwiftUI

/// Primary tabs in the iPad left icon rail.
enum PadRailTab: String, Hashable, CaseIterable, Sendable {
    case home, collections, history, account, search

    var title: String {
        switch self {
        case .home: "首页"
        case .collections: "收藏"
        case .history: "历史"
        case .account: "我的"
        case .search: "搜索"
        }
    }

    var systemImage: String {
        switch self {
        case .home: "house"
        case .collections: "star"
        case .history: "clock"
        case .account: "person"
        case .search: "magnifyingglass"
        }
    }

    var appTab: AppTab? {
        switch self {
        case .home: .home
        case .collections: .collections
        case .history: .history
        case .account: .account
        case .search: nil
        }
    }

    init(appTab: AppTab) {
        switch appTab {
        case .home: self = .home
        case .collections: self = .collections
        case .history: self = .history
        case .account: self = .account
        }
    }
}

struct WriteAnswerModalRequest: Identifiable, Equatable {
    var questionID: String
    var title: String
    var id: String { questionID }
}

/// Coordinates the iPad two-pane stage (`browseAndRead` ↔ `readAndComments` ↔ `focusRead`)
/// across all rail tabs without altering iPhone's `MainTabView`.
@MainActor
@Observable
final class PadStageCoordinator {
    struct ActiveCommentsSession: Equatable {
        var ref: ContentRef
        var totalCount: Int?
    }

    struct DetailQuestionReturn: Equatable {
        var questionID: String
        var answerRoute: Route
    }

    enum DetailRootTransition: Equatable {
        case crossfade
        case revealParent
    }

    var activeTab: PadRailTab
    var stageMode: PadStageMode = .browseAndRead
    var masterPaths: [PadRailTab: NavigationPath] = [:]
    var detailRoots: [PadRailTab: Route] = [:]
    var detailPaths: [PadRailTab: NavigationPath] = [:]
    var portraitPaths: [AppTab: NavigationPath] = [:]
    var commentsSession: ActiveCommentsSession?
    @ObservationIgnored var onCommentPosted: (() -> Void)?
    @ObservationIgnored var commentLikes: CommentLikeStore?
    var showSettingsSheet = false
    var writeAnswerRequest: WriteAnswerModalRequest?
    var isDetailOverlayActive = false
    var activeDetailQuestionID: String? = nil
    var activeDetailAnswerID: String? = nil
    var returnAnswerByTab: [PadRailTab: DetailQuestionReturn] = [:]
    var detailRootTransition: DetailRootTransition = .crossfade

    init(initialTab: AppTab = .home) {
        self.activeTab = PadRailTab(appTab: initialTab)
    }

    var currentDetailRoot: Route? { detailRoots[activeTab] }

    var isDetailAtRoot: Bool {
        (detailPaths[activeTab]?.isEmpty ?? true)
    }

    func masterPath(for tab: PadRailTab) -> NavigationPath {
        masterPaths[tab] ?? NavigationPath()
    }

    func setMasterPath(_ path: NavigationPath, for tab: PadRailTab) {
        masterPaths[tab] = path
    }

    func detailPath(for tab: PadRailTab) -> NavigationPath {
        detailPaths[tab] ?? NavigationPath()
    }

    func setDetailPath(_ path: NavigationPath, for tab: PadRailTab) {
        let oldCount = detailPaths[tab]?.count ?? 0
        detailPaths[tab] = path
        if tab == activeTab, path.count < oldCount, stageMode == .readAndComments {
            closeComments()
        }
    }

    func portraitPath(for tab: AppTab) -> NavigationPath {
        portraitPaths[tab] ?? NavigationPath()
    }

    func setPortraitPath(_ path: NavigationPath, for tab: AppTab) {
        portraitPaths[tab] = path
    }

    func selectTab(_ newTab: PadRailTab) {
        if newTab == activeTab {
            if newTab == .home { HomeTabSignal.shared.reselect() }
            // Tapping the active tab while in comments/focus returns cleanly to dual-pane.
            if stageMode != .browseAndRead {
                stageMode = .browseAndRead
                commentsSession = nil
                onCommentPosted = nil
                commentLikes = nil
            }
            return
        }
        activeTab = newTab
        activeDetailQuestionID = nil
        activeDetailAnswerID = nil
        detailRootTransition = .crossfade
        stageMode = .browseAndRead
        commentsSession = nil
        onCommentPosted = nil
        commentLikes = nil
        if let appTab = newTab.appTab {
            StateRestoration.shared.selectedTab = appTab.rawValue
        }
    }

    /// Routes taps from the left master column into the right detail column (or specialized sheets/stacks).
    func openDetail(_ route: Route, in tab: PadRailTab? = nil) {
        let targetTab = tab ?? activeTab
        switch route {
        case .writeAnswer(let questionID, let title):
            writeAnswerRequest = WriteAnswerModalRequest(questionID: questionID, title: title)
        case .settings, .appearanceSettings:
            showSettingsSheet = true
        case .search:
            selectTab(.search)
        case .question:
            // Question pages tapped from the left feed open in the left master column so answers open on the right.
            var path = masterPaths[targetTab] ?? NavigationPath()
            path.append(route)
            masterPaths[targetTab] = path
            if stageMode != .browseAndRead {
                stageMode = .browseAndRead
                commentsSession = nil
                onCommentPosted = nil
                commentLikes = nil
            }
        default:
            detailRootTransition = .crossfade
            returnAnswerByTab.removeValue(forKey: targetTab)
            detailRoots[targetTab] = route
            detailPaths[targetTab] = NavigationPath()
            if targetTab == activeTab {
                activeDetailQuestionID = nil
                activeDetailAnswerID = nil
            }
            if stageMode == .readAndComments {
                stageMode = .browseAndRead
                commentsSession = nil
                onCommentPosted = nil
                commentLikes = nil
            }
        }
    }

    /// Sets the initial default item for a tab only when nothing is selected yet.
    func seedInitialDetailIfNeeded(_ route: Route, for tab: PadRailTab) {
        guard detailRoots[tab] == nil else { return }
        detailRoots[tab] = route
    }

    /// Pushes a secondary route inside the right detail pane (e.g. tapping an author/link inside an answer).
    func pushInDetail(_ route: Route) {
        switch route {
        case .writeAnswer(let questionID, let title):
            writeAnswerRequest = WriteAnswerModalRequest(questionID: questionID, title: title)
        case .settings, .appearanceSettings:
            showSettingsSheet = true
        case .search:
            selectTab(.search)
        default:
            if stageMode == .readAndComments {
                closeComments()
            }
            var path = detailPaths[activeTab] ?? NavigationPath()
            path.append(route)
            detailPaths[activeTab] = path
        }
    }

    func toggleComments(for ref: ContentRef, totalCount: Int?, likes: CommentLikeStore? = nil, onPosted: @escaping () -> Void) {
        if stageMode == .readAndComments, commentsSession?.ref == ref {
            closeComments()
        } else {
            commentsSession = ActiveCommentsSession(ref: ref, totalCount: totalCount)
            onCommentPosted = onPosted
            commentLikes = likes
            stageMode = .readAndComments
        }
    }

    func syncReaderDocument(_ ref: ContentRef, totalCount: Int?, likes: CommentLikeStore? = nil, onPosted: @escaping () -> Void) {
        guard stageMode == .readAndComments else { return }
        commentsSession = ActiveCommentsSession(ref: ref, totalCount: totalCount)
        onCommentPosted = onPosted
        commentLikes = likes
    }

    func closeComments() {
        commentsSession = nil
        onCommentPosted = nil
        commentLikes = nil
        if stageMode == .readAndComments {
            stageMode = .browseAndRead
        }
    }

    func restoreBrowseAndRead() {
        commentsSession = nil
        onCommentPosted = nil
        commentLikes = nil
        stageMode = .browseAndRead
    }

    func recordLastDetailAnswer(id: String, questionID: String?) {
        activeDetailAnswerID = id
        activeDetailQuestionID = questionID
        if case .question(let rootQID) = detailRoots[activeTab],
           let qid = questionID,
           rootQID == qid {
            returnAnswerByTab[activeTab] = DetailQuestionReturn(
                questionID: rootQID,
                answerRoute: .answer(id: id)
            )
        }
    }

    var canOpenQuestionInDetail: Bool {
        guard stageMode == .browseAndRead,
              isDetailAtRoot,
              !isDetailOverlayActive,
              let qid = activeDetailQuestionID, !qid.isEmpty
        else { return false }
        if case .question(let currentQID) = detailRoots[activeTab], currentQID == qid {
            return false
        }
        return true
    }

    var canReturnToAnswerFromDetailQuestion: Bool {
        guard stageMode == .browseAndRead,
              isDetailAtRoot,
              !isDetailOverlayActive,
              case .question(let currentQID) = detailRoots[activeTab],
              returnAnswerByTab[activeTab]?.questionID == currentQID
        else { return false }
        return true
    }

    @discardableResult
    func handleDetailRightSwipe() -> Bool {
        if stageMode != .browseAndRead {
            restoreBrowseAndRead()
            return true
        }
        guard canOpenQuestionInDetail, let qid = activeDetailQuestionID else { return false }
        let answerRoute: Route? = {
            if let aid = activeDetailAnswerID, !aid.isEmpty {
                return .answer(id: aid)
            }
            if case .answer = detailRoots[activeTab] {
                return detailRoots[activeTab]
            }
            return nil
        }()
        if let answerRoute {
            returnAnswerByTab[activeTab] = DetailQuestionReturn(questionID: qid, answerRoute: answerRoute)
        }
        detailRootTransition = .revealParent
        detailRoots[activeTab] = .question(id: qid)
        detailPaths[activeTab] = NavigationPath()
        activeDetailQuestionID = nil
        activeDetailAnswerID = nil
        return true
    }

    @discardableResult
    func handleDetailQuestionLeftSwipe() -> Bool {
        guard canReturnToAnswerFromDetailQuestion, let entry = returnAnswerByTab[activeTab] else { return false }
        var path = detailPaths[activeTab] ?? NavigationPath()
        path.append(entry.answerRoute)
        detailPaths[activeTab] = path
        return true
    }

    func toggleFocusOrSidebar() {
        switch stageMode {
        case .browseAndRead:
            stageMode = .focusRead
        case .focusRead:
            stageMode = .browseAndRead
        case .readAndComments:
            closeComments()
        }
    }

    func handleLayoutTransition(from oldMode: LayoutMode, to newMode: LayoutMode) {
        guard oldMode != newMode else { return }
        if newMode != .wideLandscape {
            // Leave two-pane comments/focus cleanly when collapsing into portrait/split view.
            commentsSession = nil
            onCommentPosted = nil
            commentLikes = nil
            stageMode = .browseAndRead
        }
    }
}

/// Top-level iPad container measuring real window width and routing between
/// `PadShellView` (wide landscape) and `PadPortraitTabShell` (portrait / narrow split view).
struct PadAdaptiveRootView: View {
    @Environment(ZhihuSession.self) private var session
    @Environment(\.zhihu) private var zhihu
    @Environment(\.scenePhase) private var scenePhase

    @State private var coordinator = PadStageCoordinator(
        initialTab: StateRestoration.shared.selectedTab.flatMap(AppTab.init(rawValue:)) ?? .home
    )
    @State private var needsBackgroundRefresh = true
    private let unread = UnreadCenter.shared

    var body: some View {
        GeometryReader { proxy in
            let metrics = LayoutMetrics.resolve(width: proxy.size.width, isPadIdiom: true)
            PadShellView()
                .environment(\.layoutMetrics, metrics)
                .environment(coordinator)
                .onChange(of: metrics.mode) { oldMode, newMode in
                    coordinator.handleLayoutTransition(from: oldMode, to: newMode)
                }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { needsBackgroundRefresh = true }
        }
        .task(id: scenePhase) {
            if scenePhase == .active, needsBackgroundRefresh {
                needsBackgroundRefresh = false
                await unread.refresh(using: zhihu, loggedIn: session.isLoggedIn)
            }
        }
        .task(id: session.isLoggedIn) {
            if session.isLoggedIn, session.me == nil {
                _ = try? await zhihu.me()
            }
        }
        .task {
            try? await Task.sleep(for: .seconds(4))
            LaunchRestoreGuard.finish()
        }
    }
}

/// Persistent adaptive iPad shell: renders two-pane (`rail + master + detail/comments`) in wide
/// landscape and single-column with bottom tab bar in portrait / narrow Split View, keeping the
/// primary tab stack and scroll views alive across every orientation or window-size transition.
struct PadShellView: View {
    @Environment(PadStageCoordinator.self) private var coordinator
    @Environment(AppSettings.self) private var settings
    @Environment(\.layoutMetrics) private var metrics
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var visitedTabs: Set<PadRailTab> = []
    @State private var commentsDragOffset: CGFloat = 0

    private var activeAppTab: AppTab {
        coordinator.activeTab.appTab ?? .home
    }

    var body: some View {
        @Bindable var coordinator = coordinator
        let isWideLandscape = metrics.mode == .wideLandscape
        let visiblePrimaryTab: PadRailTab = isWideLandscape ? coordinator.activeTab : PadRailTab(appTab: activeAppTab)
        let masterAtQuestion = !(coordinator.masterPaths[visiblePrimaryTab]?.isEmpty ?? true)
        let showsMaster = isWideLandscape ? (coordinator.stageMode == .browseAndRead) : true
        let showsPortraitBottomBar = !isWideLandscape && coordinator.portraitPath(for: activeAppTab).isEmpty
        let masterWidth: CGFloat = {
            if masterAtQuestion { return LayoutMetrics.standardListWidth }
            switch visiblePrimaryTab {
            case .home: return LayoutMetrics.homeListWidth
            case .history, .account: return LayoutMetrics.standardListWidth
            case .collections, .search: return LayoutMetrics.wideListWidth
            }
        }()

        ZStack(alignment: .bottom) {
            HStack(spacing: 0) {
                if isWideLandscape && coordinator.stageMode != .focusRead {
                    PadIconRail()
                        .transition(reduceMotion ? .opacity : .move(edge: .leading).combined(with: .opacity))
                    Rectangle().fill(Palette.hairline).frame(width: 0.5)
                }

                ZStack {
                    ForEach(PadRailTab.allCases, id: \.self) { tabItem in
                        if visitedTabs.contains(tabItem) || tabItem == visiblePrimaryTab {
                            let isActive = tabItem == visiblePrimaryTab
                            primaryColumn(for: tabItem, isWideLandscape: isWideLandscape)
                                .opacity(isActive ? 1 : 0)
                                .allowsHitTesting(isActive)
                                .accessibilityHidden(!isActive)
                        }
                    }
                }
                .frame(width: isWideLandscape ? (showsMaster ? masterWidth : 0) : nil)
                .frame(maxWidth: isWideLandscape ? nil : .infinity, maxHeight: .infinity)
                .clipped()
                .opacity(showsMaster ? 1 : 0)
                .allowsHitTesting(showsMaster)
                .accessibilityHidden(!showsMaster)

                if isWideLandscape && showsMaster {
                    Rectangle().fill(Palette.hairline).frame(width: 0.5)
                }

                if isWideLandscape {
                    detailColumn(for: visiblePrimaryTab)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }

                if isWideLandscape, coordinator.stageMode == .readAndComments, let session = coordinator.commentsSession {
                    HStack(spacing: 0) {
                        Rectangle().fill(Palette.hairline).frame(width: 0.5)
                        CommentsView(
                            ref: session.ref,
                            totalCount: session.totalCount,
                            isEmbedded: true,
                            onPosted: { coordinator.onCommentPosted?() },
                            onOpenRoute: { coordinator.pushInDetail($0) },
                            onClose: {
                                withAnimation(Motion.springOrFade(Motion.smooth, reduceMotion: reduceMotion)) {
                                    coordinator.closeComments()
                                }
                            },
                            onEmbeddedDragOffset: { offset, animated in
                                if animated {
                                    withAnimation(Motion.anim(Motion.interactive, reduceMotion: reduceMotion)) {
                                        commentsDragOffset = offset
                                    }
                                } else {
                                    commentsDragOffset = offset
                                }
                            }
                        )
                        .id(session.ref)
                        .environment(\.commentLikes, coordinator.commentLikes)
                        .frame(width: LayoutMetrics.commentsPaneWidth)
                    }
                    .offset(x: commentsDragOffset)
                    .onAppear { commentsDragOffset = 0 }
                    .transition(reduceMotion ? .opacity : .move(edge: .trailing).combined(with: .opacity))
                }
            }
            .animation(Motion.springOrFade(Motion.smooth, reduceMotion: reduceMotion), value: coordinator.stageMode)

            if showsPortraitBottomBar {
                portraitBottomBar
                    .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
            }
        }
        .background(Palette.background.ignoresSafeArea())
        .animation(Motion.springOrFade(Motion.snappy, reduceMotion: reduceMotion), value: showsPortraitBottomBar)
        .onAppear { visitedTabs.insert(visiblePrimaryTab) }
        .onChange(of: visiblePrimaryTab) { _, new in visitedTabs.insert(new) }
        .onChange(of: coordinator.stageMode) { _, newMode in
            if newMode == .readAndComments { commentsDragOffset = 0 }
        }
        .sheet(isPresented: $coordinator.showSettingsSheet) {
            SettingsSheetStack()
                .environment(settings)
                .presentationSizing(.form)
        }
        .sheet(item: $coordinator.writeAnswerRequest) { request in
            WriteAnswerView(questionID: request.questionID, questionTitle: request.title)
                .environment(settings)
                .presentationSizing(.page)
        }
    }

    private var portraitBottomBar: some View {
        let isPortraitPad = metrics.mode == .mediumPortrait
        return HStack(spacing: 0) {
            ForEach(AppTab.allCases, id: \.self) { tab in
                let selected = activeAppTab == tab
                let railTab = PadRailTab(appTab: tab)
                let canHaveUnreadDot = tab == .account
                Button {
                    if !selected { Haptics.selection() }
                    withAnimation(Motion.springOrFade(Motion.snappy, reduceMotion: reduceMotion)) {
                        coordinator.selectTab(railTab)
                    }
                } label: {
                    ZStack(alignment: .topTrailing) {
                        VStack(spacing: isPortraitPad ? 4 : 3) {
                            Image(systemName: railTab.systemImage)
                                .symbolVariant(selected ? .fill : .none)
                                .font(.system(size: isPortraitPad ? 21 : 19, weight: .medium))
                            Text(railTab.title)
                                .font(Typo.sans(isPortraitPad ? 11.5 : 10.5, weight: selected ? .semibold : .medium))
                        }
                        .foregroundStyle(selected ? Palette.blue : Palette.secondary)
                        .frame(maxWidth: .infinity)
                        .frame(height: isPortraitPad ? 58 : 54)
                        .contentShape(Rectangle())

                        if canHaveUnreadDot {
                            PadUnreadDot(size: isPortraitPad ? 8 : 7, strokeColor: Palette.surface)
                                .offset(x: isPortraitPad ? -20 : -18, y: isPortraitPad ? 8 : 7)
                        }
                    }
                }
                .buttonStyle(TactileIconButtonStyle())
                .accessibilityLabel(railTab.title)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(.horizontal, isPortraitPad ? 110 : 12)
        .padding(.top, 4)
        .padding(.bottom, 6)
        .background(.ultraThinMaterial)
        .overlay(alignment: .top) {
            Rectangle().fill(Palette.hairline).frame(height: 0.5)
        }
    }

    private func primaryColumn(for tab: PadRailTab, isWideLandscape: Bool) -> some View {
        let pathBinding = Binding<NavigationPath>(
            get: {
                if isWideLandscape {
                    return coordinator.masterPath(for: tab)
                } else if let appTab = tab.appTab {
                    return coordinator.portraitPath(for: appTab)
                }
                return NavigationPath()
            },
            set: { newPath in
                if isWideLandscape {
                    coordinator.setMasterPath(newPath, for: tab)
                } else if let appTab = tab.appTab {
                    coordinator.setPortraitPath(newPath, for: appTab)
                }
            }
        )
        return NavigationStack(path: pathBinding) {
            masterRoot(for: tab)
                .withRoutes()
                .fullScreenSwipeBack()
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    if !isWideLandscape, let appTab = tab.appTab, coordinator.portraitPath(for: appTab).isEmpty {
                        Color.clear.frame(height: metrics.mode == .mediumPortrait ? 64 : 60)
                    }
                }
        }
        .environment(\.openDetail, isWideLandscape ? OpenDetailAction { route in
            withAnimation(Motion.springOrFade(Motion.snappy, reduceMotion: reduceMotion)) {
                coordinator.openDetail(route, in: tab)
            }
        } : nil)
        .environment(\.selectedDetailRoute, isWideLandscape ? coordinator.detailRoots[tab] : nil)
        .environment(\.openPadSearch, isWideLandscape ? {
            Haptics.selection()
            withAnimation(Motion.springOrFade(Motion.snappy, reduceMotion: reduceMotion)) {
                coordinator.selectTab(.search)
            }
        } : nil)
        .environment(\.openPadSettings, isWideLandscape ? { coordinator.showSettingsSheet = true } : nil)
        .environment(\.openPadWriteAnswer, isWideLandscape ? { qid, title in
            coordinator.writeAnswerRequest = WriteAnswerModalRequest(questionID: qid, title: title)
        } : nil)
        .environment(\.pushRoute, PushRouteAction { route in
            if isWideLandscape {
                coordinator.openDetail(route, in: tab)
            } else if let appTab = tab.appTab {
                var path = coordinator.portraitPath(for: appTab)
                path.append(route)
                coordinator.setPortraitPath(path, for: appTab)
            }
        })
    }

    @ViewBuilder
    private func masterRoot(for tab: PadRailTab) -> some View {
        switch tab {
        case .home: HomeView()
        case .collections: CollectionsView()
        case .history: HistoryView()
        case .account: AccountView()
        case .search: SearchView(isEmbeddedInRail: true)
        }
    }

    @ViewBuilder
    private func detailColumn(for tab: PadRailTab) -> some View {
        if let root = coordinator.detailRoots[tab] {
            let pathBinding = Binding<NavigationPath>(
                get: { coordinator.detailPath(for: tab) },
                set: { coordinator.setDetailPath($0, for: tab) }
            )
            let rootTransition: AnyTransition = {
                if reduceMotion || coordinator.detailRootTransition == .crossfade {
                    return .opacity
                }
                return .asymmetric(
                    insertion: .move(edge: .leading).combined(with: .opacity),
                    removal: .move(edge: .trailing).combined(with: .opacity)
                )
            }()
            NavigationStack(path: pathBinding) {
                ZStack {
                    routeDestination(root)
                        .id(root)
                        .transition(rootTransition)
                }
                .withRoutes()
                .fullScreenSwipeBack(enabled: coordinator.stageMode == .browseAndRead)
                .swipeRightToClosePane(
                    enabled: (coordinator.stageMode != .browseAndRead || coordinator.canOpenQuestionInDetail)
                        && (coordinator.stageMode != .browseAndRead || coordinator.isDetailAtRoot)
                        && !coordinator.isDetailOverlayActive,
                    allowWhenPushed: coordinator.stageMode != .browseAndRead,
                    onDragOffset: { offset, animated in
                        guard coordinator.stageMode == .readAndComments else { return }
                        if animated {
                            withAnimation(Motion.anim(Motion.interactive, reduceMotion: reduceMotion)) {
                                commentsDragOffset = offset
                            }
                        } else {
                            commentsDragOffset = offset
                        }
                    },
                    onClose: {
                        withAnimation(Motion.springOrFade(Motion.smooth, reduceMotion: reduceMotion)) {
                            _ = coordinator.handleDetailRightSwipe()
                        }
                    }
                )
                .swipeLeftToAction(
                    enabled: coordinator.canReturnToAnswerFromDetailQuestion
                ) {
                    withAnimation(Motion.springOrFade(Motion.smooth, reduceMotion: reduceMotion)) {
                        _ = coordinator.handleDetailQuestionLeftSwipe()
                    }
                }
            }
            .clipped()
            .environment(\.padDetailEmbedded, true)
            .environment(\.openDetail, nil)
            .environment(\.openPadSettings, { coordinator.showSettingsSheet = true })
            .environment(\.openPadWriteAnswer, { qid, title in
                coordinator.writeAnswerRequest = WriteAnswerModalRequest(questionID: qid, title: title)
            })
            .environment(\.pushRoute, PushRouteAction { coordinator.pushInDetail($0) })
        } else {
            ZStack {
                Palette.background.ignoresSafeArea()
                VStack(spacing: 12) {
                    Text("知")
                        .font(Typo.serif(28, weight: .bold))
                        .foregroundStyle(Palette.tertiary)
                        .frame(width: 56, height: 56)
                        .background(Palette.groupedBackground, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
            }
        }
    }
}

/// 80pt vertical icon rail tuned for 326 ppi iPad mini landscape thumb reach.
struct PadIconRail: View {
    @Environment(PadStageCoordinator.self) private var coordinator
    @Environment(ZhihuSession.self) private var session
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var railNS

    private let mainTabs: [PadRailTab] = [.home, .collections, .history, .account]

    var body: some View {
        let me = session.isLoggedIn ? session.me : nil
        VStack(spacing: 12) {
            Button {
                if session.isLoggedIn {
                    if coordinator.activeTab != .account { Haptics.selection() }
                    withAnimation(Motion.springOrFade(Motion.snappy, reduceMotion: reduceMotion)) {
                        coordinator.selectTab(.account)
                    }
                } else {
                    session.requireLogin()
                }
            } label: {
                Group {
                    if session.isLoggedIn {
                        AvatarView(
                            author: Author(
                                id: me?.id ?? "",
                                urlToken: me?.urlToken ?? "",
                                name: me?.name ?? "我",
                                avatarURL: me?.avatarURL
                            ),
                            size: 36
                        )
                        .overlay(
                            Circle().strokeBorder(
                                coordinator.activeTab == .account ? Palette.blue : Palette.hairline,
                                lineWidth: coordinator.activeTab == .account ? 1.5 : 0.5
                            )
                        )
                    } else {
                        Text("知")
                            .font(Typo.serif(18, weight: .bold))
                            .foregroundStyle(Palette.onBlue)
                            .frame(width: 36, height: 36)
                            .background(Palette.blue, in: Circle())
                    }
                }
                .frame(width: 64, height: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(TactileIconButtonStyle())
            .accessibilityLabel(session.isLoggedIn ? (me?.name ?? "我的") : "登录")
            .padding(.bottom, 6)

            ForEach(mainTabs, id: \.self) { item in
                railButton(item, canHaveUnreadDot: item == .account)
            }

            Spacer(minLength: 8)

            railButton(.search, canHaveUnreadDot: false)

            Button {
                coordinator.showSettingsSheet = true
            } label: {
                VStack(spacing: 4) {
                    Image(systemName: "gearshape")
                        .font(.system(size: 22, weight: .medium))
                    Text("设置")
                        .font(Typo.sans(12, weight: .medium))
                }
                .foregroundStyle(Palette.secondary)
                .frame(width: 64, height: 56)
                .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .buttonStyle(TactileIconButtonStyle())
            .accessibilityLabel("设置")
            .padding(.bottom, 12)
        }
        .frame(width: LayoutMetrics.railWidth)
        .frame(maxHeight: .infinity)
        .background(Palette.groupedBackground.ignoresSafeArea())
    }

    private func railButton(_ item: PadRailTab, canHaveUnreadDot: Bool) -> some View {
        let selected = coordinator.activeTab == item
        return Button {
            if !selected { Haptics.selection() }
            withAnimation(Motion.springOrFade(Motion.snappy, reduceMotion: reduceMotion)) {
                coordinator.selectTab(item)
            }
        } label: {
            ZStack(alignment: .topTrailing) {
                VStack(spacing: 4) {
                    Image(systemName: item.systemImage)
                        .symbolVariant(selected ? .fill : .none)
                        .font(.system(size: 22, weight: .medium))
                    Text(item.title)
                        .font(Typo.sans(12, weight: selected ? .semibold : .medium))
                }
                .foregroundStyle(selected ? Palette.blue : Palette.secondary)
                .frame(width: 64, height: 56)
                .background {
                    if selected {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(Palette.blueTint)
                            .matchedGeometryEffect(id: "pad-rail-pill", in: railNS)
                    }
                }
                .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

                if canHaveUnreadDot {
                    PadUnreadDot(size: 8, strokeColor: Palette.groupedBackground)
                        .offset(x: -11, y: 7)
                }
            }
        }
        .buttonStyle(TactileIconButtonStyle())
        .accessibilityLabel(item.title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct PadUnreadDot: View {
    var size: CGFloat
    var strokeColor: Color
    private let unread = UnreadCenter.shared

    var body: some View {
        if unread.total > 0 {
            Circle()
                .fill(Palette.blue)
                .frame(width: size, height: size)
                .overlay(Circle().stroke(strokeColor, lineWidth: 1.5))
                .accessibilityLabel("有新消息")
        }
    }
}
