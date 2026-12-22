import SwiftUI

/// Comment sheet content. Presented as a sheet by the reader.
/// `totalCount` (the content's comment count) is shown in the header; without it, the number loaded so far.
struct CommentsView: View {
    var ref: ContentRef
    var totalCount: Int? = nil
    /// When true, rendered inside an iPad split column or portrait side drawer instead of a modal sheet.
    var isEmbedded: Bool = false
    /// Called after the user posted a comment from the sheet's composer.
    var onPosted: (() -> Void)? = nil
    /// Opens a Zhihu link from a comment (answer, question, person…) in the presenting stack.
    /// The sheet closes first; without it, Zhihu links open as web pages like any other link.
    var onOpenRoute: ((Route) -> Void)? = nil
    var onClose: (() -> Void)? = nil
    /// Reports `(offsetX, animated)` while dragging an embedded comments pane rightward to close it.
    var onEmbeddedDragOffset: ((CGFloat, Bool) -> Void)? = nil
    @Environment(\.zhihu) private var zhihu
    @Environment(\.dismiss) private var dismiss
    @State private var openURLBox = ReaderOpenURLBox()

    var body: some View {
        let _ = openURLBox.set { open($0) }
        CommentsContent(ref: ref, totalCount: totalCount, isEmbedded: isEmbedded, zhihu: zhihu, onPosted: onPosted, onClose: onClose, onEmbeddedDragOffset: onEmbeddedDragOffset)
            // A sheet or side pane is its own hierarchy: the root toast host would be hidden under it.
            .toastHost(bottomInset: 64)
            .environment(\.openURL, openURLBox.action)
    }

    /// Links in comments are someone else's: only web addresses are followed.
    private func open(_ url: URL) -> OpenURLAction.Result {
        guard LinkOpener.isWebURL(url) else { return .discarded }
        if let onOpenRoute, let route = ReaderLinkRouter.route(for: url) {
            if !isEmbedded { dismiss() }
            onOpenRoute(route)
        } else {
            LinkOpener.open(url, mode: AppSettings.shared.linkOpenMode)
        }
        return .handled
    }
}

private struct CommentsContent: View {
    let ref: ContentRef
    let totalCount: Int?
    let isEmbedded: Bool
    let zhihu: any ZhihuService
    let onPosted: (() -> Void)?
    let onClose: (() -> Void)?
    let onEmbeddedDragOffset: ((CGFloat, Bool) -> Void)?
    @State private var loader: PagedLoader<Comment>
    @State private var sort: CommentSort = .score
    @State private var composer: CommentComposerRequest?
    /// The sheet's own stack (replies); a right swipe goes back here first, then closes the sheet.
    @State private var path: [Comment] = []
    /// Draft + in-flight send of this content's composer; outlives the composer overlay.
    @State private var composerModel: CommentComposerModel
    /// Likes tapped on this screen (list and reply page), shared with inline top comments when provided.
    @Environment(\.commentLikes) private var inheritedLikes
    @State private var ownLikes = CommentLikeStore()
    /// The content's comment count when the sheet opened; posts made here are added on top.
    @State private var baseTotal: Int?
    @State private var postedCount = 0
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var sortNS

    init(ref: ContentRef, totalCount: Int?, isEmbedded: Bool, zhihu: any ZhihuService, onPosted: (() -> Void)?, onClose: (() -> Void)?, onEmbeddedDragOffset: ((CGFloat, Bool) -> Void)?) {
        self.ref = ref
        self.totalCount = totalCount
        self.isEmbedded = isEmbedded
        self.zhihu = zhihu
        self.onPosted = onPosted
        self.onClose = onClose
        self.onEmbeddedDragOffset = onEmbeddedDragOffset
        _composerModel = State(initialValue: CommentComposerModel.shared(for: ref))
        _baseTotal = State(initialValue: totalCount)
        _loader = State(initialValue: PagedLoader { next in
            try await zhihu.comments(for: ref, sort: .score, next: next)
        })
    }

    var body: some View {
        NavigationStack(path: $path) {
            VStack(spacing: 0) {
                header
                Rectangle().fill(Palette.hairline).frame(height: 0.5)
                ScrollView {
                    CommentListSection(loader: loader, inset: Self.inset)
                }
                .refreshable { await loader.refresh() }
                .safeAreaInset(edge: .bottom, spacing: 0) { writeBar }
            }
            .background(Palette.background)
            .overlay {
                if let request = composer {
                    CommentComposerOverlay(
                        request: request,
                        model: composerModel,
                        onClose: { composer = nil },
                        onPosted: { comment in
                            composer = nil
                            withAnimation { loader.prepend(comment) }
                            postedCount += 1
                            onPosted?()
                        }
                    )
                    .transition(.opacity)
                }
            }
            .animation(.easeOut(duration: 0.2), value: composer)
            .toolbar(.hidden, for: .navigationBar)
            .fullScreenSwipeBack()
            .swipeRightToClosePane(
                enabled: isEmbedded && path.isEmpty && composer == nil,
                onDragOffset: onEmbeddedDragOffset,
                onClose: { onClose?() }
            )
            .navigationDestination(for: Comment.self) { CommentRepliesView(root: $0).fullScreenSwipeBack() }
            .commentLikeToast(inheritedLikes ?? ownLikes)
        }
        .environment(\.commentLikes, inheritedLikes ?? ownLikes)
        .swipeRightToDismissSheet(enabled: !isEmbedded && path.isEmpty && composer == nil)
        .task { await loader.loadFirst() }
    }

    /// The sheet uses a roomier side inset than the main lists.
    static let inset: CGFloat = 20

    /// "友善地说点什么…" + sticker button pinned under the list; isolated so typing doesn't re-render the list.
    private var writeBar: some View {
        CommentWriteBar(
            composerModel: composerModel,
            isComposerOpen: composer != nil,
            inset: Self.inset,
            onOpenText: { composer = CommentComposerRequest(ref: ref) },
            onOpenStickers: { composer = CommentComposerRequest(ref: ref, startsWithStickers: true) }
        )
    }

    /// Header number: the count the content had when the sheet opened plus what was posted here.
    private var displayedTotal: Int {
        if let baseTotal { return baseTotal + postedCount }
        return totalCount ?? loader.items.count
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    // Follows 外观与排版 → 列表与界面 (title font/size), like other screen titles.
                    Text("评论")
                        .font(Typo.title(5))
                        .foregroundStyle(Palette.ink)
                    Text("\(displayedTotal)")
                        .font(Typo.body(1.5))
                        .monospacedDigit()
                        .foregroundStyle(Palette.secondary)
                }
                Spacer()
                Button {
                    if let onClose { onClose() } else { dismiss() }
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(Palette.ink)
                        .frame(width: 34, height: 34)
                        .background(Palette.chip, in: Circle())
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("关闭")
            }
            sortPicker
        }
        .padding(.leading, Self.inset)
        .padding(.trailing, Self.inset - 5)
        .padding(.top, 10)
        .padding(.bottom, 12)
    }

    /// 最热 / 最新 as a small segmented capsule with spring sliding selection.
    private var sortPicker: some View {
        HStack(spacing: 0) {
            ForEach(CommentSort.allCases, id: \.self) { option in
                let selected = option == sort
                Button {
                    guard !selected else { return }
                    Haptics.selection()
                    withAnimation(Motion.springOrFade(Motion.snappy, reduceMotion: reduceMotion)) {
                        sort = option
                    }
                    Task {
                        await loader.reset { next in
                            try await zhihu.comments(for: ref, sort: option, next: next)
                        }
                    }
                } label: {
                    Text(option.label)
                        .font(.system(size: 13.5, weight: selected ? .semibold : .regular))
                        .foregroundStyle(selected ? Palette.ink : Palette.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background {
                            if selected {
                                Capsule()
                                    .fill(Color(light: 0xFFFFFF, dark: 0x3A3F47))
                                    .shadow(color: .black.opacity(0.1), radius: 1.5, y: 1)
                                    .matchedGeometryEffect(id: "comment-sort", in: sortNS)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(3)
        .frame(width: 160, height: 34)
        .background(Palette.chip, in: Capsule())
    }
}

/// Child comments of one root comment. Used inside the sheet's stack and on the Pin page.
struct CommentRepliesView: View {
    var root: Comment
    @Environment(\.zhihu) private var zhihu

    var body: some View {
        CommentRepliesContent(root: root, zhihu: zhihu)
    }
}

private struct CommentRepliesContent: View {
    let root: Comment
    @State private var loader: PagedLoader<Comment>
    @Environment(\.commentLikes) private var inheritedLikes
    @State private var ownLikes = CommentLikeStore()

    init(root: Comment, zhihu: any ZhihuService) {
        self.root = root
        _loader = State(initialValue: PagedLoader { next in
            try await zhihu.childComments(rootID: root.id, next: next)
        })
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                CommentRowView(comment: root, showsReplies: false)
                    .padding(.horizontal, Metrics.gutter)
                Rectangle().fill(Palette.groupedBackground).frame(height: 6)
                Text("全部回复")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Palette.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, Metrics.gutter)
                    .padding(.vertical, 10)
                CommentListSection(loader: loader, showsReplies: false, emptyTitle: "还没有回复")
            }
        }
        .refreshable { await loader.refresh() }
        .task { await loader.loadFirst() }
        .background(Palette.background)
        .navigationTitle("回复")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .commentLikeToast(inheritedLikes ?? ownLikes)
        .environment(\.commentLikes, inheritedLikes ?? ownLikes)
    }
}

private struct CommentWriteBar: View {
    var composerModel: CommentComposerModel
    var isComposerOpen: Bool
    var inset: CGFloat
    var onOpenText: () -> Void
    var onOpenStickers: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            Button(action: onOpenText) {
                label
                    .font(Typo.sans(14))
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                    .padding(.leading, 14)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("写评论")
            Button(action: onOpenStickers) {
                Image(systemName: "face.smiling")
                    .font(.system(size: 19, weight: .light))
                    .frame(width: 42, height: 40)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("发表情")
        }
        .foregroundStyle(Palette.secondary)
        .frame(height: 40)
        .background(Palette.chip, in: Capsule())
        .padding(.horizontal, inset - 4)
        .padding(.top, 8)
        .padding(.bottom, 8)
        .background {
            Palette.background
                .ignoresSafeArea(edges: .bottom)
                .overlay(alignment: .top) { Rectangle().fill(Palette.hairline).frame(height: 0.5) }
        }
    }

    @ViewBuilder private var label: some View {
        if composerModel.isSending {
            Text("正在发布…")
        } else if let error = composerModel.errorText, !isComposerOpen {
            Text(error).foregroundStyle(Palette.destructive)
        } else {
            Text(composerModel.draft.isEmpty ? "友善地说点什么…" : composerModel.draft)
        }
    }
}
