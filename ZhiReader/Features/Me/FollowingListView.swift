import SwiftUI

/// 我关注的 lists: 人 / 问题 / 话题 / 收藏夹, each a paged list in the app's list style.
struct FollowingListView: View {
    var kind: FollowingListKind

    var body: some View {
        LibraryEnv { zhihu, _ in
            switch kind {
            case .people: FollowingPeopleList(service: zhihu)
            case .questions: FollowingQuestionsList(service: zhihu)
            case .topics: FollowingTopicsList(service: zhihu)
            case .collections: FollowingCollectionsList(service: zhihu)
            }
        }
    }
}

extension FollowingListKind {
    var title: String {
        switch self {
        case .people: "我关注的人"
        case .questions: "我关注的问题"
        case .topics: "我关注的话题"
        case .collections: "我关注的收藏夹"
        }
    }
}

/// Plain list scaffolding shared by the three row-based lists.
private struct FollowingRowsList<Item: Identifiable, Row: View>: View {
    var loader: PagedLoader<Item>
    var kind: FollowingListKind
    var emptyTitle: String
    @ViewBuilder var row: (Item) -> Row

    var body: some View {
        List {
            ForEach(loader.items) { item in
                row(item)
                    .contentRow()
                    .onAppear { loader.loadMoreIfNeeded(after: item) }
            }
            if !loader.items.isEmpty {
                PagingFooter(loader: loader)
                    .listRowInsets(EdgeInsets())
            }
        }
        .contentListStyle()
        .background(Palette.background)
        .overlay { LibraryStateOverlay(loader: loader, emptyTitle: emptyTitle) }
        .refreshable { await loader.refresh() }
        .task { await loader.loadFirst() }
        .navigationTitle(kind.title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - 人

private struct FollowingPeopleList: View {
    @State private var loader: PagedLoader<Person>

    init(service: any ZhihuService) {
        _loader = State(initialValue: PagedLoader { next in try await service.followingPeople(next: next) })
    }

    var body: some View {
        FollowingRowsList(loader: loader, kind: .people, emptyTitle: "还没有关注的人") { person in
            FollowingPersonRow(person: person)
                .libraryLink(person.urlToken.isEmpty ? nil : .person(urlToken: person.urlToken))
        }
    }
}

struct FollowingPersonRow: View {
    var person: Person

    var body: some View {
        HStack(spacing: 11) {
            AvatarView(author: Author(id: person.id, urlToken: person.urlToken, name: person.name,
                                      headline: person.headline, avatarURL: person.avatarURL), size: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text(person.name)
                    .font(Typo.sans(14.5, weight: .semibold))
                    .foregroundStyle(Palette.ink)
                    .lineLimit(1)
                if !person.headline.isEmpty {
                    Text(person.headline)
                        .font(Typo.meta)
                        .foregroundStyle(Palette.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Palette.tertiary)
        }
        .padding(.vertical, 10)
        .contentShape(Rectangle())
    }
}

// MARK: - 问题

private struct FollowingQuestionsList: View {
    @State private var loader: PagedLoader<FeedItem>

    init(service: any ZhihuService) {
        _loader = State(initialValue: PagedLoader { next in try await service.followingQuestions(next: next) })
    }

    var body: some View {
        FollowingRowsList(loader: loader, kind: .questions, emptyTitle: "还没有关注的问题") { item in
            LibraryContentRow(item: item, showsAuthor: false)
        }
    }
}

// MARK: - 话题

private struct FollowingTopicsList: View {
    @State private var loader: PagedLoader<TopicDetail>

    init(service: any ZhihuService) {
        _loader = State(initialValue: PagedLoader { next in try await service.followingTopics(next: next) })
    }

    var body: some View {
        FollowingRowsList(loader: loader, kind: .topics, emptyTitle: "还没有关注的话题") { topic in
            FollowingTopicRow(topic: topic).libraryLink(.topic(id: topic.id))
        }
    }
}

struct FollowingTopicRow: View {
    var topic: TopicDetail

    private var detail: String {
        if !topic.intro.isEmpty { return topic.intro }
        return topic.followerCount > 0 ? "\(CountFormat.string(topic.followerCount)) 人关注" : ""
    }

    var body: some View {
        HStack(spacing: 11) {
            ZStack {
                RoundedRectangle(cornerRadius: 8).fill(libraryTone(topic.id))
                Text(String(topic.name.prefix(1)))
                    .font(Typo.rowTitle)
                    .foregroundStyle(Palette.avatarText)
                if let url = topic.avatarURL {
                    ZhihuImage(url: url).clipShape(RoundedRectangle(cornerRadius: 8))
                }
            }
            .frame(width: 40, height: 40)
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(topic.name)
                    .font(Typo.sans(14.5, weight: .semibold))
                    .foregroundStyle(Palette.ink)
                    .lineLimit(1)
                if !detail.isEmpty {
                    Text(detail)
                        .font(Typo.meta)
                        .foregroundStyle(Palette.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Palette.tertiary)
        }
        .padding(.vertical, 10)
        .contentShape(Rectangle())
    }
}

// MARK: - 收藏夹

private struct FollowingCollectionsList: View {
    @State private var loader: PagedLoader<CollectionFolder>
    @State private var previews: CollectionPreviewStore

    private let columns = [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]

    init(service: any ZhihuService) {
        _loader = State(initialValue: PagedLoader { next in try await service.followedCollections(next: next) })
        _previews = State(initialValue: CollectionPreviewStore { id, limit in
            try await service.collectionLatest(collectionID: id, limit: limit)
        })
    }

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                LazyVGrid(columns: columns, spacing: 10) {
                    ForEach(loader.items) { folder in
                        NavigationLink(value: Route.collection(id: folder.id, title: folder.title)) {
                            CollectionCoverCard(
                                folder: folder,
                                latest: previews.items(for: folder.id),
                                footerDetail: folder.creatorName ?? folder.updatedAt.map { CollectionsLayout.updatedLabel($0) }
                            )
                        }
                        .buttonStyle(.plain)
                        .onAppear {
                            if folder.itemCount > 0 { previews.ensure(folder.id) }
                            loader.loadMoreIfNeeded(after: folder)
                        }
                    }
                }
                if !loader.items.isEmpty { PagingFooter(loader: loader) }
            }
            .padding(.horizontal, Metrics.gutter)
            .padding(.top, 12)
            .padding(.bottom, 24)
        }
        .background(Palette.background)
        .overlay {
            LibraryStateOverlay(loader: loader, emptyTitle: "还没有关注的收藏夹")
        }
        .refreshable {
            previews.reset()
            await loader.refresh()
            // Cards that stayed on screen don't appear again, so ask for their previews here.
            previews.ensure(loader.items.prefix(12).filter { $0.itemCount > 0 }.map(\.id))
        }
        .task { await loader.loadFirst() }
        .navigationTitle(FollowingListKind.collections.title)
        .navigationBarTitleDisplayMode(.inline)
    }
}
