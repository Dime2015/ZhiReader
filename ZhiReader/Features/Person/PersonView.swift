import SwiftUI

/// The profile tabs, in Zhihu's order.
enum PersonTab: String, CaseIterable {
    case activity, answer, video, question, article, column, pin

    var label: String {
        switch self {
        case .activity: "动态"
        case .answer: "回答"
        case .video: "视频"
        case .question: "提问"
        case .article: "文章"
        case .column: "专栏"
        case .pin: "想法"
        }
    }

    func count(_ person: Person) -> Int? {
        switch self {
        case .activity: nil
        case .answer: person.answerCount
        case .video: person.videoCount
        case .question: person.questionCount
        case .article: person.articleCount
        case .column: person.columnCount
        case .pin: person.pinCount
        }
    }

    /// 动态 and 回答 always show; the rest only when the person has any.
    func isShown(for person: Person) -> Bool {
        self == .activity || self == .answer || (count(person) ?? 0) > 0
    }
}

/// A user's profile: stats, follow / block, and their 动态, 回答, 视频, 提问, 文章, 专栏 and 想法.
struct PersonView: View {
    var urlToken: String

    var body: some View {
        LibraryEnv { zhihu, _ in PersonContent(urlToken: urlToken, service: zhihu) }
    }
}

private struct PersonContent: View {
    let urlToken: String
    let service: any ZhihuService

    @Environment(AppSettings.self) private var settings
    @Environment(\.dismiss) private var dismiss
    @State private var person: Person?
    @State private var personError: Error?
    @State private var tab: PersonTab
    @State private var activities: PagedLoader<FeedItem>
    @State private var answers: PagedLoader<FeedItem>
    @State private var videos: PagedLoader<FeedItem>
    @State private var questions: PagedLoader<FeedItem>
    @State private var articles: PagedLoader<FeedItem>
    @State private var pins: PagedLoader<FeedItem>
    @State private var columns: PagedLoader<ColumnDetail>
    /// 回答 / 文章 order; newest first by default.
    @State private var sort: PersonContentSort = .created
    /// A follow / unfollow request is in flight (a second tap would race it).
    @State private var followBusy = false
    @State private var confirmUnfollow = false
    @State private var confirmBlock = false

    init(urlToken: String, service: any ZhihuService) {
        self.urlToken = urlToken
        self.service = service
        // The selected tab lives in view state only (persisting it per profile never got pruned).
        _tab = State(initialValue: .answer)
        _activities = State(initialValue: PagedLoader { next in try await service.personActivities(urlToken: urlToken, next: next) })
        _answers = State(initialValue: PagedLoader { next in try await service.personContent(urlToken: urlToken, kind: .answer, next: next) })
        _videos = State(initialValue: PagedLoader { next in try await service.personContent(urlToken: urlToken, kind: .video, next: next) })
        _questions = State(initialValue: PagedLoader { next in try await service.personContent(urlToken: urlToken, kind: .question, next: next) })
        _articles = State(initialValue: PagedLoader { next in try await service.personContent(urlToken: urlToken, kind: .article, next: next) })
        _pins = State(initialValue: PagedLoader { next in try await service.personContent(urlToken: urlToken, kind: .pin, next: next) })
        _columns = State(initialValue: PagedLoader { next in try await service.personColumns(urlToken: urlToken, next: next) })
    }

    /// The feed-style list behind every tab except 专栏.
    private var current: PagedLoader<FeedItem> {
        switch tab {
        case .activity: activities
        case .video: videos
        case .question: questions
        case .article: articles
        case .pin: pins
        case .answer, .column: answers
        }
    }

    private var isBlocked: Bool { settings.filter.blockedUserTokens.contains(urlToken) }
    /// Your own profile: no follow / block.
    private var isSelf: Bool {
        guard let mine = ZhihuSession.shared.me?.urlToken, !mine.isEmpty else { return false }
        return mine == urlToken
    }
    private var hasCover: Bool { person?.coverURL != nil }

    /// Status-bar height; the cover image extends behind it.
    private var topInset: CGFloat {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        return scene?.keyWindow?.safeAreaInsets.top ?? 50
    }

    private var moreMenu: some View {
        Menu {
            if !isSelf {
                Button(role: isBlocked ? nil : .destructive) {
                    if isBlocked { toggleBlock() } else { confirmBlock = true }
                } label: {
                    Label(isBlocked ? "取消屏蔽" : "屏蔽", systemImage: "nosign")
                }
            }
            if let url = URL(string: "https://www.zhihu.com/people/\(urlToken)") {
                ShareLink(item: url) { Label("分享", systemImage: "square.and.arrow.up") }
            }
        } label: {
            Image(systemName: "ellipsis").font(.system(size: 16))
        }
        .accessibilityLabel("更多")
    }

    var body: some View {
        Group {
            if let person {
                profileList(person)
            } else if let personError {
                StateMessage(error: personError) {
                    Task { await loadPerson() }
                }
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(Palette.background)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(hasCover ? .hidden : .visible, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { moreMenu }
        }
        .overlay(alignment: .top) {
            if hasCover { coverButtons }
        }
        .confirmationDialog("屏蔽 \(person?.name ?? "此用户")？", isPresented: $confirmBlock, titleVisibility: .visible) {
            Button("屏蔽", role: .destructive) { toggleBlock() }
            Button("取消", role: .cancel) {}
        }
        .confirmationDialog("取消关注 \(person?.name ?? "")？", isPresented: $confirmUnfollow, titleVisibility: .visible) {
            Button("取消关注", role: .destructive) { toggleFollow() }
            Button("取消", role: .cancel) {}
        }
        .task { if person == nil { await loadPerson() } }
        .task(id: tab) {
            if tab == .column { await columns.loadFirst() } else { await current.loadFirst() }
        }
    }

    /// Back / more buttons floating over the cover image.
    private var coverButtons: some View {
        HStack {
            Button { dismiss() } label: {
                Image(systemName: "chevron.left").font(.system(size: 16, weight: .semibold))
                    .frame(width: 34, height: 34)
                    .background(Palette.background.opacity(0.78), in: Circle())
                    .hitTarget()
            }
            .accessibilityLabel("返回")
            Spacer()
            moreMenu
                .frame(width: 34, height: 34)
                .background(Palette.background.opacity(0.78), in: Circle())
                .hitTarget()
        }
        .foregroundStyle(Palette.ink)
        .padding(.horizontal, 8)
        // The overlay already sits below the status bar (it keeps the safe area), so no extra inset here.
        .padding(.top, 5)
    }

    /// 按时间 / 按赞同 for the 回答 and 文章 tabs (both reload; 想法 has no order).
    private var sortMenu: some View {
        Menu {
            Picker("排序", selection: Binding(get: { sort }, set: { setSort($0) })) {
                ForEach(PersonContentSort.allCases, id: \.self) { option in
                    Text(option.label).tag(option)
                }
            }
        } label: {
            HStack(spacing: 3) {
                Image(systemName: "arrow.up.arrow.down").font(.system(size: 10.5, weight: .semibold))
                Text(sort.label)
            }
            .font(Typo.sans(12.5))
            .foregroundStyle(Palette.secondary)
            .frame(height: 34)
            .contentShape(Rectangle())
        }
        .accessibilityLabel("排序：\(sort.label)")
    }

    private func setSort(_ new: PersonContentSort) {
        guard new != sort else { return }
        sort = new
        let token = urlToken, service = service
        Task {
            await answers.replaceFetch { next in try await service.personContent(urlToken: token, kind: .answer, sort: new, next: next) }
        }
        Task {
            await articles.replaceFetch { next in try await service.personContent(urlToken: token, kind: .article, sort: new, next: next) }
        }
    }

    private func profileList(_ person: Person) -> some View {
        let scrollKey = (tab == .answer || tab == .article) && sort != .created
            ? "person.\(urlToken).\(tab.rawValue).\(sort.rawValue)"
            : "person.\(urlToken).\(tab.rawValue)"
        let protectedTopIDs: Set<String> = tab == .column
            ? Set(columns.items.prefix(2).map(\.id))
            : Set(current.items.prefix(2).map(\.id))
        return ScrollView {
            LazyVStack(spacing: 0) {
                VStack(spacing: 0) {
                    PersonHeader(person: person, isBlocked: isBlocked, isSelf: isSelf, followBusy: followBusy, coverHeight: topInset + 118,
                                 onFollow: { if person.isFollowing { confirmUnfollow = true } else { toggleFollow() } })
                    PersonTabBar(tabs: PersonTab.allCases.filter { $0.isShown(for: person) }, person: person, selection: $tab) {
                        if tab == .answer || tab == .article { sortMenu }
                    }
                    Rectangle().fill(Palette.hairline).frame(height: 0.5)
                }
                .id(homeTopAnchor)

                if tab == .column {
                    ForEach(columns.items) { column in
                        HomeRowLink(route: .column(id: column.id)) {
                            PersonColumnRow(column: column)
                        }
                        .onAppear { columns.loadMoreIfNeeded(after: column) }
                    }
                    LibraryInlineState(loader: columns, emptyText: "还没有专栏")
                    PagingFooter(loader: columns)
                } else {
                    ForEach(current.items) { item in
                        // 动态 rows say what the person did (赞同了回答…) and show the content's own author.
                        HomeRowLink(route: Route.open(item.ref), fallbackAction: item.externalFallbackAction) {
                            FeedRow(item: item, showsAuthor: tab == .activity)
                        }
                        .onAppear { current.loadMoreIfNeeded(after: item) }
                    }
                    LibraryInlineState(loader: current, emptyText: tab == .activity ? "还没有动态" : "还没有\(tab.label)")
                    PagingFooter(loader: current)
                }
            }
            .scrollTargetLayout()
        }
        .rememberingScrollPosition(key: scrollKey,
                                   protectedTopIDs: protectedTopIDs,
                                   load: { if tab == .column { await columns.loadFirst() } else { await current.loadFirst() } },
                                   ensure: { if tab == .column { await columns.loadUntil(id: $0) } else { await current.loadUntil(id: $0) } })
        .ignoresSafeArea(edges: person.coverURL != nil ? .top : [])
        // With a cover the list runs under the status bar, where the system spinner can't be seen.
        .coverRefreshable(active: person.coverURL != nil, top: 5) {
            await loadPerson()
            if tab == .column { await columns.refresh() } else { await current.refresh() }
        }
    }

    private func loadPerson() async {
        do {
            person = try await service.person(urlToken: urlToken)
            personError = nil
        } catch is CancellationError {
        } catch {
            if person == nil { personError = error }
        }
    }

    private func toggleFollow() {
        guard !followBusy, var updated = person else { return }
        let previous = updated.isFollowing
        let target = !previous
        updated.isFollowing = target
        person = updated
        followBusy = true
        Haptics.toggle()
        Task {
            defer { followBusy = false }
            do {
                try await service.followPerson(urlToken: urlToken, follow: target)
            } catch is CancellationError {
                person?.isFollowing = previous
            } catch {
                person?.isFollowing = previous
                ToastCenter.shared.show(error.userMessage, style: .error)
            }
        }
    }

    private func toggleBlock() {
        if isBlocked {
            settings.filter.blockedUserTokens.removeAll { $0 == urlToken }
        } else {
            settings.filter.blockedUserTokens.append(urlToken)
        }
    }
}

private struct PersonHeader: View {
    var person: Person
    var isBlocked: Bool
    var isSelf: Bool
    var followBusy: Bool
    var coverHeight: CGFloat
    var onFollow: () -> Void

    private var author: Author {
        Author(id: person.id, urlToken: person.urlToken, name: person.name,
               headline: person.headline, avatarURL: person.avatarURL)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let cover = person.coverURL {
                PersonCover(url: cover, height: coverHeight)
            }
            VStack(alignment: .leading, spacing: 10) {
                identity
                HStack(spacing: 4) {
                    stat("回答", CountFormat.string(person.answerCount))
                    stat("文章", CountFormat.string(person.articleCount))
                    stat("关注者", CountFormat.string(person.followerCount))
                    stat("获赞", CountFormat.string(person.voteupCount))
                }
                if !isSelf {
                Button(action: onFollow) {
                    Text(person.isFollowing ? "已关注" : "关注")
                        .font(.system(size: 13, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .frame(height: 34)
                        .foregroundStyle(person.isFollowing ? Palette.ink : Palette.onBlue)
                        .background(person.isFollowing ? Palette.background : Palette.blue, in: RoundedRectangle(cornerRadius: 8))
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(person.isFollowing ? Palette.outline : Palette.blue))
                }
                .buttonStyle(.plain)
                .disabled(followBusy)
                }
                if isBlocked && !isSelf {
                    Label("已屏蔽", systemImage: "nosign").font(Typo.meta).foregroundStyle(Palette.destructive)
                }
            }
            .padding(.horizontal, Metrics.gutter)
            .padding(.top, person.coverURL == nil ? 4 : 0)
            .padding(.bottom, 12)
        }
    }

    @ViewBuilder
    private var identity: some View {
        if person.coverURL != nil {
            HStack(alignment: .bottom, spacing: 12) {
                AvatarView(author: author, size: 54)
                    .padding(3)
                    .background(Circle().fill(Palette.background))
                    .shadow(color: .black.opacity(0.08), radius: 1.5, y: 1)
                VStack(alignment: .leading, spacing: 2) {
                    Text(person.name).font(Typo.screenTitle).foregroundStyle(Palette.ink).lineLimit(1)
                    if !person.headline.isEmpty {
                        Text(person.headline).font(.system(size: 12)).foregroundStyle(Palette.secondary).lineLimit(1)
                    }
                    PersonIPLine(ip: person.ipInfo)
                }
                .padding(.bottom, 4)
                Spacer(minLength: 0)
            }
            .padding(.top, -34)
        } else {
            HStack(spacing: 12) {
                AvatarView(author: author, size: 52)
                VStack(alignment: .leading, spacing: 3) {
                    Text(person.name).font(Typo.screenTitle).foregroundStyle(Palette.ink)
                    if !person.headline.isEmpty {
                        Text(person.headline).font(.system(size: 12)).foregroundStyle(Palette.secondary).lineLimit(2)
                    }
                    PersonIPLine(ip: person.ipInfo)
                }
                Spacer(minLength: 0)
            }
        }
    }

    private func stat(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(value).font(.system(size: 15, weight: .semibold).monospacedDigit()).foregroundStyle(Palette.ink)
            Text(label).font(.system(size: 11)).foregroundStyle(Palette.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// Profile header image: desaturated, lightly veiled, fading into the page background at the bottom.
private struct PersonCover: View {
    var url: URL
    var height: CGFloat
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Color(light: 0xC9D3DA, dark: 0x252A31)
            .frame(height: height)
            .overlay { ZhihuImage(url: url, maxPixel: 1200).saturation(0.6) }
            .overlay { Palette.background.opacity(scheme == .dark ? 0.35 : 0.15) }
            .overlay(alignment: .bottom) {
                LinearGradient(colors: [Palette.background.opacity(0), Palette.background], startPoint: .top, endPoint: .bottom)
                    .frame(height: height * 0.57)
            }
            .clipped()
            .accessibilityHidden(true)
    }
}

/// "IP 属地 上海" under the name, when Zhihu provides it.
private struct PersonIPLine: View {
    var ip: String?

    var body: some View {
        if let ip {
            Label("IP 属地 \(ip)", systemImage: "mappin.and.ellipse")
                .labelStyle(.titleAndIcon)
                .font(.system(size: 11.5))
                .foregroundStyle(Palette.secondary)
                .imageScale(.small)
        }
    }
}

/// Scrollable tab row with counts ("回答 1,530"), the selected one underlined; the sort menu sits at the end.
private struct PersonTabBar<Trailing: View>: View {
    var tabs: [PersonTab]
    var person: Person
    @Binding var selection: PersonTab
    @ViewBuilder var trailing: () -> Trailing
    @Namespace private var tabNS
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 18) {
                        ForEach(tabs, id: \.self) { tab in tabButton(tab).id(tab) }
                    }
                    .padding(.horizontal, Metrics.gutter)
                }
                .onAppear { proxy.scrollTo(selection, anchor: .center) }
                .onChange(of: selection) { _, new in
                    withAnimation(Motion.springOrFade(Motion.snappy, reduceMotion: reduceMotion)) {
                        proxy.scrollTo(new, anchor: .center)
                    }
                }
            }
            trailing()
                .padding(.trailing, Metrics.gutter)
                .padding(.leading, 6)
        }
        .buttonStyle(.plain)
    }

    private func select(_ tab: PersonTab) {
        guard selection != tab else { return }
        Haptics.selection()
        withAnimation(Motion.springOrFade(Motion.snappy, reduceMotion: reduceMotion)) {
            selection = tab
        }
    }

    private func tabButton(_ tab: PersonTab) -> some View {
        let selected = tab == selection
        // A tap gesture, not a Button: inside a List row's horizontal ScrollView a Button misses the first tap.
        return VStack(spacing: 5) {
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(tab.label)
                    .font(.system(size: 13.5, weight: selected ? .semibold : .regular))
                    .foregroundStyle(selected ? Palette.ink : Palette.secondary)
                if let count = tab.count(person), count > 0 {
                    Text(CountFormat.string(count))
                        .font(.system(size: 11).monospacedDigit())
                        .foregroundStyle(Palette.tertiary)
                }
            }
            ZStack {
                if selected {
                    Capsule()
                        .fill(Palette.blue)
                        .matchedGeometryEffect(id: "person-tab", in: tabNS)
                }
            }
            .frame(height: 2.5)
        }
            .fixedSize()
            .frame(height: 34, alignment: .bottom)
            .padding(.bottom, 3)
            .contentShape(Rectangle())
            .highPriorityGesture(TapGesture().onEnded { select(tab) })
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(tab.count(person).map { "\(tab.label) \($0)" } ?? tab.label)
            .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
            .accessibilityAction { select(tab) }
    }
}

/// One 专栏 on a profile: cover, title (付费 tag), counts and the intro.
private struct PersonColumnRow: View {
    var column: ColumnDetail

    private var meta: String {
        var parts = ["\(CountFormat.string(column.itemsCount)) 条内容"]
        if column.isPaid, column.purchaseCount > 0 { parts.append("\(CountFormat.string(column.purchaseCount)) 人付费订阅") }
        if !column.isPaid, column.followerCount > 0 { parts.append("\(CountFormat.string(column.followerCount)) 人关注") }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Group {
                if let url = column.imageURL { ZhihuImage(url: url) } else { libraryTone(column.id) }
            }
            .frame(width: 56, height: 56)
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    if column.isPaid {
                        Text("付费")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(Palette.blue)
                            .padding(.horizontal, 5).padding(.vertical, 1.5)
                            .background(Palette.blue.opacity(0.1), in: RoundedRectangle(cornerRadius: 3))
                    }
                    Text(column.title)
                        .font(Typo.rowTitle)
                        .foregroundStyle(Palette.ink)
                        .lineLimit(1)
                }
                Text(meta)
                    .font(CardStyle.footer)
                    .foregroundStyle(Palette.secondary)
                if !column.intro.isEmpty {
                    Text(column.intro)
                        .font(Typo.rowExcerpt)
                        .foregroundStyle(Palette.secondary)
                        .lineLimit(2)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 12)
        .contentShape(Rectangle())
    }
}
