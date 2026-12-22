import SwiftUI

struct ReaderView: View {
    var source: ReaderSource

    @Environment(\.dismiss) private var dismiss
    @Environment(\.zhihu) private var zhihu
    @Environment(AppSettings.self) private var settings
    @Environment(\.pushRoute) private var pushRoute
    @Environment(\.layoutMetrics) private var layoutMetrics
    @Environment(\.padDetailEmbedded) private var padDetailEmbedded
    @Environment(PadStageCoordinator.self) private var coordinator: PadStageCoordinator?

    @State private var model: ReaderViewModel
    @State private var scroll = ReaderScrollModel()
    @State private var position = ReaderPositionMemory()
    @State private var showSettings = false
    @State private var showComments = false
    @State private var showPortraitComments = false
    @State private var showCollect = false
    @State private var confirmUnfollow = false
    @State private var composer: CommentComposerRequest?
    /// Kept when the composer is dismissed without posting.
    @State private var commentDraft = ""
    @State private var commentLikes = CommentLikeStore()
    @State private var viewer: ReaderViewerSelection?
    @State private var linkedRoute: Route?
    @State private var webLink: ReaderWebLink?
    /// Zhihu's page for unlocking paid content (开通盐选会员 / 购买).
    @State private var payLink: ReaderWebLink?
    /// Set when the Zhihu App was opened to unlock: reload once the reader comes back.
    @State private var awaitingAppUnlock = false
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var exportTask: Task<Void, Never>?
    @State private var exportResult: ReaderExportResult?
    @State private var openURLBox = ReaderOpenURLBox()
    @State private var drawerDragOffset: CGFloat = 0
    @State private var idleTimerToken = UUID()

    init(source: ReaderSource) {
        self.source = source
        _model = State(initialValue: ReaderViewModel(source: source))
    }

    private var isWideEmbedded: Bool {
        layoutMetrics.mode == .wideLandscape && padDetailEmbedded
    }

    private var isWideEmbeddedAtRoot: Bool {
        isWideEmbedded && (coordinator?.isDetailAtRoot ?? true)
    }

    private var usesPopoverSettings: Bool {
        layoutMetrics.isPadIdiom && layoutMetrics.mode != .compact
    }

    private var commentsActive: Bool {
        if isWideEmbedded {
            return coordinator?.stageMode == .readAndComments && coordinator?.commentsSession?.ref == model.document?.ref
        }
        if layoutMetrics.mode == .mediumPortrait {
            return showPortraitComments
        }
        return false
    }

    private var currentStageMode: PadStageMode {
        isWideEmbedded ? (coordinator?.stageMode ?? .browseAndRead) : .browseAndRead
    }

    private var readingMaxWidth: CGFloat? {
        layoutMetrics.readingMaxWidth(stage: currentStageMode, preference: settings.padReadingWidth)
    }

    var body: some View {
        let theme = settings.readerTheme
        let _ = openURLBox.set { handle($0) }
        ZStack(alignment: .top) {
            theme.background.ignoresSafeArea()

            content(theme)
                .environment(\.commentLikes, commentLikes)

            ReaderTopBar(
                document: model.document,
                theme: theme,
                scroll: scroll,
                settingsOpen: showSettings,
                onBack: {
                    if isWideEmbedded && commentsActive {
                        withAnimation(Motion.springOrFade(Motion.smooth, reduceMotion: reduceMotion)) {
                            coordinator?.closeComments()
                        }
                    }
                    dismiss()
                },
                onSettings: { showSettings = true },
                onOpenRoute: { open($0) },
                onOpenWeb: { openWeb($0) },
                onOpenZhihuWeb: { payLink = ReaderWebLink(url: $0) },
                onReload: { Task { await model.reload(zhihu) } },
                canExport: canExport,
                onCopyText: { copyText() },
                onCopyMarkdown: { copyMarkdown() },
                onExportImage: { exportLongImage() },
                showsSidebarButton: isWideEmbeddedAtRoot,
                sidebarActive: isWideEmbeddedAtRoot && coordinator?.stageMode != .browseAndRead,
                onToggleSidebar: {
                    withAnimation(Motion.springOrFade(Motion.smooth, reduceMotion: reduceMotion)) {
                        coordinator?.toggleFocusOrSidebar()
                    }
                },
                popoverSettings: usesPopoverSettings ? $showSettings : nil
            )

            if let document = model.document, document.supportsActions {
                ReaderFloatingBar(
                    document: document,
                    theme: theme,
                    scroll: scroll,
                    author: authorState(document),
                    actions: barActions(document),
                    showsNext: showsNextButton(document),
                    isLoadingNext: model.isLoadingNext,
                    commentsActive: commentsActive,
                    maxWidth: readingMaxWidth,
                    onNext: { Task { await model.nextAnswer(zhihu) } }
                )
            }
        }
        .overlay {
            if layoutMetrics.mode == .mediumPortrait, showPortraitComments, let ref = model.document?.ref {
                portraitCommentsDrawer(ref: ref)
            }
        }
        .overlay {
            ZStack {
                if let request = composer {
                    CommentComposerOverlay(
                        request: request,
                        draft: $commentDraft,
                        onClose: {
                            withAnimation(Motion.anim(Motion.quickFade, reduceMotion: reduceMotion)) {
                                composer = nil
                            }
                        },
                        onPosted: { posted in
                            withAnimation(Motion.anim(Motion.quickFade, reduceMotion: reduceMotion)) {
                                composer = nil
                            }
                            model.commentPosted(posted)
                        }
                    )
                    .transition(.opacity)
                }
            }
            .animation(Motion.anim(Motion.quickFade, reduceMotion: reduceMotion), value: composer)
        }
        .overlay(alignment: .bottom) { toastView(theme) }
        .overlay {
            ZStack {
                if exportTask != nil {
                    ReaderExportHUD(theme: theme) {
                        withAnimation(Motion.anim(Motion.quickFade, reduceMotion: reduceMotion)) {
                            exportTask?.cancel()
                            exportTask = nil
                        }
                    }
                }
            }
            .animation(Motion.anim(Motion.quickFade, reduceMotion: reduceMotion), value: exportTask != nil)
        }
        .tint(theme.accent)
        .environment(\.openURL, openURLBox.action)
        .swipeLeftToAction(enabled: canSwipeLeftToComments) {
            openCommentsFromSwipe()
        }
        .toolbar(.hidden, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
        .navigationBarBackButtonHidden()
        .navigationDestination(item: $linkedRoute) { ReaderRouteDestination(route: $0).fullScreenSwipeBack() }
        .confirmationDialog(
            "取消关注 \(model.document?.author?.name ?? "")？",
            isPresented: $confirmUnfollow,
            titleVisibility: .visible
        ) {
            Button("取消关注", role: .destructive) { Task { await model.setFollowing(false, zhihu) } }
            Button("取消", role: .cancel) {}
        }
        .sheet(isPresented: Binding(
            get: { !usesPopoverSettings && showSettings },
            set: { if !$0 { showSettings = false } }
        )) {
            ReaderSettingsSheet()
                .swipeRightToDismissSheet()
                .presentationDetents([.height(252)])
                .presentationDragIndicator(.visible)
                .presentationBackgroundInteraction(.enabled)
                .presentationBackground(theme.panel)
        }
        .sheet(isPresented: $showComments) {
            if let ref = model.document?.ref {
                // The live count: posting from the sheet bumps it through `commentPosted`.
                CommentsView(ref: ref, totalCount: model.document?.commentCount, onPosted: { model.commentPosted(showToast: false) },
                             onOpenRoute: { open($0) })
                    .environment(\.commentLikes, commentLikes)
                    .presentationDetents([.large])
                    .presentationDragIndicator(.visible)
            }
        }
        .sheet(isPresented: $showCollect) {
            ReaderCollectSheet(model: model, theme: theme)
                .swipeRightToDismissSheet()
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
                .presentationBackground(theme.panel)
        }
        .sheet(item: $webLink) { link in
            ReaderSafariView(url: link.url).ignoresSafeArea()
        }
        .sheet(item: $payLink, onDismiss: {
            // A purchase or a new 盐选会员 shows up in `paid_info` / `/me`: reload locked documents with fresh status.
            if model.document?.isLocked == true {
                Task { await model.reload(zhihu, refreshAccess: true) }
            }
        }) { link in
            ReaderPaySheet(url: link.url)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
        .sheet(item: $exportResult) { result in
            ReaderLongImageSheet(result: result, theme: theme)
                .swipeRightToDismissSheet()
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
                .presentationBackground(theme.panel)
        }
        .fullScreenCover(item: $viewer) { selection in
            ReaderImageViewer(images: selection.images, index: selection.index)
        }
        .task { await model.loadIfNeeded(zhihu) }
        .task {
            // The quick-comment row shows the signed-in user's avatar.
            let session = ZhihuSession.shared
            if session.isLoggedIn, session.me == nil { _ = try? await zhihu.me() }
        }
        .task(id: model.toast) {
            guard model.toast != nil else { return }
            try? await Task.sleep(for: .seconds(2))
            model.toast = nil
        }
        .onChange(of: model.document?.ref) { _, _ in
            scroll.reset()
            showPortraitComments = false
            syncDetailAnswerContext()
            if isWideEmbedded, coordinator?.stageMode == .readAndComments, let document = model.document {
                coordinator?.syncReaderDocument(document.ref, totalCount: document.commentCount, likes: commentLikes) {
                    model.commentPosted(showToast: false)
                }
            }
        }
        .onChange(of: model.document?.questionID) { _, _ in
            syncDetailAnswerContext()
        }
        .onChange(of: isWideEmbeddedAtRoot) { _, _ in
            syncDetailAnswerContext()
        }
        .onChange(of: layoutMetrics.mode) { _, newMode in
            if newMode != .mediumPortrait { showPortraitComments = false }
        }
        .onChange(of: showPortraitComments) { _, showing in
            if showing { drawerDragOffset = 0 }
        }
        .onChange(of: composer != nil) { _, isActive in
            if padDetailEmbedded {
                coordinator?.isDetailOverlayActive = isActive || exportTask != nil
            }
        }
        .onChange(of: exportTask != nil) { _, isActive in
            if padDetailEmbedded {
                coordinator?.isDetailOverlayActive = isActive || composer != nil
            }
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active, awaitingAppUnlock else { return }
            awaitingAppUnlock = false
            Task { await model.reload(zhihu, refreshAccess: true) }
        }
        .onAppear {
            ScreenIdleTimerCoordinator.shared.beginReadingSession(idleTimerToken)
            syncDetailAnswerContext()
        }
        .onDisappear {
            ScreenIdleTimerCoordinator.shared.endReadingSession(idleTimerToken)
            if padDetailEmbedded {
                coordinator?.isDetailOverlayActive = false
            }
        }
    }

    /// The app's own column page; Zhihu's web page when the card has no column id.
    private func openColumn(_ card: PaidCard, _ document: ReaderDocument) {
        if let id = card.columnID {
            open(.column(id: id))
        } else {
            subscribe(card, document)
        }
    }

    /// Zhihu's own column page in the signed-in web sheet: its 订阅 checkout works there.
    private func subscribe(_ card: PaidCard, _ document: ReaderDocument) {
        if let url = card.columnURL ?? document.shareURL { payLink = ReaderWebLink(url: url) }
    }

    /// The official app, where 开通盐选会员 / 单篇购买 work; its web page otherwise.
    private func openInZhihuApp(_ document: ReaderDocument) {
        let path = document.ref.kind == .article ? "articles" : "answers"
        guard let appURL = URL(string: "zhihu://\(path)/\(document.ref.id)") else { return }
        UIApplication.shared.open(appURL) { opened in
            if opened {
                awaitingAppUnlock = true
            } else if let url = document.shareURL {
                payLink = ReaderWebLink(url: url)
            }
        }
    }

    // MARK: Action bar

    private func authorState(_ document: ReaderDocument) -> ReaderAuthorState {
        guard let author = document.author, !author.urlToken.isEmpty else {
            return ReaderAuthorState(isFollowing: nil, canFollow: false)
        }
        let mine = ZhihuSession.shared.me?.urlToken == author.urlToken
        return ReaderAuthorState(isFollowing: model.followed[author.urlToken], canFollow: !mine)
    }

    private func headerExtras(_ document: ReaderDocument) -> ReaderHeaderExtras {
        let state = authorState(document)
        let token = document.author?.urlToken ?? ""
        return ReaderHeaderExtras(
            questionStats: model.questionStats,
            profile: token.isEmpty ? nil : model.authorProfiles[token],
            isFollowing: state.canFollow ? state.isFollowing : nil,
            onFollow: barActions(document).onFollow
        )
    }

    private func barActions(_ document: ReaderDocument) -> ReaderBarActions {
        ReaderBarActions(
            onUp: { Task { await model.vote(.up, zhihu) } },
            onDown: { Task { await model.vote(.down, zhihu) } },
            onCollect: { showCollect = true },
            onComments: {
                openComments(for: document)
            },
            onAuthor: {
                if let token = document.author?.urlToken, !token.isEmpty { open(.person(urlToken: token)) }
            },
            onFollow: {
                guard let token = document.author?.urlToken, let following = model.followed[token] else { return }
                if following { confirmUnfollow = true } else { Task { await model.setFollowing(true, zhihu) } }
            },
            onWrite: { stickers in
                withAnimation(Motion.anim(Motion.quickFade, reduceMotion: reduceMotion)) {
                    composer = CommentComposerRequest(ref: document.ref, startsWithStickers: stickers)
                }
            }
        )
    }

    private var canSwipeLeftToComments: Bool {
        guard let doc = model.document, doc.supportsActions else { return false }
        return !commentsActive
            && !showComments
            && !showPortraitComments
            && !showSettings
            && !showCollect
            && composer == nil
            && exportTask == nil
            && viewer == nil
    }

    private func openComments(for document: ReaderDocument) {
        if isWideEmbedded {
            withAnimation(Motion.springOrFade(Motion.smooth, reduceMotion: reduceMotion)) {
                coordinator?.toggleComments(for: document.ref, totalCount: document.commentCount, likes: commentLikes) {
                    model.commentPosted(showToast: false)
                }
            }
        } else if layoutMetrics.mode == .mediumPortrait {
            withAnimation(Motion.springOrFade(Motion.smooth, reduceMotion: reduceMotion)) {
                showPortraitComments.toggle()
            }
        } else {
            showComments = true
        }
    }

    private func openCommentsFromSwipe() {
        guard let document = model.document, canSwipeLeftToComments else { return }
        openComments(for: document)
    }

    private func syncDetailAnswerContext() {
        guard isWideEmbedded else { return }
        if let doc = model.document, doc.ref.kind == .answer {
            coordinator?.recordLastDetailAnswer(id: doc.ref.id, questionID: doc.questionID)
        } else if isWideEmbeddedAtRoot {
            coordinator?.activeDetailQuestionID = nil
            coordinator?.activeDetailAnswerID = nil
        }
    }

    /// The round 下一个回答 button: only for answers that have a next one (or where that is not known yet
    /// because the lookup failed, so a tap can retry).
    private func showsNextButton(_ document: ReaderDocument) -> Bool {
        guard document.ref.kind == .answer else { return false }
        switch model.nextState {
        case .available, .failed: return true
        case .unknown, .none: return false
        }
    }

    // MARK: Content

    @ViewBuilder
    private func content(_ theme: ReaderTheme) -> some View {
        switch model.phase {
        case .loading where model.document == nil:
            ScrollView { ReaderSkeletonView(theme: theme) }
                .contentMargins(.top, ReaderBarMetrics.topBarHeight, for: .scrollContent)
                .scrollDisabled(true)
        case .failed(let message) where model.document == nil:
            ReaderMessage(theme: theme, title: "加载失败", message: message, actionTitle: "重试") {
                Task { await model.reload(zhihu) }
            }
            .padding(.top, ReaderBarMetrics.topBarHeight)
        default:
            if let document = model.document {
                article(document, theme)
            } else {
                ReaderSkeletonView(theme: theme)
                    .padding(.top, ReaderBarMetrics.topBarHeight)
            }
        }
    }

    private func article(_ document: ReaderDocument, _ theme: ReaderTheme) -> some View {
        let typo = ReaderTypography(settings)
        let key = "\(document.ref.kind.rawValue)-\(document.ref.id)"
        return ScrollViewReader { proxy in
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 0) {
                    ReaderHeaderView(document: document, typo: typo, scroll: scroll, extras: headerExtras(document))
                    if let card = document.paywall?.card, let column = card.columnTitle {
                        ReaderColumnBanner(title: column, theme: theme) { openColumn(card, document) }
                    } else if let id = document.columnID, let column = document.columnTitle {
                        ReaderColumnBanner(title: column, isPaid: false, theme: theme) { open(.column(id: id)) }
                    }
                    // `revision` re-renders the body when a refresh / unlock brings new blocks for the same document.
                    ReaderBodyView(
                        documentID: key,
                        blocks: document.blocks,
                        revision: model.contentRevision,
                        layoutItems: document.layoutItems
                    ) { image in
                        let images = document.images
                        viewer = ReaderViewerSelection(images: images, index: images.firstIndex { $0.url == image.url } ?? 0)
                    }
                    .equatable()
                    .environment(\.readerRunRegistry, position.registry)
                    .environment(\.readerContentRef, document.ref)
                    if let paywall = document.paywall, paywall.isLocked {
                        ReaderPaywallCard(paywall: paywall, hasPreview: !document.blocks.isEmpty, theme: theme) {
                            // The column page carries Zhihu's own 订阅 / 购买 checkout.
                            if let url = paywall.card?.columnURL ?? document.shareURL { payLink = ReaderWebLink(url: url) }
                        } onOpenApp: {
                            openInZhihuApp(document)
                        }
                    }
                    if let card = document.paywall?.card, card.columnTitle != nil {
                        ReaderColumnCard(card: card, theme: theme) {
                            openColumn(card, document)
                        } onSubscribe: {
                            subscribe(card, document)
                        } onOpenRecent: { url in
                            _ = handle(url)
                        }
                        .padding(.top, document.isLocked ? 0 : 20)
                        .padding(.bottom, 4)
                    }
                    Spacer(minLength: 0)
                    ReaderEndSection(
                        document: document,
                        theme: theme,
                        scroll: scroll,
                        author: authorState(document),
                        actions: barActions(document),
                        topComments: model.topCommentsState,
                        commentsActive: commentsActive
                    )
                }
                .centeredColumn(maxWidth: readingMaxWidth)

                if document.supportsActions,
                   document.ref.kind == .answer,
                   model.nextState != .unknown,
                   model.nextState != .none {
                    ReaderNextAnswerSection(
                        next: model.nextState,
                        answerTotal: model.answerTotal,
                        typo: typo,
                        isLoadingNext: model.isLoadingNext,
                        maxWidth: readingMaxWidth,
                        onNext: { Task { await model.nextAnswer(zhihu) } }
                    )
                    .padding(.top, 10)
                } else {
                    Color.clear.frame(height: document.supportsActions ? 56 : 48)
                }
            }
            .coordinateSpace(.named(ReaderCoordinateSpace.content))
        }
        .contentMargins(.top, ReaderBarMetrics.topBarHeight, for: .scrollContent)
        .id("\(document.ref.kind.rawValue)-\(document.ref.id)")
        .transition(.opacity)
        .scrollIndicators(.hidden)
        // Pull down for the latest text, counts and follow state; the article stays on screen meanwhile.
        .refreshable { await model.reload(zhihu) }
        .ignoresSafeArea(edges: .bottom)
        .opacity(model.isLoadingNext ? 0.45 : 1)
        .animation(Motion.anim(Motion.quickFade, reduceMotion: reduceMotion), value: model.isLoadingNext)
        .onScrollGeometryChange(for: ReaderScrollMetrics.self) { geometry in
            let insets = geometry.contentInsets
            return ReaderScrollMetrics(
                offset: geometry.contentOffset.y + insets.top,
                maxOffset: Swift.max(1, geometry.contentSize.height - geometry.containerSize.height + insets.top),
                visibleBottom: geometry.contentOffset.y + geometry.containerSize.height,
                contentBottom: geometry.contentSize.height + insets.bottom,
                viewportHeight: geometry.containerSize.height - insets.top
            )
        } action: { old, new in
            scroll.update(from: old, to: new)
        }
        .onScrollPhaseChange { _, phase in
            if phase == .idle { position.scrollEnded(key: key) }
        }
        .onScrollTargetVisibilityChange(idType: Int.self, threshold: 0.01) { ids in
            position.visibleChanged(ids, key: key)
        }
        .onDisappear {
            position.scrollEnded(key: key)
            model.cancelPending()
        }
        .task(id: key) {
            await position.restore(key: key, blocks: document.blocks, layoutItems: document.layoutItems) { target in
                proxy.scrollTo(target, anchor: .top)
            }
        }
        }
    }

    private func portraitCommentsDrawer(ref: ContentRef) -> some View {
        let backdropOpacity = Double(max(0, 0.22 * (1 - drawerDragOffset / LayoutMetrics.commentsPaneWidth)))
        return ZStack(alignment: .trailing) {
            Color.black.opacity(backdropOpacity)
                .ignoresSafeArea()
                .onTapGesture {
                    withAnimation(Motion.springOrFade(Motion.smooth, reduceMotion: reduceMotion)) {
                        showPortraitComments = false
                    }
                }
            CommentsView(
                ref: ref,
                totalCount: model.document?.commentCount,
                isEmbedded: true,
                onPosted: { model.commentPosted(showToast: false) },
                onOpenRoute: { route in
                    withAnimation(Motion.springOrFade(Motion.smooth, reduceMotion: reduceMotion)) {
                        showPortraitComments = false
                    }
                    open(route)
                },
                onClose: {
                    withAnimation(Motion.springOrFade(Motion.smooth, reduceMotion: reduceMotion)) {
                        showPortraitComments = false
                    }
                },
                onEmbeddedDragOffset: { offset, animated in
                    if animated {
                        withAnimation(Motion.anim(Motion.interactive, reduceMotion: reduceMotion)) {
                            drawerDragOffset = offset
                        }
                    } else {
                        drawerDragOffset = offset
                    }
                }
            )
            .id(ref)
            .environment(\.commentLikes, commentLikes)
            .frame(width: LayoutMetrics.commentsPaneWidth)
            .background(Palette.background)
            .overlay(alignment: .leading) {
                Rectangle().fill(Palette.hairline).frame(width: 0.5)
            }
            .shadow(color: .black.opacity(0.18), radius: 20, x: -6)
            .offset(x: drawerDragOffset)
            .onAppear { drawerDragOffset = 0 }
            .transition(reduceMotion ? .opacity : .move(edge: .trailing))
        }
    }

    @ViewBuilder
    private func toastView(_ theme: ReaderTheme) -> some View {
        if let message = model.toast {
            Text(message)
                .font(.system(size: 13))
                // Inverted reader colours so the toast stands out on every reader theme.
                .foregroundStyle(theme.background)
                .padding(.horizontal, 14).padding(.vertical, 9)
                .background(theme.text.opacity(0.92), in: Capsule())
                .padding(.bottom, 112)
                .transition(.opacity.combined(with: .move(edge: .bottom)))
                .accessibilityAddTraits(.isStaticText)
        }
    }

    // MARK: Copy & long image

    private var canExport: Bool {
        guard let document = model.document else { return false }
        return !document.isLocked && !document.blocks.isEmpty
    }

    private func copyText() {
        guard canExport, let document = model.document else { return }
        UIPasteboard.general.string = ReaderExport.plainText(document: document)
        Haptics.success()
        model.toast = "已复制全文（\(ReaderExport.characterCount(document.blocks)) 字）"
    }

    private func copyMarkdown() {
        guard canExport, let document = model.document else { return }
        UIPasteboard.general.string = ReaderExport.markdown(document: document)
        Haptics.success()
        model.toast = "已复制 Markdown"
    }

    private func exportLongImage() {
        guard canExport, exportTask == nil, let document = model.document else { return }
        let settings = settings
        exportTask = Task {
            // Give the HUD a frame to appear before the main thread gets busy.
            try? await Task.sleep(for: .milliseconds(80))
            let pages = await ReaderLongImage.generatePages(document: document, settings: settings)
            if !Task.isCancelled {
                if pages.isEmpty {
                    model.toast = "生成长图失败"
                } else {
                    exportResult = ReaderExportResult(images: pages.map(\.thumbnail), title: document.title, files: pages.map(\.file))
                }
            }
            exportTask = nil
        }
    }

    // MARK: Links

    /// In-text links go onto the tab's navigation path (so they are restored with it); a bare
    /// `NavigationStack` (previews) falls back to a local push.
    private func open(_ route: Route) {
        if let pushRoute { pushRoute(route) } else { linkedRoute = route }
    }

    /// Web pages open in the reader's own sheet, or in Safari when 设置 › 链接打开方式 says so.
    private func openWeb(_ url: URL) {
        if AppSettings.shared.linkOpenMode == .safari {
            LinkOpener.open(url, mode: .safari)
        } else {
            webLink = ReaderWebLink(url: url)
        }
    }

    /// Only web links are opened: Zhihu pages as in-app routes, the rest in the web sheet / Safari.
    /// Other schemes (`tel:`, `sms:`, other apps' schemes) in someone's answer are not followed.
    private func handle(_ url: URL) -> OpenURLAction.Result {
        guard LinkOpener.isWebURL(url) else { return .discarded }
        if let route = ReaderLinkRouter.route(for: url) {
            open(route)
            return .handled
        }
        openWeb(url)
        return .handled
    }
}

struct ReaderViewerSelection: Identifiable {
    let id = UUID()
    var images: [ReaderImage]
    var index: Int
}

/// The reader's reading position: the index of the first visible block, saved per document and
/// scrolled back to when the document is opened again. Block indexes survive font-size changes.
/// Consecutive text blocks share one text view (a "run"), so inside a run the first visible paragraph
/// is worked out from the text view's layout; the scroll-target ids are the run's first block index.
@MainActor
final class ReaderPositionMemory {
    let registry = ReaderRunRegistry()
    private var visible: [Int] = []
    /// The document `visible` belongs to: ids reported for the previous answer never count for the next.
    private var visibleKey: String?
    private var restoring = false
    /// Last save while scrolling (saves are throttled; the end of a scroll always saves).
    private var lastScrollSave: ContinuousClock.Instant?
    private static let scrollSaveInterval: Duration = .milliseconds(200)
    /// Nothing is saved for a document before its restore attempt is over, so the transient
    /// "top of the document" the scroll view reports while it lays out cannot overwrite the anchor.
    private var readyKey: String?

    static func anchorKey(_ documentKey: String) -> String { "doc.\(documentKey)" }

    func visibleChanged(_ ids: [Int], key: String) {
        visible = ids
        visibleKey = key
    }

    /// Called on every scroll frame: saves at most every `scrollSaveInterval`.
    func scrolled(key: String) {
        let now = ContinuousClock.now
        if let last = lastScrollSave, now - last < Self.scrollSaveInterval { return }
        lastScrollSave = now
        save(key: key)
    }

    /// The scroll came to rest: always save the final position.
    func scrollEnded(key: String) {
        lastScrollSave = nil
        save(key: key)
    }

    private func save(key: String) {
        guard !restoring, readyKey == key, visibleKey == key, let first = firstVisibleBlock() else { return }
        // Block 0 is right under the title: that is the top of the document.
        StateRestoration.shared.setAnchor(first == 0 ? nil : String(first), for: Self.anchorKey(key))
    }

    private func firstVisibleBlock() -> Int? {
        guard let item = visible.min() else { return nil }
        if registry.isRun(startingAt: item) { return registry.firstVisibleBlock(inRunStarting: item) }
        return item
    }

    func restore(key: String, blocks: [ReaderBlock], layoutItems: [ReaderLayoutItem]? = nil, scrollTo: @escaping (Int) -> Void) async {
        // A new document (next answer): nothing is saved for it until its own restore is over.
        if readyKey != key {
            readyKey = nil
            lastScrollSave = nil
            if visibleKey != key { visible = [] }
        }
        defer { readyKey = key }
        // Saved anchors from older builds may be out of range: ignore those.
        let items = layoutItems ?? ReaderLayoutItem.items(for: blocks)
        guard let saved = StateRestoration.shared.restorableAnchor(for: Self.anchorKey(key)),
              let target = Int(saved), target > 0, target < blocks.count,
              let item = ReaderLayoutItem.start(containing: target, in: items) else { return }
        restoring = true
        defer { restoring = false }
        // Lazy rows below the fold have estimated heights (images, …); nudge a few times until the
        // target really is the first visible block.
        try? await Task.sleep(for: .milliseconds(120))
        for _ in 0..<5 {
            scrollTo(item)
            try? await Task.sleep(for: .milliseconds(250))
            if item != target {
                // Inside a run: bring the paragraph itself to the top.
                registry.scroll(toBlock: target, inRunStarting: item)
                try? await Task.sleep(for: .milliseconds(150))
            }
            if let first = firstVisibleBlock(), abs(first - target) <= 1 { break }
            if Task.isCancelled { return }
        }
    }
}

/// Stable reference wrapper for `OpenURLAction` so equatable views (like `ReaderBodyView`) aren't invalidated on parent renders.
@MainActor
final class ReaderOpenURLBox {
    private var handler: (URL) -> OpenURLAction.Result = { _ in .discarded }
    lazy var action = OpenURLAction { [weak self] url in
        self?.handler(url) ?? .discarded
    }

    func set(_ handler: @escaping (URL) -> OpenURLAction.Result) {
        self.handler = handler
    }
}
