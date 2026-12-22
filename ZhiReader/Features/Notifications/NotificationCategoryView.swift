import SwiftUI

/// One category timeline (评论与@, 赞同与喜欢, 收藏, 新增关注, 邀请回答), by content or by time.
struct NotificationCategoryView: View {
    var category: NotificationCategory

    var body: some View {
        MessagesEnv { service in MessagesCategoryContent(category: category, service: service) }
    }
}

private enum MessagesCategoryMode: Hashable {
    case content, time
}

/// Events about the same target, collapsed into one card.
private struct MessagesEventGroup: Identifiable {
    var id: String
    var target: NotificationTarget?
    var events: [NotificationEvent]

    /// Derived values, computed once per group by `finalize()` (cards read them several times per render).
    private(set) var isUnread = false
    private(set) var latest: Date?
    /// Distinct people, newest event first.
    private(set) var actors: [Author] = []
    private(set) var totalPeople = 0

    mutating func finalize() {
        isUnread = events.contains { $0.isUnread }
        latest = events.compactMap(\.date).max()
        var seen = Set<String>()
        actors = events.flatMap(\.actors).filter { seen.insert($0.urlToken.isEmpty ? $0.name : $0.urlToken).inserted }
        totalPeople = max(actors.count, events.reduce(0) { $0 + $1.actorCount })
    }

    static func groups(from events: [NotificationEvent]) -> [MessagesEventGroup] {
        var result: [MessagesEventGroup] = []
        var index: [String: Int] = [:]
        for event in events {
            // Events without a target (rare outside 新增关注) stay on their own.
            let key = event.target?.key ?? "event-\(event.id)"
            if let existing = index[key] {
                result[existing].events.append(event)
            } else {
                index[key] = result.count
                result.append(MessagesEventGroup(id: key, target: event.target, events: [event]))
            }
        }
        for offset in result.indices { result[offset].finalize() }
        return result
    }
}

/// Grouping result remembered per `PagedLoader.revision`, so scrolling and expanding don't regroup.
private final class MessagesGroupCache {
    private var revision = -1
    private var cached: [MessagesEventGroup] = []

    func groups(for items: [NotificationEvent], revision: Int) -> [MessagesEventGroup] {
        if revision != self.revision {
            cached = MessagesEventGroup.groups(from: items)
            self.revision = revision
        }
        return cached
    }
}

private struct MessagesCategoryContent: View {
    let category: NotificationCategory
    let service: any ZhihuService

    @State private var loader: PagedLoader<NotificationEvent>
    @State private var mode: MessagesCategoryMode = .content
    @State private var expanded: Set<String> = []
    @State private var markedRead = false
    @State private var groupCache = MessagesGroupCache()

    init(category: NotificationCategory, service: any ZhihuService) {
        self.category = category
        self.service = service
        _loader = State(initialValue: PagedLoader { next in
            try await service.notificationEvents(category: category, next: next)
        })
    }

    var body: some View {
        VStack(spacing: 0) {
            if category != .follow {
                HStack {
                    UnderlineTabs(options: [(MessagesCategoryMode.content, "按内容"), (MessagesCategoryMode.time, "按时间")], selection: $mode)
                    Spacer()
                }
                .padding(.horizontal, Metrics.gutter)
                .padding(.top, 2)
                .padding(.bottom, 8)
            }
            Palette.hairline.frame(height: 1)
            ScrollView {
                LazyVStack(spacing: 0) {
                    if category == .follow {
                        followList
                    } else if mode == .content {
                        groupedList
                    } else {
                        timeList
                    }
                    PagingFooter(loader: loader)
                }
                .padding(.horizontal, Metrics.gutter)
            }
            .refreshable { await loader.refresh() }
            .overlay { MessagesStateOverlay(loader: loader, emptyTitle: "暂无\(category.label)") }
        }
        .background(Palette.background)
        .navigationTitle(category.label)
        .navigationBarTitleDisplayMode(.inline)
        .task {
            await loader.loadFirst()
            markReadOnce()
        }
    }

    /// Opening a category clears its badge (the official app does the same). Unstructured so leaving the
    /// screen does not cancel the request; the dots on screen keep the state from before.
    private func markReadOnce() {
        // A cancelled first load leaves no error and no items; that is not "the user saw the list".
        guard !markedRead, loader.error == nil, !loader.items.isEmpty, !Task.isCancelled else { return }
        markedRead = true
        let service = service, category = category
        Task { try? await service.markNotificationsRead(category: category) }
    }

    // MARK: 按内容

    @ViewBuilder private var groupedList: some View {
        let groups = groupCache.groups(for: loader.items, revision: loader.revision)
        let tailIDs = Set(groups.suffix(3).map(\.id))
        ForEach(groups) { group in
            MessagesGroupCard(group: group, isExpanded: expanded.contains(group.id)) {
                withAnimation(.easeInOut(duration: 0.2)) {
                    if expanded.contains(group.id) { expanded.remove(group.id) } else { expanded.insert(group.id) }
                }
            }
            .onAppear {
                if tailIDs.contains(group.id), let last = loader.items.last { loader.loadMoreIfNeeded(after: last) }
            }
        }
    }

    // MARK: 按时间

    @ViewBuilder private var timeList: some View {
        ForEach(loader.items) { event in
            MessagesEventRow(event: event)
                .onAppear { loader.loadMoreIfNeeded(after: event) }
        }
    }

    // MARK: 新增关注

    @ViewBuilder private var followList: some View {
        if !loader.items.isEmpty {
            Text("新增关注")
                .font(.system(size: 11, weight: .semibold)).tracking(1)
                .foregroundStyle(Palette.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 12).padding(.bottom, 4)
                .accessibilityAddTraits(.isHeader)
        }
        ForEach(loader.items) { event in
            MessagesFollowRow(event: event)
                .onAppear { loader.loadMoreIfNeeded(after: event) }
        }
    }
}

// MARK: - 按内容 card

private struct MessagesGroupCard: View {
    var group: MessagesEventGroup
    var isExpanded: Bool
    var toggle: () -> Void

    private var label: String { group.target?.kindLabel ?? "" }

    private var titleText: String {
        guard let target = group.target, !target.title.isEmpty else {
            return group.events.first.map { MessagesText.verb($0.action, label: "") } ?? ""
        }
        return label == "评论" ? "“\(target.title)”" : target.title
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .top, spacing: 8) {
                if !label.isEmpty {
                    Text(label)
                        .font(.system(size: 10))
                        .padding(.horizontal, 4)
                        .frame(height: 15)
                        .overlay(RoundedRectangle(cornerRadius: 3).stroke(Palette.outline))
                        .foregroundStyle(Palette.secondary)
                        .padding(.top, 2)
                }
                title
                if group.isUnread { MessagesUnreadDot().padding(.top, 7) }
            }
            Button(action: toggle) {
                HStack(spacing: 8) {
                    MessagesAvatarStack(authors: group.actors)
                    summary
                        .font(Typo.body(-1))
                        .foregroundStyle(Palette.ink)
                        .lineLimit(1)
                        .padding(.leading, group.actors.isEmpty ? 0 : 6)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if let date = group.latest {
                        Text(date.relativeZh).font(Typo.meta).foregroundStyle(Palette.secondary).lineLimit(1).fixedSize()
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(summaryPlain)，\(isExpanded ? "收起" : "展开")明细")
            .accessibilityValue(isExpanded ? "已展开" : "已收起")
            if isExpanded {
                MessagesGroupDetail(events: group.events)
            }
        }
        .padding(.top, 12)
        .padding(.bottom, 11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .bottom) { Palette.hairline.frame(height: 1) }
        .contentShape(Rectangle())
        // Taps elsewhere on the card also toggle; VoiceOver uses the summary button above.
        .onTapGesture(perform: toggle)
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder private var title: some View {
        let text = Text(titleText)
            .font(Typo.rowTitle)
            .foregroundStyle(Palette.ink)
            .lineLimit(2)
            .multilineTextAlignment(.leading)
        if let ref = group.target?.ref, let route = Route.open(ref) {
            NavigationLink(value: route) { text.frame(maxWidth: .infinity, alignment: .leading) }
                .buttonStyle(.plain)
        } else if let ref = group.target?.ref, ZhihuAppOpener.canOpenExternally(ref: ref) {
            Button { ZhihuAppOpener.open(ref: ref) } label: { text.frame(maxWidth: .infinity, alignment: .leading) }
                .buttonStyle(.plain)
        } else {
            text.frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// "纸上谈兵、Moss" + " 等 12 人 赞同了"
    private var summaryParts: (who: String, rest: String) {
        let names = group.actors.prefix(2).map(\.name).filter { !$0.isEmpty }
        let who = names.isEmpty ? "有人" : names.joined(separator: "、")
        let verb = MessagesText.verb(group.events.first?.action ?? "", label: label)
        var rest = ""
        if group.totalPeople > max(names.count, 1) { rest += " 等 \(group.totalPeople) 人" }
        if !verb.isEmpty { rest += " \(verb)" }
        return (who, rest)
    }

    private var summaryPlain: String { summaryParts.who + summaryParts.rest }

    private var summary: Text {
        let parts = summaryParts
        return Text(parts.who).fontWeight(.semibold) + Text(parts.rest)
    }
}

/// The inline list under an expanded card: each actor + action + time, with the quoted comment.
private struct MessagesGroupDetail: View {
    var events: [NotificationEvent]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(events) { event in
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 8) {
                        MessagesActorLink(actor: event.actors.first) {
                            HStack(spacing: 8) {
                                AvatarView(author: event.actors.first ?? .anonymous, size: 18)
                                Text(MessagesText.actorName(event)).fontWeight(.semibold).foregroundStyle(Palette.ink)
                            }
                        }
                        Text(event.action).foregroundStyle(Palette.secondary).lineLimit(1)
                        Spacer(minLength: 0)
                        if let date = event.date {
                            Text(date.relativeZh).font(Typo.meta).foregroundStyle(Palette.secondary).lineLimit(1)
                        }
                    }
                    .font(Typo.body(-1))
                    if let quote = event.quote {
                        Text(quote)
                            .font(Typo.body(-1.5))
                            .foregroundStyle(Palette.body)
                            .lineLimit(3)
                            .padding(.leading, 26)
                    }
                }
            }
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.chip, in: RoundedRectangle(cornerRadius: 8))
        .padding(.leading, 2)
    }
}

/// Wraps the label in a link to the person's profile when we know who they are.
private struct MessagesActorLink<Label: View>: View {
    var actor: Author?
    @ViewBuilder var label: () -> Label

    var body: some View {
        if let token = MessagesText.personToken(actor) {
            NavigationLink(value: Route.person(urlToken: token)) { label() }.buttonStyle(.plain)
        } else {
            label()
        }
    }
}

// MARK: - 按时间 row

private struct MessagesEventRow: View {
    var event: NotificationEvent

    var body: some View {
        let content = HStack(alignment: .top, spacing: 10) {
            AvatarView(author: event.actors.first ?? .anonymous, size: 28)
            VStack(alignment: .leading, spacing: 3) {
                Text("\(Text(MessagesText.actorSummary(event)).fontWeight(.semibold)) \(event.action)")
                    .font(Typo.body(-0.5))
                    .foregroundStyle(Palette.ink)
                    .multilineTextAlignment(.leading)
                if let quote = event.quote {
                    Text(quote)
                        .font(Typo.body(-1))
                        .foregroundStyle(Palette.body)
                        .lineLimit(3)
                        .multilineTextAlignment(.leading)
                }
                if let target = event.target, !target.title.isEmpty {
                    Text(target.title)
                        .font(Typo.body(-0.5))
                        .foregroundStyle(Palette.secondary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
                if let date = event.date {
                    Text(date.relativeZh).font(Typo.meta).foregroundStyle(Palette.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if event.isUnread { MessagesUnreadDot().padding(.top, 6) }
        }
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .bottom) { Palette.hairline.frame(height: 1) }
        .contentShape(Rectangle())

        if let ref = event.target?.ref, let route = Route.open(ref) {
            NavigationLink(value: route) { content }.buttonStyle(.plain)
        } else if let ref = event.target?.ref, ZhihuAppOpener.canOpenExternally(ref: ref) {
            Button { ZhihuAppOpener.open(ref: ref) } label: { content }.buttonStyle(.plain)
        } else {
            content
        }
    }
}

// MARK: - 新增关注 row

private struct MessagesFollowRow: View {
    var event: NotificationEvent

    var body: some View {
        let actor = event.actors.first
        let content = HStack(spacing: 10) {
            AvatarView(author: actor ?? .anonymous, size: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text(MessagesText.actorSummary(event))
                    .font(Typo.body(1)).fontWeight(.semibold)
                    .foregroundStyle(Palette.ink)
                    .lineLimit(1)
                HStack(spacing: 6) {
                    Text(event.action.isEmpty ? "关注了你" : event.action)
                    if let date = event.date { Text(date.relativeZh) }
                }
                .font(Typo.meta)
                .foregroundStyle(Palette.secondary)
            }
            Spacer(minLength: 0)
            if event.isUnread { MessagesUnreadDot() }
        }
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .bottom) { Palette.hairline.frame(height: 1) }
        .contentShape(Rectangle())

        if let token = MessagesText.personToken(actor) {
            NavigationLink(value: Route.person(urlToken: token)) { content }.buttonStyle(.plain)
        } else {
            content
        }
    }
}

// MARK: - Text helpers

private enum MessagesText {
    /// "赞同了你的回答" -> "赞同了" (comments keep their object: "赞了你的评论").
    static func verb(_ action: String, label: String) -> String {
        guard label != "评论", !action.isEmpty else { return action }
        return action.replacingOccurrences(of: "你的(回答|文章|想法|问题|视频)$", with: "", options: .regularExpression)
    }

    /// First actor's name, plus "等 N 人" for aggregated events.
    static func actorSummary(_ event: NotificationEvent) -> String {
        let names = event.actors.prefix(2).map(\.name).filter { !$0.isEmpty }
        var text = names.isEmpty ? "有人" : names.joined(separator: "、")
        if event.actorCount > max(names.count, 1) { text += " 等 \(event.actorCount) 人" }
        return text
    }

    static func actorName(_ event: NotificationEvent) -> String {
        let name = event.actors.first?.name ?? ""
        let base = name.isEmpty ? "有人" : name
        return event.actorCount > 1 ? "\(base) 等 \(event.actorCount) 人" : base
    }

    /// Route.person accepts a url_token or a 32-hex member id.
    static func personToken(_ author: Author?) -> String? {
        guard let author else { return nil }
        if !author.urlToken.isEmpty { return author.urlToken }
        return author.id != "0" && !author.id.isEmpty ? author.id : nil
    }
}
