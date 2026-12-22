import SwiftUI

/// One comment. When `showsReplies` is set and the comment has children, a light box
/// previews the first reply and pushes `Comment` (handled by `CommentRepliesView`).
struct CommentRowView: View {
    var comment: Comment
    var showsReplies = true
    @Environment(\.zhihu) private var zhihu
    /// Optimistic like state lives in the screen's store (the loaded `comment` value isn't mutated);
    /// a row used outside the comments screen falls back to a store of its own.
    @Environment(\.commentLikes) private var sharedLikes
    @State private var fallbackLikes = CommentLikeStore()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var viewerStart: CommentImageViewerStart?

    private var likes: CommentLikeStore { sharedLikes ?? fallbackLikes }
    private var isLiked: Bool { likes.state(for: comment).liked }
    private var likeCount: Int { likes.state(for: comment).count }

    private var contentText: Text {
        if let name = comment.replyToName, !name.isEmpty {
            return Text("回复 ").foregroundColor(Palette.secondary)
                + Text(name).fontWeight(.semibold)
                + Text("：")
                + ZhihuEmoji.text(comment.content, size: Self.stickerSize, links: comment.links)
        }
        return ZhihuEmoji.text(comment.content, size: Self.stickerSize, links: comment.links)
    }

    /// Stickers ("[赞同]") are drawn about the size of the comment text.
    static let stickerSize: CGFloat = 19

    /// "昨天 · 北京"
    private var metaText: String {
        [comment.createdAt?.relativeZh, comment.ipInfo].compactMap { $0 }.joined(separator: " · ")
    }

    private func toggleLike() {
        likes.toggle(comment, using: zhihu)
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            AvatarView(author: comment.author, size: 34)
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 7) {
                    Text(comment.author.name)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Palette.ink)
                    if comment.isAuthor {
                        Text("作者")
                            .font(.system(size: 10.5))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .foregroundStyle(Palette.blueText)
                            .background(Palette.blueTint, in: RoundedRectangle(cornerRadius: 4))
                    }
                    if !metaText.isEmpty {
                        Text(metaText)
                            .font(.system(size: 12))
                            .foregroundStyle(Palette.secondary)
                    }
                    Spacer(minLength: 4)
                    // Likes sit at the end of the name line so the comment text can use the full width.
                    Button(action: toggleLike) {
                        HStack(spacing: 3) {
                            Image(systemName: isLiked ? "heart.fill" : "heart")
                                .font(.system(size: 13))
                                .symbolEffect(.bounce, value: reduceMotion ? false : isLiked)
                            if likeCount > 0 {
                                Text(likeCount.short)
                                    .font(.system(size: 12))
                                    .monospacedDigit()
                                    .contentTransition(.numericText())
                                    .animation(Motion.anim(Motion.snappy, reduceMotion: reduceMotion), value: likeCount)
                            }
                        }
                        .foregroundStyle(isLiked ? Palette.blue : Palette.secondary)
                        .frame(minWidth: 44, minHeight: 44, alignment: .trailing)
                        .contentShape(Rectangle())
                        .padding(.vertical, -14)
                    }
                    .buttonStyle(.plain)
                    .sensoryFeedback(.selection, trigger: isLiked)
                    .accessibilityLabel(isLiked ? "已赞，\(likeCount) 个赞" : "赞，\(likeCount) 个赞")
                }
                .lineLimit(1)

                contentText
                    .font(Typo.body(1.5))
                    .foregroundStyle(Palette.body)
                    .lineSpacing(6)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)

                if !comment.images.isEmpty {
                    attachments
                }

                if showsReplies && (comment.childCount > 0 || !comment.childPreview.isEmpty) {
                    replyBox
                        .padding(.top, 4)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 16)
        .overlay(alignment: .bottom) {
            Rectangle().fill(Palette.hairline).frame(height: 0.5)
        }
        .fullScreenCover(item: $viewerStart) { start in
            PinImageViewer(urls: comment.images.filter { !$0.isSticker }.map(\.url), index: start.id)
        }
    }

    /// Stickers small and frameless; pictures as tappable thumbnails in their own shape.
    @ViewBuilder
    private var attachments: some View {
        let stickers = comment.images.filter(\.isSticker)
        let pictures = comment.images.filter { !$0.isSticker }
        VStack(alignment: .leading, spacing: 6) {
            if !stickers.isEmpty {
                HStack(spacing: 6) {
                    ForEach(stickers, id: \.self) { sticker in
                        ZhihuImage(url: sticker.url, contentMode: .fit, maxPixel: 240)
                            .frame(width: 72, height: 72)
                            .accessibilityLabel("表情")
                    }
                }
            }
            if pictures.count == 1, let picture = pictures.first {
                let known = picture.width.flatMap { w in picture.height.map { h in h > 0 ? CGFloat(w / h) : nil } } ?? nil
                Button { viewerStart = CommentImageViewerStart(id: 0) } label: {
                    AspectZhihuImage(url: picture.url, knownAspect: known, maxPixel: 700, aspectRange: 0.6...1.8)
                        .frame(width: Self.pictureWidth(aspect: known))
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("查看图片")
            } else if pictures.count > 1 {
                HStack(spacing: 4) {
                    ForEach(Array(pictures.enumerated()), id: \.offset) { offset, picture in
                        Button { viewerStart = CommentImageViewerStart(id: offset) } label: {
                            ZhihuImage(url: picture.url, maxPixel: 300)
                                .frame(width: 96, height: 96)
                                .background(Palette.chip)
                                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("查看第 \(offset + 1) 张图片")
                    }
                }
            }
        }
        .padding(.top, 2)
    }

    /// A single picture: wide ones 220pt across, tall ones narrower so they stay about 220pt high.
    static func pictureWidth(aspect: CGFloat?) -> CGFloat {
        guard let aspect else { return 180 }
        return aspect >= 1 ? 220 : max(132, 220 * aspect)
    }

    private var replyBox: some View {
        NavigationLink(value: comment) {
            VStack(alignment: .leading, spacing: 5) {
                if let first = comment.childPreview.first {
                    (Text("\(first.author.name)：").fontWeight(.semibold) + ZhihuEmoji.text(first.previewText, size: 16, links: first.links))
                        .font(Typo.body(0))
                        .foregroundStyle(Palette.body)
                        .lineSpacing(3)
                        .lineLimit(3)
                        .multilineTextAlignment(.leading)
                }
                HStack(spacing: 3) {
                    Text("查看全部 \(max(comment.childCount, comment.childPreview.count)) 条回复")
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                        .accessibilityHidden(true)
                }
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Palette.blue)
                .frame(height: 26, alignment: .leading)
            }
            .padding(.vertical, 9)
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.groupedBackground, in: RoundedRectangle(cornerRadius: 10))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Rows + loading / empty / error / load-more footer for a `PagedLoader<Comment>`.
/// Has no scroll view of its own so it can sit inside a sheet or the Pin page.
struct CommentListSection: View {
    let loader: PagedLoader<Comment>
    var showsReplies = true
    var emptyTitle = "还没有评论"
    var inset: CGFloat = Metrics.gutter
    @Environment(\.commentLikes) private var inheritedLikes
    @State private var ownLikes = CommentLikeStore()

    var body: some View {
        LazyVStack(spacing: 0) {
            if loader.items.isEmpty {
                Group {
                    if let error = loader.error {
                        StateMessage(error: error, title: "评论加载失败") {
                            Task { await loader.refresh() }
                        }
                    } else if loader.isEnd {
                        StateMessage(title: emptyTitle)
                    } else {
                        ProgressView()
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 200)
            } else {
                ForEach(loader.items) { comment in
                    CommentRowView(comment: comment, showsReplies: showsReplies)
                        .onAppear { loader.loadMoreIfNeeded(after: comment) }
                }
                PagingFooter(loader: loader)
            }
        }
        .environment(\.commentLikes, inheritedLikes ?? ownLikes)
        .padding(.horizontal, inset)
    }
}

private struct CommentImageViewerStart: Identifiable {
    let id: Int
}
