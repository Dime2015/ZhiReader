import AVKit
import SwiftUI

struct PinView: View {
    var pinID: String
    @Environment(\.zhihu) private var zhihu

    var body: some View {
        PinContent(pinID: pinID, zhihu: zhihu)
            .id(pinID)
    }
}

private struct PinViewerStart: Identifiable {
    let id: Int
}

/// Faint impressionist "a thought is forming" painting behind the top of every 想法 page,
/// so the page reads as a pin at a glance. Pinned to the screen: the content scrolls over it.
private struct PinWatermark: View {
    var body: some View {
        if UIImage(named: "PinWatermark") != nil {
            // A template mask (see tools/make_watermark.swift), tinted so it works in light and dark.
            Image("PinWatermark")
                .renderingMode(.template)
                .resizable()
                .scaledToFit()
                .frame(width: 300)
                .foregroundStyle(Color(light: 0x3E5878, dark: 0x9DB3D1))
                .opacity(0.3)
                .offset(x: 56, y: -24)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}

private struct PinContent: View {
    let pinID: String
    let zhihu: any ZhihuService
    @Environment(AppSettings.self) private var settings
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.layoutMetrics) private var layoutMetrics
    @Environment(\.pushRoute) private var pushRoute

    @State private var pin: PinDetail?
    @State private var loadError: Error?
    @State private var comments: PagedLoader<Comment>
    @State private var isFollowing = false
    @State private var followBusy = false
    @State private var isVoted = false
    @State private var voteBusy = false
    @State private var voteDelta = 0
    @State private var viewer: PinViewerStart?

    private var shareURL: URL { URL(string: "https://www.zhihu.com/pin/\(pinID)")! }
    private var ref: ContentRef { ContentRef(kind: .pin, id: pinID) }

    init(pinID: String, zhihu: any ZhihuService) {
        self.pinID = pinID
        self.zhihu = zhihu
        _comments = State(initialValue: PagedLoader { next in
            try await zhihu.comments(for: ContentRef(kind: .pin, id: pinID), sort: .score, next: next)
        })
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                Group {
                    if let pin {
                        VStack(alignment: .leading, spacing: 10) {
                            authorRow(pin)
                            if !pin.text.isEmpty {
                                // Same font, size and line height as the answer reader (外观与排版 → 阅读器).
                                let typo = ReaderTypography(settings)
                                SelectableRichTextView(
                                    text: pin.text,
                                    links: pin.links,
                                    font: FontManager.shared.uiFont(typo.family, size: typo.size),
                                    textColor: UIColor(Palette.body),
                                    accentColor: UIColor(Palette.blue),
                                    lineSpacing: typo.leading(for: typo.size),
                                    paragraphSpacing: max(8, round(typo.size * 0.65)),
                                    singleBreakParagraphSpacing: max(5, round(typo.size * 0.45)),
                                    lineLimit: 0,
                                    rendersEmojis: true,
                                    onOpenURL: { _ = open($0) }
                                )
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            ForEach(pin.videos, id: \.self) { PinVideoView(video: $0) }
                            if !pin.imageURLs.isEmpty { imageGrid(pin.imageURLs) }
                            ForEach(Array(pin.linkCards.enumerated()), id: \.offset) { _, card in
                                pinLinkCard(card)
                            }
                            if let origin = pin.originPin {
                                originPinCard(origin)
                            }
                            if pin.isDeleted || !pin.hasRenderableBody || pin.hasUnsupportedContent {
                                fallbackPromptCard(pin)
                            }
                            QuestionTopicChips(topics: pin.topics)
                            actionRow(pin, proxy: proxy)
                        }
                        .padding(.horizontal, Metrics.gutter)
                        .padding(.top, 12)

                        Text("评论")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Palette.ink)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, Metrics.gutter)
                            .padding(.top, 14)
                            .padding(.bottom, 2)
                            .id("pin-comments")
                        CommentListSection(loader: comments)
                    } else if let loadError {
                        StateMessage(error: loadError) {
                            Task { await loadPin() }
                        }
                        .frame(height: 420)
                    } else {
                        ProgressView().frame(maxWidth: .infinity).frame(height: 300)
                    }
                }
                .centeredColumn(maxWidth: layoutMetrics.readingMaxWidth(stage: .browseAndRead, preference: settings.padReadingWidth))
            }
        }
        .background(alignment: .topTrailing) { PinWatermark() }
        .background(Palette.background)
        .refreshable {
            async let p: Void = loadPin()
            async let c: Void = comments.refresh()
            _ = await (p, c)
        }
        .task {
            async let p: Void = loadPin()
            async let c: Void = comments.loadFirst()
            _ = await (p, c)
        }
        .environment(\.openURL, OpenURLAction { open($0) })
        .navigationTitle("想法")
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(for: Comment.self) { CommentRepliesView(root: $0).fullScreenSwipeBack() }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button {
                        ZhihuAppOpener.open(ref: ref, fallbackURL: shareURL)
                    } label: { Label("在知乎 App 中打开", systemImage: "arrow.up.right.square") }
                    ShareLink(item: shareURL) { Label("分享", systemImage: "square.and.arrow.up") }
                    Button { LinkCopy.copy(shareURL) } label: { Label("复制链接", systemImage: "link") }
                } label: { Image(systemName: "ellipsis") }
                .accessibilityLabel("更多")
            }
        }
        .fullScreenCover(item: $viewer) { start in
            PinImageViewer(urls: pin?.imageURLs ?? [], index: start.id)
        }
    }

    // MARK: Pieces

    private func open(_ url: URL) -> OpenURLAction.Result {
        guard LinkOpener.isWebURL(url) else { return .discarded }
        if let route = ReaderLinkRouter.route(for: url), let pushRoute {
            pushRoute(route)
        } else if ZhihuAppOpener.appURL(forWebURL: url) != nil {
            ZhihuAppOpener.open(url: url)
        } else {
            LinkOpener.open(url, mode: AppSettings.shared.linkOpenMode)
        }
        return .handled
    }

    private func pinLinkCard(_ card: PinLinkCard) -> some View {
        ReaderLinkCardView(
            title: card.title,
            url: card.url,
            initialImageURL: card.imageURL,
            theme: colorScheme == .dark ? .black : .white
        ) {
            _ = open(card.url)
        }
    }

    private func originPinCard(_ origin: OriginPin) -> some View {
        let typo = ReaderTypography(settings)
        return VStack(alignment: .leading, spacing: 8) {
            if origin.isDeleted {
                Text("原想法已删除")
                    .font(Typo.sans(13))
                    .foregroundStyle(Palette.secondary)
            } else {
                let header = HStack(spacing: 6) {
                    Text("转发自 @\(origin.author.name)")
                        .font(Typo.sans(12.5, weight: .semibold))
                        .foregroundStyle(Palette.ink)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    if !origin.id.isEmpty {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(Palette.tertiary)
                    }
                }
                .contentShape(Rectangle())

                if !origin.id.isEmpty {
                    NavigationLink(value: Route.pin(id: origin.id)) { header }
                        .buttonStyle(.plain)
                } else {
                    header
                }

                if !origin.text.isEmpty {
                    SelectableRichTextView(
                        text: origin.text,
                        links: origin.links,
                        font: FontManager.shared.uiFont(typo.family, size: max(13, typo.size - 1)),
                        textColor: UIColor(Palette.body),
                        accentColor: UIColor(Palette.blue),
                        lineSpacing: typo.leading(for: max(13, typo.size - 1)),
                        paragraphSpacing: max(6, round(typo.size * 0.5)),
                        singleBreakParagraphSpacing: max(4, round(typo.size * 0.35)),
                        lineLimit: 0,
                        rendersEmojis: true,
                        onOpenURL: { _ = open($0) }
                    )
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                ForEach(origin.videos, id: \.self) { PinVideoView(video: $0) }
                if !origin.imageURLs.isEmpty { imageGrid(origin.imageURLs) }
                ForEach(Array(origin.linkCards.enumerated()), id: \.offset) { _, card in
                    pinLinkCard(card)
                }
                if origin.hasUnsupportedContent {
                    Text("原想法包含知读暂未完整展示的卡片内容")
                        .font(Typo.meta)
                        .foregroundStyle(Palette.secondary)
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.groupedBackground, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Palette.hairline, lineWidth: 0.5))
    }

    private func fallbackPromptCard(_ pin: PinDetail) -> some View {
        let message: String = {
            if pin.isDeleted { return "这条想法可能已被删除或暂不可见。" }
            if pin.hasUnsupportedContent { return "包含知读暂未完全支持的卡片内容，可在知乎 App 中查看完整版。" }
            return "未解析出这条想法的正文内容，可在知乎 App 中查看。"
        }()
        return VStack(alignment: .leading, spacing: 10) {
            Text(message)
                .font(Typo.sans(13.5))
                .foregroundStyle(Palette.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button {
                ZhihuAppOpener.open(ref: ref, fallbackURL: shareURL)
            } label: {
                Label("在知乎 App 中打开", systemImage: "arrow.up.right.square")
                    .font(Typo.sans(13, weight: .semibold))
                    .foregroundStyle(Palette.blueText)
                    .padding(.horizontal, 14)
                    .frame(height: 32)
                    .background(Palette.blueTint, in: Capsule())
            }
            .buttonStyle(.plain)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.groupedBackground, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Palette.hairline, lineWidth: 0.5))
    }

    private func authorRow(_ pin: PinDetail) -> some View {
        HStack(spacing: 9) {
            NavigationLink(value: Route.person(urlToken: pin.author.urlToken)) {
                HStack(spacing: 9) {
                    AvatarView(author: pin.author, size: 32)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(pin.author.name)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Palette.ink)
                        Text(subtitle(pin))
                            .font(Typo.meta)
                            .foregroundStyle(Palette.secondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(pin.author.urlToken.isEmpty)
            if !pin.author.urlToken.isEmpty, !isOwnPin(pin) {
                Button { Task { await toggleFollow(pin) } } label: {
                    Text(isFollowing ? "已关注" : "关注")
                        .font(.system(size: 12))
                        .foregroundStyle(isFollowing ? Palette.secondary : Palette.ink)
                        .padding(.horizontal, 12)
                        .frame(height: 28)
                        .overlay(Capsule().stroke(isFollowing ? Palette.outline : Palette.ink, lineWidth: 1))
                }
                .buttonStyle(.plain)
                .disabled(followBusy)
            }
        }
    }

    private func isOwnPin(_ pin: PinDetail) -> Bool {
        if pin.isOwn { return true }
        guard let mine = ZhihuSession.shared.me?.urlToken, !mine.isEmpty else { return false }
        return mine == pin.author.urlToken
    }

    private func subtitle(_ pin: PinDetail) -> String {
        var parts: [String] = []
        if !pin.author.headline.isEmpty { parts.append(pin.author.headline) }
        if let date = pin.createdAt { parts.append(date.relativeZh) }
        return parts.joined(separator: " · ")
    }

    @ViewBuilder
    private func imageGrid(_ urls: [URL]) -> some View {
        if urls.count == 1 {
            Button { viewer = PinViewerStart(id: 0) } label: {
                // The picture's own shape: no coloured bands beside a narrow (or above a wide) image.
                AspectZhihuImage(url: urls[0], maxPixel: 1200, aspectRange: 0.75...2.4)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("查看图片")
        } else {
            let columnCount = urls.count <= 4 ? 2 : 3
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: columnCount), spacing: 4) {
                ForEach(Array(urls.enumerated()), id: \.offset) { offset, url in
                    Button { viewer = PinViewerStart(id: offset) } label: {
                        Color.clear
                            .aspectRatio(1, contentMode: .fit)
                            .overlay { ZhihuImage(url: url, maxPixel: 600) }
                            .background(Palette.chip)
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("查看第 \(offset + 1) 张图片")
                }
            }
        }
    }

    private func actionRow(_ pin: PinDetail, proxy: ScrollViewProxy) -> some View {
        HStack(spacing: 2) {
            actionButton(glyph: .up, filled: isVoted,
                         title: "赞同 \(max(0, pin.likeCount + voteDelta).compact)",
                         tint: isVoted ? Palette.blue : Palette.ink) {
                Task { await toggleVote() }
            }
            actionButton(glyph: .comment, title: "评论 \(pin.commentCount.compact)", tint: Palette.ink) {
                withAnimation { proxy.scrollTo("pin-comments", anchor: .top) }
            }
            Spacer()
            ShareLink(item: shareURL) {
                HStack(spacing: 5) {
                    Image(systemName: "square.and.arrow.up").font(.system(size: 14))
                    Text("分享").font(.system(size: 12))
                }
                .foregroundStyle(Palette.ink)
                .padding(.horizontal, 8)
                .frame(height: 40)
            }
        }
        .padding(.horizontal, 8)
        .overlay(alignment: .top) { Rectangle().fill(Palette.hairline).frame(height: 0.5) }
        .overlay(alignment: .bottom) { Rectangle().fill(Palette.hairline).frame(height: 0.5) }
    }

    private func actionButton(glyph: ActionGlyphKind, filled: Bool = false, title: String, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                ActionGlyph(kind: glyph, filled: filled, size: 16, lineWidth: 1.3)
                Text(title).font(.system(size: 12))
            }
            .foregroundStyle(tint)
            .padding(.horizontal, 8)
            .frame(height: 40)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: Actions

    private func loadPin() async {
        do {
            let firstLoad = pin == nil
            let loaded = try await zhihu.pin(id: pinID)
            pin = loaded
            loadError = nil
            // Start from what the server says about the current user (unless a tap is in flight).
            if !voteBusy { isVoted = loaded.isVoted; voteDelta = 0 }
            if !followBusy { isFollowing = loaded.isFollowingAuthor }
            if firstLoad { Task { await zhihu.addReadHistory(ContentRef(kind: .pin, id: pinID)) } }
            if firstLoad, let loaded = pin { LocalHistoryStore.shared.recordPin(loaded) }
        } catch is CancellationError {
        } catch {
            if pin == nil { loadError = error }
        }
    }

    private func toggleFollow(_ pin: PinDetail) async {
        guard !followBusy else { return }
        let target = !isFollowing
        followBusy = true
        isFollowing = target
        Haptics.toggle()
        defer { followBusy = false }
        do {
            try await zhihu.followPerson(urlToken: pin.author.urlToken, follow: target)
        } catch {
            isFollowing = !target
            ToastCenter.shared.show(error.userMessage, style: .error)
        }
    }

    private func toggleVote() async {
        guard !voteBusy else { return }
        voteBusy = true
        Haptics.toggle()
        defer { voteBusy = false }
        let target = !isVoted
        isVoted = target
        voteDelta += target ? 1 : -1
        do {
            try await zhihu.vote(ref, up: target)
        } catch {
            isVoted = !target
            voteDelta += target ? -1 : 1
            ToastCenter.shared.show(error.userMessage, style: .error)
        }
    }
}

/// A video 想法: poster with a play button; plays in place with the system controls (full screen included).
private struct PinVideoView: View {
    var video: PinVideo
    @Environment(\.scenePhase) private var scenePhase
    @State private var player: AVPlayer?

    /// Portrait clips stay at a readable height instead of filling the whole screen.
    private var ratio: CGFloat {
        guard let w = video.width, let h = video.height, w > 0, h > 0 else { return 16.0 / 9.0 }
        return max(CGFloat(w / h), 3.0 / 4.0)
    }

    var body: some View {
        ZStack {
            Color.black
            if let player {
                VideoPlayer(player: player)
            } else {
                if let poster = video.poster { ZhihuImage(url: poster, contentMode: .fit, maxPixel: 1200) }
                Button {
                    guard scenePhase == .active else { return }
                    let player = AVPlayer(url: video.url)
                    player.preventsDisplaySleepDuringVideoPlayback = false
                    self.player = player
                    ReaderVideoCoordinator.shared.willPlay(player)
                    player.play()
                } label: {
                    Image(systemName: "play.fill")
                        .font(.system(size: 22))
                        .foregroundStyle(.white)
                        .frame(width: 56, height: 56)
                        .background(.black.opacity(0.5), in: Circle())
                }
                .accessibilityLabel("播放视频")
                if let seconds = video.duration, seconds > 0 {
                    Text(String(format: "%d:%02d", seconds / 60, seconds % 60))
                        .font(.system(size: 11, weight: .medium).monospacedDigit())
                        .foregroundStyle(.white)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(.black.opacity(0.5), in: Capsule())
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                        .padding(8)
                }
            }
        }
        .aspectRatio(ratio, contentMode: .fit)
        .frame(maxWidth: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .onChange(of: scenePhase) { _, phase in
            guard phase != .active, let player else { return }
            player.preventsDisplaySleepDuringVideoPlayback = false
            player.pause()
            ReaderVideoCoordinator.shared.pauseForBackground()
        }
        .onReceive(NotificationCenter.default.publisher(for: AVPlayerItem.didPlayToEndTimeNotification)) { note in
            if let player, (note.object as? AVPlayerItem) === player.currentItem {
                ReaderVideoCoordinator.shared.didEndPlayback(player)
            }
        }
        .onDisappear {
            if let player {
                player.preventsDisplaySleepDuringVideoPlayback = false
                player.pause()
                player.replaceCurrentItem(with: nil)
                ReaderVideoCoordinator.shared.didStop(player)
                self.player = nil
            }
        }
    }
}
