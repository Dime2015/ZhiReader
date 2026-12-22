import SwiftUI

// Shared building blocks. Screens compose these instead of re-styling rows.

/// Card typography for the author row and footer. Name / headline follow the mockups; the
/// footer tracks the user's list body size so it stays proportional to the excerpt.
enum CardStyle {
    static var name: Font { Typo.sans(13.5, weight: .semibold) }
    static var headline: Font { Typo.sans(12.5) }
    static var footer: Font { Typo.sans(max(10, AppSettings.shared.listBodySize - 1)) }
    static var footerBold: Font { Typo.sans(max(10, AppSettings.shared.listBodySize - 1), weight: .semibold) }
}

/// "▲ 2.3k" in a light-blue capsule.
struct VoteCapsule: View {
    var count: Int

    var body: some View {
        HStack(spacing: 4) {
            ActionGlyph(kind: .up, filled: true, size: 10, lineWidth: 1)
            Text(count.short)
        }
        .font(CardStyle.footerBold)
        .foregroundStyle(Palette.blueText)
        .padding(.horizontal, 8)
        .frame(height: 20)
        .background(Palette.blueTint, in: Capsule())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(count) 赞同")
    }
}

/// Comment bubble + count.
struct CommentCount: View {
    var count: Int

    var body: some View {
        HStack(spacing: 4) {
            ActionGlyph(kind: .comment, size: 13, lineWidth: 1.1)
            Text(count.short)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(count) 条评论")
    }
}

/// Top row of a card: 24pt avatar, semibold name, one-line headline.
/// Avatar + name inside a card: tapping it opens that person's profile instead of the card's content.
struct ProfileLink<Label: View>: View {
    var author: Author
    /// Extra tappable height above / below the label; layout is unchanged.
    var hitOutsetTop: CGFloat = 0
    var hitOutsetBottom: CGFloat = 0
    @ViewBuilder var label: Label
    @Environment(\.pushRoute) private var pushRoute

    var body: some View {
        if author.urlToken.isEmpty || pushRoute == nil {
            label
        } else {
            Button {
                pushRoute?(.person(urlToken: author.urlToken))
            } label: {
                label
                    .padding(.top, hitOutsetTop).padding(.bottom, hitOutsetBottom)
                    .contentShape(Rectangle())
                    .padding(.top, -hitOutsetTop).padding(.bottom, -hitOutsetBottom)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(author.name) 的主页")
        }
    }
}


struct CardAuthorRow: View {
    var author: Author

    var body: some View {
        HStack(spacing: 7) {
            // Taller target that grows into the card's top padding only, never down into the title
            // (which opens the content).
            ProfileLink(author: author, hitOutsetTop: 13, hitOutsetBottom: 3) {
                HStack(spacing: 7) {
                    AvatarView(author: author, size: 24)
                    Text(author.name)
                        .font(CardStyle.name)
                        .foregroundStyle(Palette.ink)
                        .lineLimit(1)
                }
            }
            .layoutPriority(1)
            if !author.headline.isEmpty {
                Text(author.headline)
                    .font(CardStyle.headline)
                    .foregroundStyle(Palette.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
    }
}

/// Content card used by every feed-like list: author row, title + excerpt (+ thumbnail), footer.
/// With `item.actionText` set (the 关注 feed) the top row shows the actor and what they did instead.
/// Which text of a `FeedRow` a highlight closure is styling.
enum FeedRowTextRole {
    /// The bold title (`Typo.rowTitle`).
    case title
    /// A titleless pin's text (`Typo.title(-1, weight: .regular)`).
    case pinText
    /// The excerpt under the title (`Typo.rowExcerpt`, secondary colour).
    case excerpt
}

struct FeedRow: View {
    var item: FeedItem
    var showsExcerpt = true
    /// Hide the author row, e.g. on a person's own profile where every item is theirs.
    var showsAuthor = true
    /// Optional decoration (search keywords in bold) applied to title and excerpt; told which one it styles.
    var highlight: ((String, FeedRowTextRole) -> AttributedString)?
    @Environment(AppSettings.self) private var settings
    @Environment(\.feedBlocker) private var blocker
    @Environment(\.pushRoute) private var pushRoute

    /// The question an answer card belongs to (opened from the long-press menu, not by tapping the title).
    private var questionRoute: Route? {
        guard item.ref.kind == .answer, let id = item.questionID, !id.isEmpty else { return nil }
        return .question(id: id)
    }

    private var isFollowingRow: Bool { item.actionText != nil && item.actor != nil }

    /// Pins have no real title: the mapper synthesises one from the text, so show the text itself.
    private var isTitlelessPin: Bool {
        guard item.ref.kind == .pin else { return item.title.isEmpty }
        return item.excerpt.isEmpty || item.excerpt.hasPrefix(item.title) || item.title.hasSuffix("的想法")
    }

    private var pinText: String { item.excerpt.isEmpty ? item.title : item.excerpt }

    private func decorated(_ text: String, _ role: FeedRowTextRole) -> AttributedString {
        highlight?(text, role) ?? AttributedString(text)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            topRow
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    content
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if settings.showThumbnails, let url = item.thumbnailURL {
                    ThumbView(url: url, size: Metrics.thumb)
                        .overlay {
                            if item.isVideo == true {
                                Image(systemName: "play.circle.fill")
                                    .font(.system(size: 22))
                                    .symbolRenderingMode(.palette)
                                    .foregroundStyle(.white, .black.opacity(0.45))
                                    .accessibilityHidden(true)
                            }
                        }
                        .padding(.top, 2)
                }
            }
            footer
        }
        .padding(.top, 13)
        .padding(.bottom, 12)
        .contentShape(Rectangle())
        .contextMenu { shareMenuItems }
        .accessibilityAction(named: "查看问题") {
            if let questionRoute { pushRoute?(questionRoute) }
        }
    }

    /// Long-press actions, available wherever the row appears (Home also keeps its "…" menu).
    @ViewBuilder
    private var shareMenuItems: some View {
        if let questionRoute, let pushRoute {
            Button { pushRoute(questionRoute) } label: {
                Label("查看问题", systemImage: "questionmark.bubble")
            }
        }
        if let url = item.libraryWebURL {
            ShareLink(item: url, subject: Text(item.title)) {
                Label("分享", systemImage: "square.and.arrow.up")
            }
            Button { LinkCopy.copy(url) } label: {
                Label("复制链接", systemImage: "link")
            }
        }
    }

    @ViewBuilder
    private var topRow: some View {
        if isFollowingRow, let action = item.actionText, let actor = item.actor {
            HStack(spacing: 7) {
                ProfileLink(author: actor, hitOutsetTop: 13, hitOutsetBottom: 3) {
                    HStack(spacing: 7) {
                        AvatarView(author: actor, size: 24)
                        Text(actor.name)
                            .font(CardStyle.name)
                            .foregroundStyle(Palette.ink)
                            .lineLimit(1)
                    }
                }
                .layoutPriority(1)
                Text(action)
                    .font(CardStyle.headline)
                    .foregroundStyle(Palette.secondary)
                    .lineLimit(1)
                    .layoutPriority(1)
                if let date = item.date {
                    Text("·").foregroundStyle(Palette.secondary)
                    Text(date.relativeZh)
                        .font(CardStyle.headline)
                        .foregroundStyle(Palette.secondary)
                        .lineLimit(1)
                        .fixedSize()
                }
                Spacer(minLength: 0)
            }
        } else if showsAuthor, let author = item.author {
            CardAuthorRow(author: author)
        }
    }

    @ViewBuilder
    private var content: some View {
        if isTitlelessPin {
            let text = pinText
            if !text.isEmpty {
                Text(decorated(text, .pinText))
                    .font(Typo.title(-1, weight: .regular))
                    .foregroundStyle(Palette.ink)
                    .lineLimit(3)
                    .lineSpacing(3)
                    .multilineTextAlignment(.leading)
            }
        } else {
            // One primary action per card: title, excerpt and blank space all open the content itself.
            // The question of an answer is reached from the long-press menu or the answer page's header.
            Text(decorated(item.title, .title))
                .font(Typo.rowTitle)
                .foregroundStyle(Palette.ink)
                .lineSpacing(2)
                .multilineTextAlignment(.leading)
            if showsExcerpt && !item.excerpt.isEmpty {
                Text(decorated(item.excerpt, .excerpt))
                    .font(Typo.rowExcerpt)
                    .foregroundStyle(Palette.secondary)
                    .lineLimit(2)
                    .lineSpacing(2)
                    .multilineTextAlignment(.leading)
            }
        }
    }

    /// Following feed: show who wrote the content when it isn't the actor themselves.
    private var showsContentAuthor: Bool {
        guard isFollowingRow, let author = item.author, let actor = item.actor else { return false }
        if !author.urlToken.isEmpty, !actor.urlToken.isEmpty { return author.urlToken != actor.urlToken }
        return author.name != actor.name
    }

    /// One line, always. Counts and the date never truncate: when space runs out the reading time
    /// goes first, then the content author's name shortens with "…".
    private var footer: some View {
        HStack(spacing: 10) {
            ViewThatFits(in: .horizontal) {
                footerStats(showsMinutes: true, nameFixed: true)
                footerStats(showsMinutes: false, nameFixed: true)
                footerStats(showsMinutes: false, nameFixed: false)
            }
            if let date = item.contentDate {
                Text(date.relativeZh).lineLimit(1).fixedSize()
            }
            if let blocker { moreMenu(blocker) }
        }
        .font(CardStyle.footer)
        .foregroundStyle(Palette.secondary)
        .frame(minHeight: 20)
    }

    private func footerStats(showsMinutes: Bool, nameFixed: Bool) -> some View {
        HStack(spacing: 10) {
            if showsContentAuthor, let author = item.author {
                Text(author.name)
                    .foregroundStyle(Palette.ink)
                    .lineLimit(1)
                    .fixedSize(horizontal: nameFixed, vertical: false)
                    .frame(minWidth: 28, alignment: .leading)
            }
            Group {
                if item.ref.kind == .question {
                    if let text = questionStats { Text(text).lineLimit(1) }
                } else {
                    if item.isFreeInColumn == true {
                        Text("免费")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(Palette.blue)
                            .padding(.horizontal, 5).padding(.vertical, 1.5)
                            .background(Palette.blue.opacity(0.1), in: RoundedRectangle(cornerRadius: 3))
                    }
                    if item.voteCount > 0 { VoteCapsule(count: item.voteCount) }
                    if item.commentCount > 0 { CommentCount(count: item.commentCount) }
                    if showsMinutes, let minutes = item.readMinutes, minutes > 0 { Text("\(minutes) 分钟").lineLimit(1) }
                }
            }
            .fixedSize()
            Spacer(minLength: 0)
        }
    }

    /// "…" at the end of the footer: 30×24 glyph area, 44pt tap target (extended with negative padding
    /// so the footer keeps its height), and a Menu so it never triggers the card's own link.
    private func moreMenu(_ blocker: FeedBlockCoordinator) -> some View {
        Menu {
            Button { blocker.notInterested(item) } label: {
                Label("不感兴趣", systemImage: "hand.thumbsdown")
            }
            if let author = blocker.blockableAuthor(of: item) {
                Button(role: .destructive) { blocker.blockAuthor(of: item) } label: {
                    Label("屏蔽作者「\(author.name)」", systemImage: "person.crop.circle.badge.xmark")
                }
            }
            if let topic = item.primaryTopic {
                Button(role: .destructive) { blocker.blockTopic(of: item) } label: {
                    Label("不看话题「\(topic.name)」", systemImage: "number")
                }
            }
            Button(role: .destructive) { blocker.promptKeyword() } label: {
                Label("屏蔽关键词…", systemImage: "text.badge.xmark")
            }
            if let url = item.libraryWebURL {
                Divider()
                Button { LinkCopy.copy(url) } label: {
                    Label("复制链接", systemImage: "link")
                }
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Palette.secondary)
                .frame(width: 30, height: 24)
                .padding(.horizontal, 7).padding(.vertical, 10)
                .contentShape(Rectangle())
                .padding(.horizontal, -7).padding(.vertical, -10)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .padding(.trailing, -7)
        .accessibilityLabel("更多操作")
    }

    private var questionStats: String? {
        var parts: [String] = []
        if let n = item.questionFollowerCount { parts.append("\(n.short) 关注") }
        if let n = item.questionAnswerCount { parts.append("\(n.short) 回答") }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

/// "临川 · 2.3k 赞同 · 7 分钟", with an optional outlined tag in front.
struct MetaLine: View {
    var parts: [String]
    var tag: String?

    var body: some View {
        HStack(spacing: 5) {
            if let tag {
                Text(tag)
                    .font(.system(size: 10))
                    .padding(.horizontal, 4)
                    .overlay(RoundedRectangle(cornerRadius: 3).stroke(Palette.outline))
            }
            ForEach(Array(parts.enumerated()), id: \.offset) { index, part in
                if index > 0 { Text("·") }
                Text(part)
            }
        }
        .font(Typo.meta)
        .foregroundStyle(Palette.secondary)
        .lineLimit(1)
    }
}

/// Round avatar: remote image when available, otherwise the first character on a warm tone.
struct AvatarView: View {
    var author: Author
    var size: CGFloat = 28
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        ZStack {
            Circle().fill(Palette.thumbTones[author.name.unicodeScalars.reduce(0) { ($0 &+ Int($1.value)) & 0xFFFF } % Palette.thumbTones.count])
            Text(String(author.name.prefix(1)))
                .font(Typo.sans(size * 0.42, weight: .semibold))
                .foregroundStyle(Palette.avatarText)
            if let url = author.avatarURL {
                ZhihuImage(url: url, maxPixel: ZhihuImage.pixels(points: size, scale: displayScale))
                    .clipShape(Circle())
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// Square-ish rounded thumbnail.
struct ThumbView: View {
    var url: URL
    var size: CGFloat
    var height: CGFloat?
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        ZhihuImage(url: url, maxPixel: ZhihuImage.pixels(points: max(size, height ?? size), scale: displayScale))
            .frame(width: size, height: height ?? size)
            .background(Palette.thumbTones[0])
            .clipShape(RoundedRectangle(cornerRadius: 5))
            .accessibilityHidden(true)
    }
}

/// Remote image that fills its frame. Zhihu image CDNs need no Referer for `pic*.zhimg.com`.
/// Loads through `ReaderImageLoader` (downsampled to `maxPixel`, decoded-image cache, shared
/// in-flight loads), so list thumbnails and avatars don't re-decode or flash when scrolled back.
struct ZhihuImage: View {
    var url: URL
    var contentMode: ContentMode = .fill
    /// Longest decoded side in pixels; about the view's point size × screen scale.
    var maxPixel: Int = 400

    init(url: URL, contentMode: ContentMode = .fill, maxPixel: Int = 400) {
        self.url = url
        self.contentMode = contentMode
        self.maxPixel = maxPixel
    }

    /// `maxPixel` for a view `points` wide at display `scale` (at least 64 px). The loader limits the
    /// longest side, so this asks for twice the size: an aspect-filled 16:9 picture still covers the
    /// short side sharply.
    static func pixels(points: CGFloat, scale: CGFloat) -> Int {
        max(64, Int((points * max(1, scale) * 2).rounded(.up)))
    }

    @State private var loaded: LoadedImage?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct LoadedImage: Equatable {
        var url: URL
        var image: UIImage
    }

    var body: some View {
        // A cached image is shown in the very first pass: no placeholder frame, no fade.
        let image = loaded?.url == url
            ? loaded?.image
            : ReaderImageLoader.cached(url, maxPixel: maxPixel, allowAnimated: false, preserveTallAspect: false)
        ZStack {
            if let image {
                Image(uiImage: image.stillFrame)
                    .resizable()
                    .aspectRatio(contentMode: contentMode)
            } else {
                Color.clear
            }
        }
        .task(id: url) {
            if let hit = ReaderImageLoader.cached(url, maxPixel: maxPixel, allowAnimated: false, preserveTallAspect: false) {
                loaded = LoadedImage(url: url, image: hit)
                return
            }
            guard let fresh = await ReaderImageLoader.load(
                url,
                maxPixel: maxPixel,
                allowAnimated: false,
                preserveTallAspect: false
            ), !Task.isCancelled else { return }
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.15)) {
                loaded = LoadedImage(url: url, image: fresh)
            }
        }
        .onDisappear {
            if loaded?.url == url { loaded = nil }
        }
    }
}

/// A remote picture drawn at its own shape: the aspect ratio comes from `knownAspect` (width / height)
/// until the image itself has loaded, clamped to `aspectRange` (beyond it the picture is cropped, not
/// letterboxed). A neutral placeholder shows while it loads.
struct AspectZhihuImage: View {
    var url: URL
    var knownAspect: CGFloat?
    var maxPixel: Int
    var aspectRange: ClosedRange<CGFloat> = 0.56...2.4
    @State private var loadedAspect: CGFloat?

    var aspect: CGFloat {
        min(max(loadedAspect ?? knownAspect ?? 4.0 / 3.0, aspectRange.lowerBound), aspectRange.upperBound)
    }

    var body: some View {
        Color.clear
            .aspectRatio(aspect, contentMode: .fit)
            .overlay {
                // Taller than the frame: full width, anchored at the top (titles, headlines) and cut below.
                GeometryReader { geo in
                    let natural = loadedAspect ?? aspect
                    ZhihuImage(url: url, contentMode: .fill, maxPixel: maxPixel)
                        .frame(width: geo.size.width,
                               height: natural < aspect ? geo.size.width / natural : geo.size.height)
                        .frame(width: geo.size.width, height: geo.size.height, alignment: .top)
                }
            }
            .background(Palette.chip)
            .clipped()
            .task(id: url) {
                let image: UIImage?
                if let hit = ReaderImageLoader.cached(url, maxPixel: maxPixel, allowAnimated: false, preserveTallAspect: false) {
                    image = hit
                } else {
                    image = await ReaderImageLoader.load(url, maxPixel: maxPixel, allowAnimated: false, preserveTallAspect: false)
                }
                if let image, image.size.height > 0 { loadedAspect = image.size.width / image.size.height }
            }
    }
}

/// Footer for paged lists: spinner while loading, retry on error, nothing at the end.
struct PagingFooter<Item: Identifiable>: View {
    var loader: PagedLoader<Item>

    var body: some View {
        Group {
            if loader.isLoading {
                ProgressView().frame(maxWidth: .infinity).padding(.vertical, 20)
            } else if let error = loader.error {
                let state = ErrorState(error: error) { Task { await loader.loadMore() } }
                VStack(spacing: 8) {
                    Text(state.message).font(Typo.meta).foregroundStyle(Palette.secondary)
                    Button(state.actionTitle, action: state.action)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Palette.blue)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 20)
            } else if loader.isEnd && !loader.items.isEmpty {
                Text("没有更多了").font(Typo.meta).foregroundStyle(Palette.secondary)
                    .frame(maxWidth: .infinity).padding(.vertical, 20)
            } else {
                // Reaching the end of the list loads the next page, even if no row asked for it.
                Color.clear.frame(height: 1).frame(maxWidth: .infinity)
                    .onAppear { loader.loadMoreAtEnd() }
            }
        }
        .listRowSeparator(.hidden)
    }
}

/// Full-screen state for empty / failed / logged-out lists.
struct StateMessage: View {
    var title: String
    var message: String = ""
    var actionTitle: String?
    var action: (() -> Void)?

    var body: some View {
        VStack(spacing: 8) {
            Text(title).font(Typo.title(1, weight: .semibold)).foregroundStyle(Palette.ink)
            if !message.isEmpty {
                Text(message).font(Typo.rowExcerpt).foregroundStyle(Palette.secondary).multilineTextAlignment(.center)
            }
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Palette.onBlue)
                    .padding(.horizontal, 16).frame(height: 34)
                    .background(Palette.blue, in: RoundedRectangle(cornerRadius: 8))
                    .padding(.top, 6)
            }
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

extension StateMessage {
    /// A failed load: the error's user message and 重试, or 登录已失效 + 重新登录 when the session is gone.
    init(error: Error, title: String = "加载失败", retry: @escaping () -> Void) {
        let state = ErrorState(error: error, title: title, retry: retry)
        self.init(title: state.title, message: state.message, actionTitle: state.actionTitle, action: state.action)
    }
}

/// What a "failed to load" view shows for an error: title, message and one action. A logged-out /
/// risk-controlled session gets 登录已失效 + 重新登录 (back to the login screen, local data kept)
/// instead of a 重试 that can only fail again.
struct ErrorState {
    var title: String
    var message: String
    var actionTitle: String
    var action: () -> Void
    var needsLogin: Bool

    init(error: Error, title: String = "加载失败", retry: @escaping () -> Void) {
        message = error.userMessage
        needsLogin = error.needsLogin
        if needsLogin {
            self.title = "登录已失效"
            actionTitle = "重新登录"
            action = { Task { @MainActor in ZhihuSession.shared.requireLogin() } }
        } else {
            self.title = title
            actionTitle = "重试"
            action = retry
        }
    }
}

/// Text segmented control used under headers: "动态 · 关注的人推荐", "知乎云端 · 仅本机".
struct UnderlineTabs<Value: Hashable>: View {
    var options: [(Value, String)]
    @Binding var selection: Value
    var fontSize: CGFloat = 12

    @Namespace private var tabNS
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 18) {
            ForEach(options, id: \.0) { value, label in
                let selected = value == selection
                Button {
                    guard value != selection else { return }
                    Haptics.selection()
                    withAnimation(Motion.springOrFade(Motion.snappy, reduceMotion: reduceMotion)) {
                        selection = value
                    }
                } label: {
                    // A drawn bar instead of `.underline`: 2.5pt thick, 5pt below the text, sliding smoothly via matchedGeometryEffect.
                    VStack(spacing: 5) {
                        Text(label)
                            .font(.system(size: fontSize, weight: selected ? .semibold : .regular))
                            .foregroundStyle(selected ? Palette.ink : Palette.secondary)
                        ZStack {
                            if selected {
                                Capsule()
                                    .fill(Palette.blue)
                                    .matchedGeometryEffect(id: "underline-tab", in: tabNS)
                            }
                        }
                        .frame(height: 2.5)
                    }
                    .fixedSize(horizontal: true, vertical: false)
                    .frame(height: 34, alignment: .bottom)
                    .padding(.bottom, 3)
                    .contentShape(Rectangle())
                }
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .buttonStyle(.plain)
    }
}

/// Pill-shaped filter chip ("全部", "赞同 2").
struct FilterChip: View {
    var title: String
    var selected: Bool
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12))
                .padding(.horizontal, 11)
                .frame(height: 28)
                .foregroundStyle(selected ? Palette.onBlue : Palette.ink)
                .background(selected ? Palette.blue : Palette.background, in: Capsule())
                .overlay(Capsule().stroke(selected ? Palette.blue : Palette.outline))
                .hitTarget()
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Hairline-separated list styling shared by every content list.
extension View {
    func contentListStyle() -> some View {
        listStyle(.plain)
            .scrollContentBackground(.hidden)
            .environment(\.defaultMinListRowHeight, 0)
    }

    /// Row insets + hairline separator for content rows inside a `List`.
    func contentRow() -> some View {
        listRowInsets(EdgeInsets(top: 0, leading: Metrics.gutter, bottom: 0, trailing: Metrics.gutter))
            .listRowSeparatorTint(Palette.hairline)
            .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
    }
}

extension Int {
    /// The app's one count format (`CountFormat`): 2300 → "2,300", 21000 → "2.1 万", 2.3 亿.
    var compact: String { CountFormat.string(self) }
    /// 1.6k / 2.3w: for list footers and other tight rows.
    var short: String { CountFormat.short(self) }
}

extension Date {
    /// "12 分钟前", "昨天", "10 月 28 日", "2025 年 3 月 2 日".
    var relativeZh: String {
        let now = Date()
        let seconds = now.timeIntervalSince(self)
        let calendar = Calendar.current
        if seconds < 60 { return "刚刚" }
        if seconds < 3600 { return "\(Int(seconds / 60)) 分钟前" }
        if calendar.isDateInToday(self) { return "\(Int(seconds / 3600)) 小时前" }
        if calendar.isDateInYesterday(self) { return "昨天" }
        let parts = calendar.dateComponents([.year, .month, .day], from: self)
        if parts.year == calendar.component(.year, from: now) {
            return "\(parts.month ?? 0) 月 \(parts.day ?? 0) 日"
        }
        return "\(parts.year ?? 0) 年 \(parts.month ?? 0) 月 \(parts.day ?? 0) 日"
    }
}
