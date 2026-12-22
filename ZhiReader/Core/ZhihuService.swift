import SwiftUI

/// Everything the UI can ask of Zhihu. `LiveZhihuService` (Networking/) implements it.
/// Pagination: pass `nil` for the first page, then the previous page's `next`.
protocol ZhihuService: AnyObject {
    // Account
    func me() async throws -> Me

    // Home channels
    func recommendFeed(next: URL?) async throws -> Page<FeedItem>
    func followFeed(next: URL?) async throws -> Page<FeedItem>
    func hotList() async throws -> [HotItem]
    func dailyLatest() async throws -> DailyDay
    func dailyBefore(date: String) async throws -> DailyDay
    func dailyStory(id: String) async throws -> DailyStoryDetail

    // Reading
    func answer(id: String) async throws -> AnswerDetail
    func article(id: String) async throws -> ArticleDetail
    /// Zhihu's paywall card for a paid answer / article: ownership, column and prices.
    func paidCard(for ref: ContentRef) async throws -> PaidCard?
    /// A 专栏 and its pieces (answers and articles, newest first).
    func column(id: String) async throws -> ColumnDetail
    func columnItems(id: String, next: URL?) async throws -> Page<FeedItem>
    /// A person's 动态 (answered, voted, published…) and the 专栏 they write.
    func personActivities(urlToken: String, next: URL?) async throws -> Page<FeedItem>
    func personColumns(urlToken: String, next: URL?) async throws -> Page<ColumnDetail>
    func question(id: String) async throws -> QuestionDetail
    func questionAnswers(questionID: String, sort: AnswerSort, next: URL?) async throws -> Page<AnswerSummary>
    func comments(for ref: ContentRef, sort: CommentSort, next: URL?) async throws -> Page<Comment>
    /// Posts a root comment (plain text; sticker codes like "[赞同]" are kept as text) and returns it.
    func postComment(on ref: ContentRef, text: String) async throws -> Comment
    /// A playable MP4 for an embedded video (lens id) inside an answer / article.
    func videoPlayURL(videoID: String, contentID: String, contentType: String) async throws -> URL
    /// 赞 / 取消赞 a comment.
    func setCommentLiked(_ commentID: String, liked: Bool) async throws

    // Writing (写回答)
    /// The signed-in user's own answer to the question, if they already wrote one.
    func myAnswerID(questionID: String) async throws -> String?
    /// Uploads a JPEG for use in an answer.
    func uploadImage(jpeg: Data, width: Int, height: Int) async throws -> UploadedImage
    /// Publishes a new answer from editor HTML with the editor's 设置 (comments, 转载, 创作声明); returns its id.
    func publishAnswer(questionID: String, html: String, settings: AnswerSettings) async throws -> String
    func childComments(rootID: String, next: URL?) async throws -> Page<Comment>
    func pin(id: String) async throws -> PinDetail

    // Discovery & people
    func search(query: String, type: SearchType, sort: SearchSort, time: SearchTime, next: URL?) async throws -> Page<SearchResult>
    func person(urlToken: String) async throws -> Person
    /// A member's answers / articles / pins. `sort` applies to answers and articles.
    func personContent(urlToken: String, kind: ContentKind, sort: PersonContentSort, next: URL?) async throws -> Page<FeedItem>
    func topic(id: String) async throws -> TopicDetail
    func topicFeed(id: String, next: URL?) async throws -> Page<FeedItem>

    // 我关注的 (the signed-in user's follows)
    func followingPeople(next: URL?) async throws -> Page<Person>
    /// Questions as `FeedItem`s of kind `.question` (title, answer / follower counts, created time).
    func followingQuestions(next: URL?) async throws -> Page<FeedItem>
    func followingTopics(next: URL?) async throws -> Page<TopicDetail>

    // Library
    func myCollections(next: URL?) async throws -> Page<CollectionFolder>
    func collectionItems(collectionID: String, next: URL?) async throws -> Page<FeedItem>
    /// Folders the user follows (他人公开的收藏夹).
    func followedCollections(next: URL?) async throws -> Page<CollectionFolder>
    /// The newest `limit` items of a folder (first page only), for cover previews.
    func collectionLatest(collectionID: String, limit: Int) async throws -> [FeedItem]
    func setCollected(_ ref: ContentRef, collectionID: String, collected: Bool) async throws
    func readHistory(next: URL?) async throws -> Page<HistoryItem>
    /// Adds an opened item to the account's cloud read history (知乎云端), best effort.
    func addReadHistory(_ ref: ContentRef) async
    func notifications(next: URL?) async throws -> Page<NotificationItem>
    func markAllNotificationsRead() async throws

    // Message center (消息)
    func messageCenter() async throws -> MessageCenter
    func notificationEvents(category: NotificationCategory, next: URL?) async throws -> Page<NotificationEvent>
    func markNotificationsRead(category: NotificationCategory) async throws
    func conversationMessages(peerID: String, next: URL?) async throws -> Page<PrivateMessage>
    func sendMessage(peerID: String, text: String) async throws -> PrivateMessage
    /// Raw JSON of the message center, for checking how items are classified.
    func messageCenterRawJSON() async throws -> String

    // Actions
    func vote(_ ref: ContentRef, up: Bool) async throws
    /// Answers support up / down / neutral; articles only up / neutral.
    func setVote(_ ref: ContentRef, _ value: VoteValue) async throws
    func followQuestion(id: String, follow: Bool) async throws
    func followPerson(urlToken: String, follow: Bool) async throws

    /// State restoration: the recommend feed was restored from disk, so these items count as already shown
    /// (the next page must not repeat them and they are reported via `/lastread/touch` with it).
    func seedRecommendShown(_ refs: [ContentRef]) async
}

/// Order of a member's answers / articles on the profile page.
enum PersonContentSort: String, CaseIterable, Hashable {
    case created, voteups

    var label: String {
        switch self {
        case .created: "按时间"
        case .voteups: "按赞同"
        }
    }
}

extension ZhihuService {
    func paidCard(for ref: ContentRef) async throws -> PaidCard? { nil }
    func column(id: String) async throws -> ColumnDetail { throw ZhihuError.notLoggedIn }
    func columnItems(id: String, next: URL?) async throws -> Page<FeedItem> { .empty }
    func personActivities(urlToken: String, next: URL?) async throws -> Page<FeedItem> { .empty }
    func personColumns(urlToken: String, next: URL?) async throws -> Page<ColumnDetail> { .empty }

    func personContent(urlToken: String, kind: ContentKind, next: URL?) async throws -> Page<FeedItem> {
        try await personContent(urlToken: urlToken, kind: kind, sort: .created, next: next)
    }

    func seedRecommendShown(_ refs: [ContentRef]) async {}
    func addReadHistory(_ ref: ContentRef) async {}
    func unreadMessageCenter() async throws -> MessageCenter { try await messageCenter() }
}

private struct ZhihuServiceKey: EnvironmentKey {
    static let defaultValue: any ZhihuService = PreviewZhihuService()
}

extension EnvironmentValues {
    var zhihu: any ZhihuService {
        get { self[ZhihuServiceKey.self] }
        set { self[ZhihuServiceKey.self] = newValue }
    }
}
