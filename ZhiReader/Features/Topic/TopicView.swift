import SwiftUI

/// A topic page: description, block toggle and the topic feed.
struct TopicView: View {
    var topicID: String

    var body: some View {
        LibraryEnv { zhihu, settings in TopicContent(topicID: topicID, service: zhihu, settings: settings) }
    }
}

private struct TopicContent: View {
    let topicID: String
    let service: any ZhihuService
    let settings: AppSettings

    @State private var topic: TopicDetail?
    @State private var topicError: Error?
    @State private var loader: PagedLoader<FeedItem>

    init(topicID: String, service: any ZhihuService, settings: AppSettings) {
        self.topicID = topicID
        self.service = service
        self.settings = settings
        _loader = State(initialValue: PagedLoader(filter: { settings.filter.allows($0) }) { next in
            try await service.topicFeed(id: topicID, next: next)
        })
    }

    private var isBlocked: Bool { settings.filter.blockedTopicIDs.contains(topicID) }

    var body: some View {
        Group {
            if let topic {
                List {
                    TopicHeader(topic: topic, isBlocked: isBlocked, onToggleBlock: toggleBlock)
                        .listRowInsets(EdgeInsets())
                        .listRowSeparator(.hidden)
                    ForEach(loader.items) { item in
                        LibraryContentRow(item: item)
                            .trackedRow(item.id)
                            .contentRow()
                            .onAppear { loader.loadMoreIfNeeded(after: item) }
                    }
                    LibraryInlineState(loader: loader, emptyText: "这个话题下暂无内容")
                    PagingFooter(loader: loader)
                        .listRowInsets(EdgeInsets())
                }
                .contentListStyle()
                .rememberingListPosition(key: "topic.\(topicID)", ids: loader.items.map(\.id), loader: loader)
                .refreshable {
                    await loadTopic()
                    await loader.refresh()
                }
            } else if let topicError {
                StateMessage(error: topicError) {
                    Task { await loadTopic() }
                }
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(Palette.background)
        .navigationBarTitleDisplayMode(.inline)
        .navigationTitle("话题")
        .task { if topic == nil { await loadTopic() } }
        .task { await loader.loadFirst() }
    }

    private func loadTopic() async {
        do {
            topic = try await service.topic(id: topicID)
            topicError = nil
        } catch is CancellationError {
        } catch {
            if topic == nil { topicError = error }
        }
    }

    private func toggleBlock() {
        if isBlocked {
            settings.filter.remove(.topic(id: topicID))
        } else {
            settings.filter.blockTopic(id: topicID, name: topic?.name)
        }
        Task { await loader.refresh() }
    }
}

private struct TopicHeader: View {
    var topic: TopicDetail
    var isBlocked: Bool
    var onToggleBlock: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10).fill(libraryTone(topic.id))
                    Text(String(topic.name.prefix(1)))
                        .font(Typo.title(6, weight: .semibold))
                        .foregroundStyle(Palette.avatarText)
                }
                .frame(width: 48, height: 48)
                .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(topic.name).font(Typo.screenTitle).foregroundStyle(Palette.ink)
                    Text("\(CountFormat.string(topic.followerCount)) 人关注 · \(CountFormat.string(topic.questionCount)) 个问题")
                        .font(Typo.meta).foregroundStyle(Palette.secondary)
                }
                Spacer(minLength: 0)
            }
            if !topic.intro.isEmpty {
                Text(topic.intro)
                    .font(Typo.body())
                    .foregroundStyle(Palette.body)
                    .lineSpacing(3)
            }
            HStack(spacing: 8) {
                Button(action: onToggleBlock) {
                    Text(isBlocked ? "取消屏蔽" : "屏蔽此话题")
                        .font(.system(size: 13, weight: isBlocked ? .semibold : .regular))
                        .frame(maxWidth: .infinity).frame(height: 34)
                        .foregroundStyle(Palette.ink)
                        .background(isBlocked ? Palette.chip : Palette.background, in: RoundedRectangle(cornerRadius: 8))
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Palette.outline))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, Metrics.gutter)
        .padding(.top, 8)
        .padding(.bottom, 12)
    }
}
