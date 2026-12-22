import SwiftUI

// The cards of the 我的 tab. Data and state live in `AccountView`; these only draw.

// MARK: - Profile

struct MeProfileBlock: View {
    var name: String
    var headline: String
    var ipInfo: String?
    var avatar: Author
    var followingCount: Int?
    var followerCount: Int?
    var voteupCount: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .bottom, spacing: 12) {
                AvatarView(author: avatar, size: 66)
                    .padding(3)
                    .background(Circle().fill(Palette.groupedBackground))
                VStack(alignment: .leading, spacing: 2) {
                    Text(name)
                        .font(Typo.title(5, weight: .bold))
                        .foregroundStyle(Palette.ink)
                        .lineLimit(1)
                    if !headline.isEmpty {
                        Text(headline)
                            .font(Typo.sans(12.5))
                            .foregroundStyle(Palette.secondary)
                            .lineLimit(1)
                    }
                    if let ipInfo, !ipInfo.isEmpty {
                        Text("IP 属地 \(ipInfo)")
                            .font(Typo.sans(12))
                            .foregroundStyle(Palette.secondary)
                            .lineLimit(1)
                    }
                }
                .padding(.bottom, 4)
                Spacer(minLength: 4)
                HStack(spacing: 2) {
                    Text("主页")
                    Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold))
                }
                .font(Typo.sans(12.5))
                .foregroundStyle(Palette.secondary)
                .padding(.bottom, 6)
            }
            HStack(spacing: 7) {
                stat(followingCount, "关注")
                dot
                stat(followerCount, "关注者")
                dot
                stat(voteupCount, "获赞")
                Spacer(minLength: 0)
            }
            .accessibilityElement(children: .combine)
        }
        .padding(.horizontal, Metrics.gutter)
        .contentShape(Rectangle())
    }

    private var dot: some View {
        Text("·").font(Typo.sans(13)).foregroundStyle(Palette.outline)
    }

    private func stat(_ value: Int?, _ label: String) -> some View {
        HStack(spacing: 4) {
            Text(MeFormat.count(value))
                .font(Typo.sans(14.5, weight: .bold).monospacedDigit())
                .foregroundStyle(Palette.ink)
            Text(label)
                .font(Typo.sans(12.5))
                .foregroundStyle(Palette.secondary)
        }
    }
}

// MARK: - 消息

struct MeMessagesCard: View {
    var center: MessageCenter?
    var isMarking: Bool
    var onMarkAllRead: () -> Void
    @Environment(\.openURL) private var openURL

    /// The two newest conversations (marketing inboxes stay in the full list).
    static func recentConversations(_ center: MessageCenter?, limit: Int = 2) -> [Conversation] {
        guard let center else { return [] }
        let live = center.conversations.filter { $0.kind != .marketing }
        let sorted = live.enumerated().sorted { a, b in
            switch (a.element.date, b.element.date) {
            case let (x?, y?): return x != y ? x > y : a.offset < b.offset
            case (_?, nil): return true
            case (nil, _?): return false
            case (nil, nil): return a.offset < b.offset
            }
        }
        return Array(sorted.map(\.element).prefix(limit))
    }

    var body: some View {
        let recent = Self.recentConversations(center)
        MeCard(title: "消息", trailing: {
            Button("全部已读", action: onMarkAllRead)
                .font(Typo.sans(12))
                .foregroundStyle(Palette.blue)
                .disabled(isMarking || center == nil)
                .buttonStyle(.plain)
                .padding(.horizontal, 10).padding(.vertical, 15)
                .contentShape(Rectangle())
                .padding(.horizontal, -10).padding(.vertical, -15)
        }, content: {
            HStack(alignment: .top, spacing: 0) {
                ForEach(MeFormat.tileCategories) { category in
                    MeCategoryTile(category: category, count: center?.unread[category] ?? 0)
                        .frame(maxWidth: .infinity)
                }
            }
            .padding(.horizontal, 6)
            .padding(.top, 14)
            .padding(.bottom, 12)

            ForEach(recent) { conversation in
                Palette.hairline.frame(height: 0.5).padding(.leading, 14)
                link(conversation) { MeConversationRow(conversation: conversation) }
            }

            Palette.hairline.frame(height: 0.5).padding(.leading, 14)
            AdaptiveRouteLink(route: .notifications) {
                HStack {
                    Text("全部私信与系统通知")
                        .font(Typo.sans(13))
                        .foregroundStyle(Palette.ink)
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Palette.tertiary)
                }
                .padding(.horizontal, 14)
                .frame(height: 42)
                .contentShape(Rectangle())
            }
        })
    }

    @ViewBuilder
    private func link<Label: View>(_ conversation: Conversation, @ViewBuilder label: () -> Label) -> some View {
        if !conversation.peerID.isEmpty {
            AdaptiveRouteLink(route: .conversation(peerID: conversation.peerID, name: conversation.peer.name)) { label() }
        } else if let url = conversation.link, url.scheme?.hasPrefix("http") == true {
            Button { openURL(url) } label: { label() }.buttonStyle(.plain)
        } else {
            label()
        }
    }
}

private struct MeCategoryTile: View {
    var category: NotificationCategory
    var count: Int
    @Environment(\.selectedDetailRoute) private var selectedDetailRoute

    private var highlighted: Bool { category == .comment || category == .like }
    private var label: String { MeFormat.tileLabel(category) }

    var body: some View {
        let route = Route.notificationCategory(category)
        let isSelected = selectedDetailRoute == route
        AdaptiveRouteLink(route: route) {
            VStack(spacing: 7) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12)
                        .fill(isSelected ? Palette.blueTint : (highlighted ? Palette.blueTint : Palette.chip))
                        .overlay {
                            if isSelected {
                                RoundedRectangle(cornerRadius: 12).strokeBorder(Palette.blue, lineWidth: 1.5)
                            }
                        }
                    Group {
                        if let glyph = category.actionGlyph {
                            ActionGlyph(kind: glyph, size: 22, lineWidth: 1.4)
                        } else {
                            Image(systemName: category.systemImage).font(.system(size: 18, weight: .regular))
                        }
                    }
                        .foregroundStyle(isSelected || highlighted ? Palette.blueText : Palette.body)
                }
                .frame(width: 40, height: 40)
                .overlay(alignment: .topTrailing) {
                    if count > 0 { badge }
                }
                Text(label)
                    .font(Typo.sans(11.5, weight: isSelected ? .semibold : .regular))
                    .foregroundStyle(isSelected ? Palette.blueText : Palette.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            .contentShape(Rectangle())
        }
        .accessibilityLabel(count > 0 ? "\(label)，\(count) 条未读" : label)
    }

    /// Sits outside the tile's top-right corner so it never covers the glyph.
    private var badge: some View {
        Text(count > 99 ? "99+" : "\(count)")
            .font(Typo.sans(10, weight: .semibold).monospacedDigit())
            .foregroundStyle(Palette.onBlue)
            .padding(.horizontal, 5)
            .frame(minWidth: 18, minHeight: 18)
            .background(Palette.blue, in: Capsule())
            .overlay(Capsule().strokeBorder(Palette.surface, lineWidth: 2))
            .fixedSize()
            .offset(x: 10, y: -9)
    }
}

private struct MeConversationRow: View {
    var conversation: Conversation

    var body: some View {
        HStack(spacing: 10) {
            AvatarView(author: conversation.peer, size: 36)
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(conversation.peer.name)
                        .font(Typo.sans(14, weight: .semibold))
                        .foregroundStyle(Palette.ink)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    if let date = conversation.date {
                        Text(MessagesTime.listStamp(date))
                            .font(Typo.meta)
                            .foregroundStyle(Palette.secondary)
                    }
                }
                HStack(spacing: 6) {
                    Text(conversation.lastMessage)
                        .font(Typo.sans(12.5))
                        .foregroundStyle(Palette.secondary)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    if conversation.unreadCount > 0 { MessagesUnreadDot(size: 7) }
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .contentShape(Rectangle())
    }
}

// MARK: - 我关注的

struct MeFollowingCard: View {
    var person: Person?

    private var columns: [(FollowingListKind, String, Int?)] {
        [
            (.people, "人", person?.followingCount),
            (.questions, "问题", person?.followingQuestionCount),
            (.topics, "话题", person?.followingTopicCount),
            (.collections, "收藏夹", person?.followingCollectionCount),
        ]
    }

    var body: some View {
        MeCard(title: "我关注的") {
            HStack(spacing: 0) {
                ForEach(columns, id: \.0) { kind, label, count in
                    AdaptiveRouteLink(route: .following(kind)) {
                        VStack(spacing: 3) {
                            Text(MeFormat.count(count))
                                .font(Typo.sans(19, weight: .bold).monospacedDigit())
                                .foregroundStyle(Palette.ink)
                            Text(label)
                                .font(Typo.sans(11.5))
                                .foregroundStyle(Palette.secondary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .contentShape(Rectangle())
                    }
                    .accessibilityLabel("关注的\(label)，\(MeFormat.count(count))")
                }
            }
            .padding(.horizontal, 6)
            .padding(.top, 4)
            .padding(.bottom, 4)
        }
    }
}

// MARK: - Logged out

struct MeLoggedOutBlock: View {
    var onLogin: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ZStack {
                Circle().fill(Palette.chip)
                Image(systemName: "person.fill")
                    .font(.system(size: 28))
                    .foregroundStyle(Palette.tertiary)
            }
            .frame(width: 66, height: 66)
            .padding(3)
            .background(Circle().fill(Palette.groupedBackground))
            .accessibilityHidden(true)

            Text("登录知乎账号")
                .font(Typo.title(5, weight: .bold))
                .foregroundStyle(Palette.ink)
                .padding(.top, 8)
            Button(action: onLogin) {
                Text("登录")
                    .font(Typo.sans(15, weight: .semibold))
                    .foregroundStyle(Palette.onBlue)
                    .frame(maxWidth: .infinity)
                    .frame(height: 44)
                    .background(Palette.blue, in: RoundedRectangle(cornerRadius: 12))
            }
            .buttonStyle(.plain)
            .padding(.top, 18)
        }
        .padding(.horizontal, Metrics.gutter)
    }
}
