import SwiftUI

enum ReaderCoordinateSpace {
    static let content = "readerContent"
}

enum ReaderDateText {
    private static func formatter(_ format: String) -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = format
        return f
    }

    private static let monthDay = formatter("M 月 d 日")
    private static let fullDate = formatter("yyyy 年 M 月 d 日")
    private static let stamp = formatter("yyyy-MM-dd HH:mm")

    /// "10 月 28 日" this year, "2024 年 10 月 28 日" otherwise.
    static func short(_ date: Date) -> String {
        Calendar.current.isDate(date, equalTo: Date(), toGranularity: .year) ? monthDay.string(from: date) : fullDate.string(from: date)
    }

    static func stamped(_ date: Date) -> String { stamp.string(from: date) }

    /// "编辑于 2026-11-01 20:47 · IP 属地 北京" (or 发布于 when never edited); nil when there is nothing to say.
    /// Shared by the end of the article and the long-image footer.
    static func editStamp(for document: ReaderDocument) -> String? {
        var parts: [String] = []
        if let updated = document.updatedAt ?? document.createdAt {
            let verb = (document.updatedAt != nil && document.updatedAt != document.createdAt) ? "编辑于" : "发布于"
            parts.append("\(verb) \(stamped(updated))")
        }
        if let ip = document.ipInfo, !ip.isEmpty { parts.append("IP 属地 \(ip)") }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

/// What the header shows besides the document itself, loaded after it (all optional).
struct ReaderHeaderExtras {
    /// The answer's question: answers and followers.
    var questionStats: (answers: Int, followers: Int)?
    /// The author's profile, for follower / 获赞 counts.
    var profile: Person?
    /// nil while unknown or not followable (no button then).
    var isFollowing: Bool?
    var onFollow: (() -> Void)?
}

/// Title (+ the question's counts) and the author block at the top of the scrolling content.
struct ReaderHeaderView: View {
    var document: ReaderDocument
    var typo: ReaderTypography
    /// Told where the byline ends so the top bar can show the author chip once it scrolls away.
    var scroll: ReaderScrollModel?
    var extras = ReaderHeaderExtras()
    @Environment(\.readerExport) private var export
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let theme = typo.theme
        let titleSize = typo.size + 4
        VStack(alignment: .leading, spacing: 0) {
            if let hero = document.heroURL {
                Color.clear
                    .aspectRatio(16.0 / 10.0, contentMode: .fit)
                    .overlay { ReaderRemoteImage(url: hero, placeholder: theme.hairline.opacity(0.45)) }
                    .clipped()
                    .padding(.bottom, 14)
                    .accessibilityHidden(true)
            }

            title(titleSize: titleSize, theme: theme)
                .padding(.horizontal, 18)
                // Start clear of the top bar's fade so the title isn't washed out at rest.
                .padding(.top, document.heroURL == nil ? ReaderBarMetrics.titleTopInset : 0)

            if document.ref.kind == .answer {
                questionStats(theme: theme)
                    .padding(.horizontal, 18)
                    .padding(.top, 6)
            }

            byline(theme: theme)
                .padding(.horizontal, 18)
                .padding(.top, 14)
                .padding(.bottom, 16)
                .onGeometryChange(for: CGFloat.self) { proxy in
                    proxy.frame(in: .named(ReaderCoordinateSpace.content)).maxY - 14
                } action: { bottom in
                    scroll?.setBylineBottom(bottom)
                }
        }
    }

    @ViewBuilder
    private func title(titleSize: CGFloat, theme: ReaderTheme) -> some View {
        let text = Text(document.title)
            .font(typo.font(titleSize, bold: true))
            .foregroundStyle(theme.text)
            .lineSpacing(Swift.max(0, titleSize * 1.42 - FontManager.shared.uiFont(typo.family, size: titleSize, bold: true).lineHeight))
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityAddTraits(.isHeader)
        if export == nil, document.ref.kind == .answer, let questionID = document.questionID {
            NavigationLink(value: Route.question(id: questionID)) { text }
                .buttonStyle(.plain)
                .accessibilityHint("查看问题")
        } else {
            text
        }
    }

    /// "248 个回答 · 405 个关注 ›" — the space is kept while it loads so the page doesn't jump.
    @ViewBuilder
    private func questionStats(theme: ReaderTheme) -> some View {
        let stats = extras.questionStats
        let label = HStack(spacing: 3) {
            Text(stats.map { "\($0.answers.compact) 个回答 · \($0.followers.compact) 个关注" } ?? "— 个回答 · — 个关注")
            if export == nil { Image(systemName: "chevron.right").font(.system(size: 9.5, weight: .semibold)) }
        }
        .font(Typo.sans(12.5))
        .foregroundStyle(theme.secondary)
        .opacity(stats == nil ? 0 : 1)
        .animation(Motion.anim(Motion.quickFade, reduceMotion: reduceMotion), value: stats == nil)
        if export == nil, let questionID = document.questionID {
            NavigationLink(value: Route.question(id: questionID)) { label }
                .buttonStyle(.plain)
                .accessibilityHint("查看问题")
        } else {
            label
        }
    }

    @ViewBuilder
    private func byline(theme: ReaderTheme) -> some View {
        if let author = document.author {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .center, spacing: 10) {
                    authorLink(author) {
                        HStack(alignment: .center, spacing: 10) {
                            avatar(author, theme: theme)
                            authorText(author, theme: theme)
                        }
                    }
                    Spacer(minLength: 8)
                    if export == nil, let following = extras.isFollowing, let onFollow = extras.onFollow {
                        followButton(following, theme: theme, action: onFollow)
                    }
                }
                Text(meta)
                    .font(Typo.sans(11.5))
                    .foregroundStyle(theme.secondary)
                    .lineLimit(1)
            }
        } else {
            Text("知乎日报 · 约 \(document.minutes) 分钟")
                .font(Typo.sans(11.5))
                .foregroundStyle(theme.secondary)
        }
    }

    /// "22 人赞同了该回答 · 10 月 28 日 · 约 7 分钟 · 专栏名"
    private var meta: String {
        let votes = document.voteCount > 0
            ? "\(document.voteCount.compact) 人赞同了该\(document.ref.kind == .article ? "文章" : "回答")" : nil
        return [votes, document.createdAt.map(ReaderDateText.short), "约 \(document.minutes) 分钟", document.columnID == nil ? document.columnTitle : nil]
            .compactMap { $0 }
            .filter { !$0.isEmpty }
            .joined(separator: " · ")
    }

    @ViewBuilder
    private func authorLink<Content: View>(_ author: Author, @ViewBuilder content: () -> Content) -> some View {
        if export == nil, !author.urlToken.isEmpty {
            NavigationLink(value: Route.person(urlToken: author.urlToken)) { content() }
                .buttonStyle(.plain)
                .accessibilityLabel("作者 \(author.name)")
        } else {
            content()
        }
    }

    /// Name (+ 盐选 crown), the badge line ("…话题下的优秀答主") or headline, then follower / 获赞 counts.
    private func authorText(_ author: Author, theme: ReaderTheme) -> some View {
        let secondLine = (author.badgeTitle?.isEmpty == false ? author.badgeTitle : nil) ?? author.headline
        return VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
                Text(author.name)
                    .font(Typo.sans(15, weight: .semibold))
                    .foregroundStyle(theme.text)
                    .lineLimit(1)
                if export == nil, let url = (theme.isDark ? author.vipNightIconURL : nil) ?? author.vipIconURL {
                    ZhihuImage(url: url, contentMode: .fit)
                        .frame(width: 16, height: 16)
                        .accessibilityLabel("盐选会员")
                }
            }
            if !secondLine.isEmpty {
                Text(secondLine)
                    .font(Typo.sans(12.5))
                    .foregroundStyle(theme.secondary)
                    .lineLimit(1)
            }
            if export == nil, !author.urlToken.isEmpty {
                ZStack(alignment: .leading) {
                    Text(" ")
                        .font(Typo.sans(11.5))
                        .opacity(0)
                        .accessibilityHidden(true)
                    if let profile = extras.profile, profile.followerCount > 0 || profile.voteupCount > 0 {
                        Text("\(profile.followerCount.compact) 关注者 · \(profile.voteupCount.compact) 获赞")
                            .font(Typo.sans(11.5))
                            .foregroundStyle(theme.secondary)
                            .lineLimit(1)
                            .transition(.opacity)
                    }
                }
            }
        }
        .animation(Motion.anim(Motion.quickFade, reduceMotion: reduceMotion), value: extras.profile?.id)
    }

    private func followButton(_ following: Bool, theme: ReaderTheme, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(following ? "已关注" : "+ 关注")
                .font(Typo.sans(13, weight: following ? .regular : .semibold))
                .foregroundStyle(following ? theme.secondary : theme.accent)
                .padding(.horizontal, 14)
                .frame(height: 30)
                .background(following ? theme.hairline.opacity(0.6) : theme.accent.opacity(theme.isDark ? 0.16 : 0.1), in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(following ? "已关注，点按取消关注" : "关注作者")
    }

    /// 40pt avatar with the badge icon (优秀答主, 认证 …) tucked into its lower-right corner.
    /// Exported images are drawn synchronously, so the avatar bitmap comes from the export context.
    @ViewBuilder
    private func avatar(_ author: Author, theme: ReaderTheme) -> some View {
        let size: CGFloat = 40
        if let export {
            AvatarView(author: Author(id: author.id, urlToken: author.urlToken, name: author.name), size: size)
                .overlay {
                    if let url = author.avatarURL, let bitmap = export.images[url] {
                        Image(uiImage: bitmap).resizable().scaledToFill().frame(width: size, height: size).clipShape(Circle())
                    }
                }
        } else {
            AvatarView(author: author, size: size)
                .overlay(alignment: .bottomTrailing) {
                    if let url = (theme.isDark ? author.badgeNightIconURL : nil) ?? author.badgeIconURL {
                        ZhihuImage(url: url, contentMode: .fit)
                            .frame(width: 15, height: 15)
                            .background(Circle().fill(theme.background).padding(-1.5))
                            .offset(x: 2, y: 2)
                            .accessibilityLabel(author.badgeTitle ?? "认证徽章")
                    }
                }
        }
    }
}

/// "编辑于 …" and a way into the rest of the question.
struct ReaderFooterView: View {
    var document: ReaderDocument
    var theme: ReaderTheme
    @Environment(\.readerExport) private var export

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Rectangle().fill(theme.hairline).frame(height: 1)
            if let stamp {
                Text(stamp)
                    .font(.system(size: 11))
                    .foregroundStyle(theme.secondary)
            }
            if export == nil, document.ref.kind == .answer, let questionID = document.questionID {
                NavigationLink(value: Route.question(id: questionID)) {
                    HStack(spacing: 4) {
                        Text("查看问题的全部回答")
                        Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold))
                    }
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(theme.accent)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 18)
        .padding(.top, 18)
    }

    private var stamp: String? { ReaderDateText.editStamp(for: document) }
}

/// Placeholder shown while the first load is in flight.
struct ReaderSkeletonView: View {
    var theme: ReaderTheme

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            bar(width: 0.82, height: 20)
            bar(width: 0.55, height: 20)
            HStack(spacing: 8) {
                Circle().fill(fill).frame(width: 22, height: 22)
                bar(width: 0.35, height: 12)
            }
            .padding(.vertical, 6)
            ForEach(0..<9, id: \.self) { index in
                bar(width: index % 4 == 3 ? 0.6 : 1, height: 13)
            }
        }
        .padding(.horizontal, 18)
        .padding(.top, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .shimmerPulse()
        .accessibilityElement()
        .accessibilityLabel("加载中")
    }

    private var fill: Color { theme.hairline.opacity(0.8) }

    private func bar(width: CGFloat, height: CGFloat) -> some View {
        GeometryReader { proxy in
            RoundedRectangle(cornerRadius: 3).fill(fill).frame(width: proxy.size.width * width, height: height)
        }
        .frame(height: height)
    }
}
