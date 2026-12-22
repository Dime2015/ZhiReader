import SwiftUI

// The reader's action bar: author chip + 赞同 / 反对 / 收藏 / 评论.
//
// There is one bar that docks. While reading it floats on a Liquid Glass capsule above the bottom
// edge. The end of the article holds an empty slot of the same size; once the slot scrolls up to the
// bar, the bar sits in the slot and scrolls with the page. Over the last `morphDistance` points before
// that, the glass capsule turns into the page's own flat row. A single number
// (`ReaderScrollModel.dockDistance`) decides both where it is drawn and how it looks, so a floating
// and an inline copy can never be visible together. Short answers start docked.

/// What the bar needs to know about the author beyond the document.
struct ReaderAuthorState {
    /// Whether the signed-in user follows the author; nil while unknown (no follow label then).
    var isFollowing: Bool?
    /// False for your own content and anonymous authors.
    var canFollow: Bool
}

/// Callbacks shared by the floating and the inline bar.
struct ReaderBarActions {
    var onUp: () -> Void
    var onDown: () -> Void
    var onCollect: () -> Void
    var onComments: () -> Void
    var onAuthor: () -> Void
    var onFollow: () -> Void
    /// Opens the comment composer; `true` when the sticker button was tapped.
    var onWrite: (_ stickers: Bool) -> Void = { _ in }
}

// MARK: - Bar

struct ReaderActionBar: View {
    var document: ReaderDocument
    var theme: ReaderTheme
    var author: ReaderAuthorState
    var actions: ReaderBarActions
    var commentsActive: Bool = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 0) {
            if let person = document.author {
                authorChip(person)
            }
            Spacer(minLength: 0)
            iconButton(.up, active: document.isVoted, count: document.voteCount, label: document.isVoted ? "已赞同" : "赞同", action: actions.onUp)
            if document.ref.kind == .answer {
                iconButton(.down, active: document.isDownvoted, count: nil, label: document.isDownvoted ? "已反对" : "反对", action: actions.onDown)
            }
            iconButton(.star, active: document.isFavorited, count: document.favoriteCount, label: document.isFavorited ? "已收藏" : "收藏", action: actions.onCollect)
            iconButton(.bubble, active: commentsActive, count: document.commentCount, label: "评论", action: actions.onComments)
        }
    }

    // MARK: Author chip

    /// Full chip when there is room; when long counts squeeze the bar, the name goes first (the byline
    /// and the top bar still show it), then the follow label — never a name cut to one character.
    private func authorChip(_ person: Author) -> some View {
        ViewThatFits(in: .horizontal) {
            chip(person, showsName: true, showsFollow: true)
            chip(person, showsName: true, nameWidth: 66, showsFollow: true)
            chip(person, showsName: false, showsFollow: true)
            chip(person, showsName: false, showsFollow: false)
        }
        // Offered all the width the icon buttons don't need (they can't shrink), before the spacer.
        .layoutPriority(1)
    }

    /// `nameWidth` caps a long name (truncated with "…"); nil shows it in full.
    private func chip(_ person: Author, showsName: Bool, nameWidth: CGFloat? = nil, showsFollow: Bool) -> some View {
        let openable = !person.urlToken.isEmpty
        let follows = showsFollow && author.canFollow && author.isFollowing != nil
        return HStack(spacing: 7) {
            Button(action: actions.onAuthor) {
                HStack(spacing: 7) {
                    AvatarView(author: person, size: 32)
                    if showsName {
                        Text(person.name)
                            .font(Typo.sans(13.5, weight: .semibold))
                            .foregroundStyle(theme.text)
                            .lineLimit(1)
                            .fixedSize(horizontal: nameWidth == nil, vertical: false)
                            .frame(width: nameWidth, alignment: .leading)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!openable)
            .accessibilityLabel("\(person.name) 的主页")

            if follows, let following = author.isFollowing {
                Button(action: actions.onFollow) {
                    Text(following ? "已关注" : "+ 关注")
                        .font(Typo.sans(12.5, weight: following ? .regular : .semibold))
                        .foregroundStyle(following ? theme.secondary : theme.accent)
                        .fixedSize()
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(following ? "已关注 \(person.name)，点按取消关注" : "关注 \(person.name)")
            }
        }
        .padding(.leading, 4)
        .padding(.trailing, follows || showsName ? 12 : 4)
        .frame(height: 40)
        .background(ReaderBarStyle.fieldFill(theme), in: Capsule())
        .fixedSize()
    }

    // MARK: Icon buttons

    private func iconButton(_ glyph: ReaderBarGlyph, active: Bool, count: Int?, label: String, action: @escaping () -> Void) -> some View {
        let tint: Color = active ? (glyph == .star ? Palette.favoriteStarColor(dark: theme.isDark) : theme.accent) : theme.text
        return Button(action: action) {
            // The count is laid out beside the glyph (raised to its top-right corner), not overlaid,
            // so a long count widens its own button and the bar makes room — nothing spills past the
            // capsule; the author chip gives way first.
            HStack(alignment: .top, spacing: -2) {
                ReaderBarGlyphView(glyph: glyph, filled: active)
                    .foregroundStyle(tint)
                    .frame(width: 22, height: 22)
                if let count, count > 0 {
                    Text(ReaderBarStyle.badge(count))
                        .font(Typo.sans(10.5, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(active ? tint : theme.secondary)
                        .fixedSize()
                        .contentTransition(.numericText())
                        .animation(Motion.anim(Motion.snappy, reduceMotion: reduceMotion), value: count)
                        .offset(y: -7)
                }
            }
            .padding(.horizontal, 6)
            .frame(minWidth: 40, minHeight: 50)
            .fixedSize(horizontal: true, vertical: false)
            .contentShape(Rectangle())
        }
        .buttonStyle(TactileIconButtonStyle())
        .accessibilityLabel(count.map { $0 > 0 ? "\(label) \($0)" : label } ?? label)
        .accessibilityAddTraits(active ? .isSelected : [])
    }
}

enum ReaderBarStyle {
    static let starColor: Color = Palette.favoriteStar

    /// Chip / field fill harmonized with the active paper theme.
    static func fieldFill(_ theme: ReaderTheme) -> Color {
        theme.chipFill
    }

    /// Soft wash fill harmonized with the active paper theme.
    static func cardFill(_ theme: ReaderTheme) -> Color {
        theme.washBackground
    }

    /// 2300 → "2,300", 21000 → "2.1万" (no space: it sits at the corner of an icon).
    static func badge(_ count: Int) -> String {
        count.compact.replacingOccurrences(of: " ", with: "")
    }
}

// MARK: - Glyphs

enum ReaderBarGlyph { case up, down, star, bubble }

private struct ReaderBarGlyphView: View {
    var glyph: ReaderBarGlyph
    var filled: Bool

    var body: some View {
        switch glyph {
        case .up: ActionGlyph(kind: .up, filled: filled)
        case .down: ActionGlyph(kind: .down, filled: filled)
        case .star: ActionGlyph(kind: .star, filled: filled)
        case .bubble: ActionGlyph(kind: .comment)
        }
    }
}

// MARK: - Glass

extension View {
    /// Liquid Glass on iOS 26, a thin material with a soft shadow before that.
    @ViewBuilder
    func readerGlass<S: InsettableShape>(_ shape: S, theme: ReaderTheme, interactive: Bool = false) -> some View {
        if #available(iOS 26, *) {
            if interactive {
                self.glassEffect(.regular.interactive(), in: shape)
            } else {
                self.glassEffect(.regular, in: shape)
            }
        } else {
            self
                .background(.ultraThinMaterial, in: shape)
                .overlay(shape.strokeBorder(theme.isDark ? Color.white.opacity(0.08) : Color.black.opacity(0.06), lineWidth: 0.5))
                .shadow(color: .black.opacity(theme.isDark ? 0.45 : 0.12), radius: 15, x: 0, y: 8)
        }
    }
}

// MARK: - Docking bar

/// The bar with its chrome for a given dock progress: a glass capsule at 0, the page's flat row (page
/// background, hairline above) at 1. Floating and docked use this same view, so they match at the swap.
struct ReaderDockingBar: View {
    var document: ReaderDocument
    var theme: ReaderTheme
    var author: ReaderAuthorState
    var actions: ReaderBarActions
    var progress: CGFloat
    var commentsActive: Bool = false

    static let height: CGFloat = 60

    var body: some View {
        let radius = Self.height / 2 * (1 - progress)
        ReaderActionBar(document: document, theme: theme, author: author, actions: actions, commentsActive: commentsActive)
            .padding(.leading, 10)
            .padding(.trailing, 6)
            .frame(height: Self.height)
            .background {
                ZStack {
                    if progress < 1 {
                        RoundedRectangle(cornerRadius: radius, style: .continuous)
                            .fill(Color.clear)
                            .readerGlass(RoundedRectangle(cornerRadius: radius, style: .continuous), theme: theme)
                            .opacity(1 - progress)
                    }
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .fill(theme.background)
                        .opacity(progress)
                }
            }
            .overlay(alignment: .top) {
                Rectangle().fill(theme.hairline).frame(height: 0.5).opacity(progress)
            }
            .overlay(alignment: .bottom) {
                Rectangle().fill(theme.hairline).frame(height: 0.5).opacity(progress)
            }
    }
}

/// The floating bar over the bottom of the page, plus the round 下一个回答 button above it. Hidden (and
/// not hit-testable) once docked; the slot in `ReaderEndSection` draws the bar from then on.
struct ReaderFloatingBar: View {
    var document: ReaderDocument
    var theme: ReaderTheme
    var scroll: ReaderScrollModel
    var author: ReaderAuthorState
    var actions: ReaderBarActions
    var showsNext: Bool
    var isLoadingNext: Bool
    var commentsActive: Bool = false
    var maxWidth: CGFloat? = nil
    var onNext: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let progress = scroll.dockProgress
        let docked = scroll.isDocked
        let hidden = docked || !scroll.isDockMeasured
        GeometryReader { proxy in
            let safeBottom = proxy.safeAreaInsets.bottom
            // 26pt above the screen edge on a Face ID phone (the home indicator's safe area is 34pt).
            let bottomGap = Swift.max(12, safeBottom - 8)
            ZStack(alignment: .bottom) {
                LinearGradient(
                    stops: [
                        .init(color: theme.background.opacity(0), location: 0),
                        .init(color: theme.background, location: 0.72),
                    ],
                    startPoint: .top, endPoint: .bottom
                )
                .frame(height: 140 + safeBottom)
                .frame(maxWidth: .infinity)
                .ignoresSafeArea(edges: .bottom)
                .allowsHitTesting(false)
                .opacity(scroll.isDockMeasured ? 1 - progress : 0)

                VStack(alignment: .trailing, spacing: 18) {
                    if showsNext {
                        nextButton
                            .padding(.trailing, 4)
                            .opacity(hidden ? 0 : 1 - progress)
                            .allowsHitTesting(!hidden && progress < 0.5)
                            .transition(.opacity)
                    }
                    ReaderDockingBar(document: document, theme: theme, author: author, actions: actions, progress: progress, commentsActive: commentsActive)
                        // 12pt in while floating, the page's 10pt once docked.
                        .padding(.horizontal, -2 * progress)
                        .opacity(hidden ? 0 : 1)
                        .allowsHitTesting(!hidden)
                        .onGeometryChange(for: CGFloat.self) { proxy in
                            (proxy.frame(in: .global).minY * 2).rounded() / 2
                        } action: {
                            scroll.setFloatingBar(minY: $0)
                        }
                }
                .padding(.horizontal, 12)
                .centeredColumn(maxWidth: maxWidth)
                .padding(.bottom, bottomGap - safeBottom)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        }
        .animation(Motion.springOrFade(Motion.smooth, reduceMotion: reduceMotion), value: showsNext)
        .accessibilityElement(children: .contain)
        .accessibilityHidden(hidden)
    }

    private var nextButton: some View {
        Button(action: onNext) {
            Group {
                if isLoadingNext {
                    ProgressView().controlSize(.small)
                } else {
                    Image(systemName: "chevron.down.2").font(.system(size: 16, weight: .semibold))
                }
            }
            .foregroundStyle(Palette.ink)
            .frame(width: 44, height: 44)
            .contentShape(Circle())
        }
        .buttonStyle(TactileIconButtonStyle())
        .disabled(isLoadingNext)
        .readerGlass(Circle(), theme: theme, interactive: true)
        .accessibilityLabel("下一个回答")
    }
}

// MARK: - End of article

/// Everything right after the last content block within the reading measure: edit stamp,
/// docked action bar, and inline top comments. Next-answer preview sits full-bleed below it.
struct ReaderEndSection: View {
    var document: ReaderDocument
    var theme: ReaderTheme
    var scroll: ReaderScrollModel
    var author: ReaderAuthorState
    var actions: ReaderBarActions
    var topComments: ReaderViewModel.TopCommentsState = .idle
    var commentsActive: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let stamp = Self.stamp(for: document) {
                Text(stamp)
                    .font(Typo.sans(12))
                    .foregroundStyle(theme.secondary)
                    .padding(.horizontal, 18)
                    .padding(.top, 6)
            }
            if document.supportsActions {
                dockSlot
                    .padding(.top, 14)
                    .padding(.horizontal, 10)
                ReaderTopCommentsSection(
                    commentCount: document.commentCount,
                    state: topComments,
                    theme: theme,
                    onWrite: actions.onWrite,
                    onOpenAll: actions.onComments
                )
            }
        }
    }

    // MARK: Pieces

    /// Where the bar docks: isolated so `scroll.isDocked` and geometry updates only invalidate the slot.
    private var dockSlot: some View {
        ReaderDockSlotView(document: document, theme: theme, scroll: scroll, author: author, actions: actions, commentsActive: commentsActive)
    }

    // MARK: Text helpers

    /// "编辑于 2026-11-01 20:47 · IP 属地 北京" (or 发布于 when never edited).
    static func stamp(for document: ReaderDocument) -> String? { ReaderDateText.editStamp(for: document) }

    /// The first non-empty line of an excerpt, trimmed; nil when there is nothing to show.
    static func firstLine(_ excerpt: String) -> String? {
        let line = excerpt
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first { !$0.isEmpty }
        return line
    }
    /// Collapses non-empty excerpt lines into a clean prose preview; nil when blank.
    static func cleanedExcerpt(_ excerpt: String) -> String? {
        let joined = excerpt
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        return joined.isEmpty ? nil : joined
    }
}

private struct ReaderDockSlotView: View {
    var document: ReaderDocument
    var theme: ReaderTheme
    var scroll: ReaderScrollModel
    var author: ReaderAuthorState
    var actions: ReaderBarActions
    var commentsActive: Bool

    var body: some View {
        ZStack {
            if scroll.isDocked {
                ReaderDockingBar(document: document, theme: theme, author: author, actions: actions, progress: 1, commentsActive: commentsActive)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: ReaderDockingBar.height)
        .onGeometryChange(for: CGFloat.self) { proxy in
            let y = proxy.frame(in: .global).minY
            if y > 2000 { return 2000 }
            return (y * 2).rounded() / 2
        } action: {
            scroll.setDockSlot(minY: $0)
        }
    }
}

/// The signed-in user's avatar (the placeholder "我" when not known).
struct ReaderMyAvatar: View {
    var size: CGFloat

    var body: some View {
        if let me = ZhihuSession.shared.me {
            AvatarView(author: Author(id: me.id, urlToken: me.urlToken, name: me.name, avatarURL: me.avatarURL), size: size)
        } else {
            AvatarView(author: Author(id: "0", urlToken: "", name: "我"), size: size)
        }
    }
}
