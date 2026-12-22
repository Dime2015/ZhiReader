import SwiftUI

/// Inline top-3 high-voted comments rendered directly on the reader's paper below the docked bar.
struct ReaderTopCommentsSection: View {
    var commentCount: Int
    var state: ReaderViewModel.TopCommentsState
    var theme: ReaderTheme
    var onWrite: (_ stickers: Bool) -> Void
    var onOpenAll: () -> Void

    private var loadedItems: [Comment] {
        if case .loaded(let items) = state { return items }
        return []
    }

    private var displayedTotal: Int {
        Swift.max(commentCount, loadedItems.count)
    }

    var body: some View {
        Group {
            if displayedTotal == 0 && state != .loading {
                emptyCommentRow
                    .padding(.top, 18)
            } else {
                populatedSection
            }
        }
        .padding(.horizontal, 18)
    }

    private var populatedSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("精选评论")
                        .font(Typo.sans(14.5, weight: .semibold))
                        .foregroundStyle(theme.text)
                    if displayedTotal > 0 {
                        Text("\(displayedTotal)")
                            .font(Typo.sans(12.5))
                            .monospacedDigit()
                            .foregroundStyle(theme.secondary)
                    }
                }
                Spacer()
                Button { onWrite(false) } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "square.and.pencil")
                            .font(.system(size: 12, weight: .medium))
                        Text("写评论")
                            .font(Typo.sans(12.5, weight: .medium))
                    }
                    .foregroundStyle(theme.secondary)
                    .padding(.vertical, 6)
                    .hitTarget(44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("写评论")
            }
            .padding(.top, 20)
            .padding(.bottom, 4)

            switch state {
            case .loading:
                loadingPlaceholder
            case .loaded(let items) where !items.isEmpty:
                ForEach(Array(items.enumerated()), id: \.element.id) { index, comment in
                    InlineTopCommentRow(
                        comment: comment,
                        theme: theme,
                        showsBottomDivider: index < items.count - 1,
                        onOpenAll: onOpenAll
                    )
                }
            case .idle, .loaded, .failed:
                EmptyView()
            }

            Button(action: onOpenAll) {
                HStack {
                    Text(displayedTotal > 0 ? "查看全部 \(displayedTotal) 条评论" : "查看全部评论")
                        .font(Typo.sans(13, weight: .medium))
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 11, weight: .semibold))
                }
                .foregroundStyle(theme.secondary)
                .frame(height: 44)
                .contentShape(Rectangle())
                .overlay(alignment: .top) {
                    Rectangle().fill(theme.hairline).frame(height: 0.5)
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(displayedTotal > 0 ? "查看全部 \(displayedTotal) 条评论" : "查看全部评论")
        }
    }

    private var emptyCommentRow: some View {
        HStack(spacing: 10) {
            ReaderMyAvatar(size: 30)
            HStack(spacing: 0) {
                Button { onWrite(false) } label: {
                    Text("还没有评论，友善地说点什么…")
                        .font(Typo.sans(13.5))
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                        .padding(.leading, 14)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("写评论")
                Button { onWrite(true) } label: {
                    Image(systemName: "face.smiling")
                        .font(.system(size: 18, weight: .light))
                        .frame(width: 42, height: 40)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("发表情")
            }
            .foregroundStyle(theme.secondary)
            .frame(height: 40)
            .background(theme.chipFill, in: Capsule())
        }
    }

    private var loadingPlaceholder: some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(0..<2, id: \.self) { _ in
                HStack(alignment: .top, spacing: 10) {
                    Circle()
                        .fill(theme.hairline.opacity(0.7))
                        .frame(width: 26, height: 26)
                    VStack(alignment: .leading, spacing: 7) {
                        RoundedRectangle(cornerRadius: 3)
                            .fill(theme.hairline.opacity(0.75))
                            .frame(width: 96, height: 11)
                        RoundedRectangle(cornerRadius: 3)
                            .fill(theme.hairline.opacity(0.55))
                            .frame(maxWidth: .infinity)
                            .frame(height: 12)
                        RoundedRectangle(cornerRadius: 3)
                            .fill(theme.hairline.opacity(0.45))
                            .frame(width: 190, height: 12)
                    }
                }
            }
        }
        .padding(.vertical, 12)
        .accessibilityHidden(true)
    }
}

private struct InlineTopCommentRow: View {
    var comment: Comment
    var theme: ReaderTheme
    var showsBottomDivider: Bool
    var onOpenAll: () -> Void

    @Environment(\.zhihu) private var zhihu
    @Environment(\.commentLikes) private var sharedLikes
    @State private var fallbackLikes = CommentLikeStore()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var likes: CommentLikeStore { sharedLikes ?? fallbackLikes }
    private var isLiked: Bool { likes.state(for: comment).liked }
    private var likeCount: Int { likes.state(for: comment).count }

    private var metaText: String {
        [comment.createdAt?.relativeZh, comment.ipInfo].compactMap { $0 }.joined(separator: " · ")
    }

    private var contentText: Text {
        if let name = comment.replyToName, !name.isEmpty {
            return Text("回复 ").foregroundColor(theme.secondary)
                + Text(name).fontWeight(.semibold).foregroundColor(theme.text)
                + Text("：").foregroundColor(theme.text)
                + ZhihuEmoji.text(comment.previewText, size: 17, links: comment.links)
        }
        return ZhihuEmoji.text(comment.previewText, size: 17, links: comment.links)
    }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            AvatarView(author: comment.author, size: 26)
                .padding(.top, 2)

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(comment.author.name)
                        .font(Typo.sans(13.5, weight: .semibold))
                        .foregroundStyle(theme.text)
                        .lineLimit(1)

                    if comment.isAuthor {
                        Text("作者")
                            .font(Typo.sans(10, weight: .semibold))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .foregroundStyle(theme.authorBadgeForeground)
                            .background(theme.authorBadgeBackground, in: RoundedRectangle(cornerRadius: 4))
                    }

                    if !metaText.isEmpty {
                        Text(metaText)
                            .font(Typo.sans(11.5))
                            .foregroundStyle(theme.secondary)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 4)

                    Button { likes.toggle(comment, using: zhihu) } label: {
                        HStack(spacing: 3) {
                            Image(systemName: isLiked ? "heart.fill" : "heart")
                                .font(.system(size: 12.5))
                                .symbolEffect(.bounce, value: reduceMotion ? false : isLiked)
                            if likeCount > 0 {
                                Text(likeCount.short)
                                    .font(Typo.sans(12))
                                    .monospacedDigit()
                                    .contentTransition(.numericText())
                                    .animation(Motion.anim(Motion.snappy, reduceMotion: reduceMotion), value: likeCount)
                            }
                        }
                        .foregroundStyle(isLiked ? theme.accent : theme.secondary)
                        .padding(.vertical, 4)
                        .hitTarget(44)
                    }
                    .buttonStyle(.plain)
                    .sensoryFeedback(.selection, trigger: isLiked)
                    .accessibilityLabel(isLiked ? "已赞，\(likeCount) 个赞" : "赞，\(likeCount) 个赞")
                }

                Button(action: onOpenAll) {
                    VStack(alignment: .leading, spacing: 5) {
                        contentText
                            .font(Typo.sans(14))
                            .foregroundStyle(theme.text)
                            .lineSpacing(4.5)
                            .lineLimit(4)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)

                        if comment.childCount > 0 || !comment.childPreview.isEmpty {
                            HStack(spacing: 2) {
                                Text("\(Swift.max(comment.childCount, comment.childPreview.count)) 条回复")
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 10, weight: .semibold))
                            }
                            .font(Typo.sans(12, weight: .medium))
                            .foregroundStyle(theme.secondary)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 12)
        .overlay(alignment: .bottom) {
            if showsBottomDivider {
                Rectangle().fill(theme.hairline).frame(height: 0.5)
            }
        }
    }
}

/// Full-bleed understated soft gradient paper transition for the next answer; the entire area opens it.
struct ReaderNextAnswerSection: View {
    var next: ReaderViewModel.NextAnswerState
    var answerTotal: Int?
    var typo: ReaderTypography
    var isLoadingNext: Bool
    var maxWidth: CGFloat? = nil
    var onNext: () -> Void

    var body: some View {
        switch next {
        case .available(let summary):
            tappableWash(summary: summary)
        case .failed:
            tappableWash(summary: nil)
        case .unknown, .none:
            EmptyView()
        }
    }

    private var totalLabel: String {
        if let answerTotal, answerTotal > 0 { return "下一篇回答 · 共 \(answerTotal) 个" }
        return "下一篇回答"
    }

    private func metaLine(for summary: AnswerSummary) -> String? {
        var parts: [String] = []
        if summary.voteCount > 0 { parts.append("\(summary.voteCount.compact) 赞同") }
        if summary.commentCount > 0 { parts.append("\(summary.commentCount.compact) 评论") }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private func tappableWash(summary: AnswerSummary?) -> some View {
        let theme = typo.theme
        return Button(action: onNext) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .center) {
                    Text(totalLabel)
                        .font(Typo.sans(11.5, weight: .medium))
                        .tracking(0.3)
                        .foregroundStyle(theme.secondary)
                    Spacer()
                    if isLoadingNext {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: "chevron.down.2")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(theme.secondary)
                    }
                }

                if let summary {
                    HStack(spacing: 7) {
                        AvatarView(author: summary.author, size: 20)
                        Text(summary.author.name)
                            .font(Typo.sans(13, weight: .semibold))
                            .foregroundStyle(theme.text.opacity(0.84))
                            .lineLimit(1)
                        if let meta = metaLine(for: summary) {
                            Text("· \(meta)")
                                .font(Typo.sans(11.5))
                                .foregroundStyle(theme.secondary)
                                .lineLimit(1)
                        }
                    }
                    .padding(.top, 10)
                    .opacity(0.88)

                    if let excerpt = ReaderEndSection.cleanedExcerpt(summary.excerpt) {
                        Text(excerpt)
                            .font(typo.font(15))
                            .foregroundStyle(theme.text.opacity(0.78))
                            .lineSpacing(5.5)
                            .lineLimit(3)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .mask(
                                LinearGradient(
                                    stops: [
                                        .init(color: .black, location: 0),
                                        .init(color: .black, location: 0.52),
                                        .init(color: .black.opacity(0.22), location: 1)
                                    ],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                            .padding(.top, 9)
                    }
                }

                HStack(spacing: 4) {
                    Text(summary == nil ? "点击加载下一篇回答" : "点击阅读这篇回答")
                    if !isLoadingNext {
                        Image(systemName: "chevron.down.2")
                            .font(.system(size: 10.5, weight: .medium))
                    }
                }
                .font(Typo.sans(12, weight: .medium))
                .foregroundStyle(theme.secondary.opacity(0.85))
                .padding(.top, 10)
            }
            .padding(.horizontal, 18)
            .centeredColumn(maxWidth: maxWidth)
            .padding(.top, 30)
            .padding(.bottom, 64)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                LinearGradient(
                    stops: [
                        .init(color: theme.background, location: 0),
                        .init(color: theme.washBackground, location: 0.26),
                        .init(color: theme.washBackground, location: 1)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(TactileCardButtonStyle())
        .disabled(isLoadingNext)
        .accessibilityLabel(summary.map { "\(totalLabel)，\($0.author.name)，点击阅读下一篇回答" } ?? totalLabel)
    }
}
