import Foundation

/// Offline stand-in used for SwiftUI previews and as the environment default.
/// Every call fails with `notLoggedIn` except a few that return empty data.
class PreviewZhihuService: ZhihuService {
    func me() async throws -> Me { throw ZhihuError.notLoggedIn }
    func recommendFeed(next: URL?) async throws -> Page<FeedItem> { .empty }
    func followFeed(next: URL?) async throws -> Page<FeedItem> { .empty }
    func hotList() async throws -> [HotItem] { [] }
    func dailyLatest() async throws -> DailyDay { DailyDay(date: "", stories: []) }
    func dailyBefore(date: String) async throws -> DailyDay { DailyDay(date: date, stories: []) }
    func dailyStory(id: String) async throws -> DailyStoryDetail { throw ZhihuError.notLoggedIn }
    func answer(id: String) async throws -> AnswerDetail { throw ZhihuError.notLoggedIn }
    func article(id: String) async throws -> ArticleDetail { throw ZhihuError.notLoggedIn }
    func question(id: String) async throws -> QuestionDetail { throw ZhihuError.notLoggedIn }
    func questionAnswers(questionID: String, sort: AnswerSort, next: URL?) async throws -> Page<AnswerSummary> { .empty }
    func comments(for ref: ContentRef, sort: CommentSort, next: URL?) async throws -> Page<Comment> { .empty }
    func postComment(on ref: ContentRef, text: String) async throws -> Comment { throw ZhihuError.notLoggedIn }
    func videoPlayURL(videoID: String, contentID: String, contentType: String) async throws -> URL { throw ZhihuError.notLoggedIn }
    func setCommentLiked(_ commentID: String, liked: Bool) async throws {}
    func myAnswerID(questionID: String) async throws -> String? { nil }
    func uploadImage(jpeg: Data, width: Int, height: Int) async throws -> UploadedImage { throw ZhihuError.notLoggedIn }
    func publishAnswer(questionID: String, html: String, settings: AnswerSettings) async throws -> String { throw ZhihuError.notLoggedIn }
    func childComments(rootID: String, next: URL?) async throws -> Page<Comment> { .empty }
    func pin(id: String) async throws -> PinDetail { throw ZhihuError.notLoggedIn }
    func search(query: String, type: SearchType, sort: SearchSort, time: SearchTime, next: URL?) async throws -> Page<SearchResult> { .empty }
    func person(urlToken: String) async throws -> Person { throw ZhihuError.notLoggedIn }
    func personContent(urlToken: String, kind: ContentKind, sort: PersonContentSort, next: URL?) async throws -> Page<FeedItem> { .empty }
    func topic(id: String) async throws -> TopicDetail { throw ZhihuError.notLoggedIn }
    func topicFeed(id: String, next: URL?) async throws -> Page<FeedItem> { .empty }
    func myCollections(next: URL?) async throws -> Page<CollectionFolder> { .empty }
    func collectionItems(collectionID: String, next: URL?) async throws -> Page<FeedItem> { .empty }
    func followedCollections(next: URL?) async throws -> Page<CollectionFolder> { .empty }
    func followingPeople(next: URL?) async throws -> Page<Person> { .empty }
    func followingQuestions(next: URL?) async throws -> Page<FeedItem> { .empty }
    func followingTopics(next: URL?) async throws -> Page<TopicDetail> { .empty }
    func collectionLatest(collectionID: String, limit: Int) async throws -> [FeedItem] { [] }
    func setCollected(_ ref: ContentRef, collectionID: String, collected: Bool) async throws {}
    func readHistory(next: URL?) async throws -> Page<HistoryItem> { .empty }
    func notifications(next: URL?) async throws -> Page<NotificationItem> { .empty }
    func markAllNotificationsRead() async throws {}
    func messageCenter() async throws -> MessageCenter { MessageCenter(unread: [:], conversations: []) }
    func notificationEvents(category: NotificationCategory, next: URL?) async throws -> Page<NotificationEvent> { .empty }
    func markNotificationsRead(category: NotificationCategory) async throws {}
    func conversationMessages(peerID: String, next: URL?) async throws -> Page<PrivateMessage> { .empty }
    func sendMessage(peerID: String, text: String) async throws -> PrivateMessage { throw ZhihuError.notLoggedIn }
    func messageCenterRawJSON() async throws -> String { "" }
    func vote(_ ref: ContentRef, up: Bool) async throws {}
    func setVote(_ ref: ContentRef, _ value: VoteValue) async throws {}
    func followQuestion(id: String, follow: Bool) async throws {}
    func followPerson(urlToken: String, follow: Bool) async throws {}
}
