import Foundation

// Normalised models used by every screen. The networking layer maps Zhihu's JSON
// into these; screens never touch raw JSON.

enum ContentKind: String, Codable, Hashable {
    case answer, article, pin, question, video, daily, unknown

    var label: String {
        switch self {
        case .answer: "回答"
        case .article: "文章"
        case .pin: "想法"
        case .question: "问题"
        case .video: "视频"
        case .daily: "日报"
        case .unknown: "内容"
        }
    }
}

struct ContentRef: Codable, Hashable {
    var kind: ContentKind
    var id: String
}

struct Author: Codable, Hashable {
    var id: String
    var urlToken: String
    var name: String
    var headline: String = ""
    var avatarURL: URL?
    /// `badge_v2`: "电脑硬件等 2 个话题下的优秀答主" and its icon (shown at the avatar's corner).
    var badgeTitle: String?
    var badgeIconURL: URL?
    var badgeNightIconURL: URL?
    /// 盐选会员 crown next to the name.
    var vipIconURL: URL?
    var vipNightIconURL: URL?

    static let anonymous = Author(id: "0", urlToken: "", name: "匿名用户")
}

/// One row in any list of content (feeds, collections, profile tabs, topic feed).
struct FeedItem: Identifiable, Hashable, Codable {
    /// Unique within a list (feeds can repeat a target, so this is not `ref.id`).
    var id: String
    var ref: ContentRef
    var title: String
    var excerpt: String = ""
    var author: Author?
    var voteCount: Int = 0
    var commentCount: Int = 0
    var thumbnailURL: URL?
    /// Rough reading time in minutes, derived from content length when known.
    var readMinutes: Int?
    /// Following feed: "赞同了回答", "发布了文章" ...
    var actionText: String?
    var actor: Author?
    /// When the *action* happened (following feed). Use `contentDate` for the content itself.
    var date: Date?
    /// When the answer/article/pin was published (or last edited, if that's all we have).
    var contentDate: Date?
    /// "关注了问题" rows: follower / answer counts of the question.
    var questionFollowerCount: Int?
    var questionAnswerCount: Int?
    var questionID: String?
    // Flags consumed by `ContentFilter`.
    var isAd = false
    var isPaid = false
    var isPromotion = false
    var topicIDs: [String] = []
    /// First topic with a name, for the 不看话题 menu entry (optional so older cached rows still decode).
    var primaryTopic: FeedTopic?
    /// In a paid column's list: this piece is free to read (shows a 免费 tag).
    var isFreeInColumn: Bool?
    /// A video 想法: the row shows a play badge on its thumbnail.
    var isVideo: Bool?
    /// Public web URL fallback for items that cannot be opened natively (optional for cached rows).
    var webURL: URL? = nil
}

/// A 专栏 (free or 付费专栏): `/api/v4/columns/{id}`.
struct ColumnDetail: Hashable, Identifiable {
    var id: String
    var title: String
    var intro: String
    var imageURL: URL?
    var author: Author?
    var isPaid: Bool
    var itemsCount: Int
    var followerCount: Int
    var voteupCount: Int
    var purchaseCount: Int
    var updatedAt: Date?
}

struct Page<T> {
    var items: [T]
    var next: URL?
    var isEnd: Bool

    static var empty: Page<T> { Page(items: [], next: nil, isEnd: true) }
}

struct HotItem: Identifiable, Hashable, Codable {
    var id: String { questionID }
    var rank: Int
    var questionID: String
    var title: String
    var excerpt: String = ""
    var heatText: String
    var answerCount: Int = 0
    var thumbnailURL: URL?
}

struct DailyStory: Identifiable, Hashable {
    var id: String
    var title: String
    var hint: String
    var imageURL: URL?
}

struct DailyDay: Hashable {
    /// yyyyMMdd as used by the daily API.
    var date: String
    var stories: [DailyStory]
}

struct DailyStoryDetail: Hashable {
    var id: String
    var title: String
    var bodyHTML: String
    var imageURL: URL?
    var shareURL: URL?
}

struct AnswerDetail: Identifiable, Hashable {
    var id: String
    var questionID: String
    var questionTitle: String
    var author: Author
    var contentHTML: String
    var voteCount: Int
    var commentCount: Int
    var createdAt: Date?
    var updatedAt: Date?
    var isVoted: Bool = false
    var isDownvoted: Bool = false
    var isFavorited: Bool = false
    /// Set for 盐选 / paid answers.
    var paid: PaidAccess?
    /// "IP 属地" region reported by Zhihu, e.g. "上海".
    var ipInfo: String?
    var favoriteCount: Int = 0

    var isPaid: Bool { paid != nil }
}

/// 盐选 / paid state of an answer or article.
struct PaidAccess: Hashable {
    enum Kind: Hashable {
        /// Part of an author's 付费专栏 (`answer_type: paid_column_content`), sold as a column subscription.
        case paidColumn
        /// Any other paid answer or article (盐选 and single-purchase content).
        case paid
    }

    var kind: Kind
    var hasPurchased: Bool
    /// `paid_info.content`. Zhihu sends the full text here even before purchase; the reader only shows
    /// it once the account has access (purchased, or 盐选会员), never to get around the paywall.
    var fullHTML: String?
}

/// `/api/v4/column/paid-column/card`: whether the account may read a paid piece, and what it costs.
struct PaidCard: Hashable {
    /// Zhihu's own entitlement flag (purchased, subscribed, free for this account…).
    var hasOwnership: Bool
    var canSinglePurchase: Bool
    /// 单篇 price in fen; 0 when not sold on its own.
    var price: Int
    var columnTitle: String?
    var columnID: String?
    /// Column subscription price in fen.
    var columnPrice: Int?
    var columnURL: URL?
    var columnImageURL: URL?
    /// "58 篇预计内容 · 136 人付费订阅 · 每周更新".
    var columnExtra: String?
    /// "8 小时前 更新".
    var columnUpdated: String?
    /// The account already subscribed to the whole column.
    var columnSubscribed = false
    var columnAuthor: Author?
    var recentTitle: String?
    var recentURL: URL?
}

struct ArticleDetail: Identifiable, Hashable {
    var id: String
    var title: String
    var author: Author
    var contentHTML: String
    var voteCount: Int
    var commentCount: Int
    var createdAt: Date?
    var updatedAt: Date?
    var columnTitle: String?
    var columnID: String?
    var imageURL: URL?
    var isVoted: Bool = false
    var isFavorited: Bool = false
    var paid: PaidAccess?
    var ipInfo: String?
    var favoriteCount: Int = 0
}

struct TopicRef: Codable, Hashable, Identifiable {
    var id: String
    var name: String
}

struct QuestionDetail: Identifiable, Hashable {
    var id: String
    var title: String
    var detailHTML: String
    var followerCount: Int
    var answerCount: Int
    var visitCount: Int
    var topics: [TopicRef]
    var isFollowing: Bool
}

struct AnswerSummary: Identifiable, Hashable {
    var id: String
    var author: Author
    var excerpt: String
    var voteCount: Int
    var commentCount: Int
    var createdAt: Date?
    var thumbnailURL: URL?
}

enum AnswerSort: String, CaseIterable {
    case `default`, updated
    var label: String { self == .default ? "默认排序" : "按时间" }
}

struct Comment: Identifiable, Hashable, Codable {
    var id: String
    var author: Author
    /// Plain text (HTML stripped, emoji codes kept).
    var content: String
    /// Links inside `content` (each `text` appears there, in this order).
    var links: [CommentLink] = []
    /// Pictures and Zhihu stickers attached to the comment (shown under the text).
    var images: [CommentImage] = []
    var likeCount: Int
    var isLiked: Bool = false
    var createdAt: Date?
    var isAuthor: Bool = false
    var replyToName: String?
    var childCount: Int = 0
    var childPreview: [Comment] = []
    var ipInfo: String?
}

struct CommentLink: Hashable, Codable {
    var text: String
    var url: URL
}

struct CommentImage: Hashable, Codable {
    var url: URL
    var width: Double?
    var height: Double?
    /// A Zhihu sticker without local artwork: drawn small, without a frame.
    var isSticker = false
}

extension Comment {
    /// One-line text for previews: the text, or what is attached when there is no text.
    var previewText: String {
        if !content.isEmpty { return content }
        guard let first = images.first else { return "" }
        return first.isSticker ? "[表情]" : "[图片]"
    }
}

enum CommentSort: String, CaseIterable {
    case score, ts
    var label: String { self == .score ? "最热" : "最新" }
}

/// A video inside a 想法: its own MP4 (`playlist`, links signed for a few hours) and poster.
struct PinVideo: Hashable {
    var url: URL
    var poster: URL?
    var width: Double?
    var height: Double?
    var duration: Int?
}

struct PinLinkCard: Hashable {
    var title: String
    var url: URL
    var imageURL: URL?
    var subtype: String?
}

struct OriginPin: Hashable {
    var id: String
    var author: Author
    var text: String
    var links: [CommentLink] = []
    var linkCards: [PinLinkCard] = []
    var imageURLs: [URL] = []
    var videos: [PinVideo] = []
    var isDeleted: Bool = false
    var hasUnsupportedContent: Bool = false
}

struct PinDetail: Identifiable, Hashable {
    var id: String
    var author: Author
    var text: String
    /// Links and @mentions inside `text`, in order of appearance.
    var links: [CommentLink] = []
    var linkCards: [PinLinkCard] = []
    var imageURLs: [URL]
    /// Video 想法 (what the profile's 视频 tab lists).
    var videos: [PinVideo] = []
    var originPin: OriginPin? = nil
    var sourcePinID: String? = nil
    var isDeleted: Bool = false
    var hasUnsupportedContent: Bool = false
    var unsupportedKinds: [String] = []
    var createdAt: Date?
    var likeCount: Int
    var commentCount: Int
    var topics: [TopicRef]
    /// The signed-in user already up-voted this pin.
    var isVoted: Bool = false
    /// The signed-in user already follows the author.
    var isFollowingAuthor: Bool = false
    /// The pin is the signed-in user's own (`self_create` / `reaction.relation.is_author`).
    var isOwn: Bool = false

    var hasRenderableBody: Bool {
        !text.isEmpty || !imageURLs.isEmpty || !videos.isEmpty || !linkCards.isEmpty || originPin != nil
    }
}

enum SearchType: String, CaseIterable, Identifiable {
    case general, answer, article, people, topic
    var id: String { rawValue }
    var label: String {
        switch self {
        case .general: "综合"
        case .answer: "回答"
        case .article: "文章"
        case .people: "用户"
        case .topic: "话题"
        }
    }
}

enum SearchSort: String, CaseIterable { case `default`, upvoted_count, created_time
    var label: String {
        switch self {
        case .default: "默认"
        case .upvoted_count: "最多赞同"
        case .created_time: "最新发布"
        }
    }
}

enum SearchTime: String, CaseIterable { case any = "", a_day, a_week, a_month, three_months, half_a_year, a_year
    var label: String {
        switch self {
        case .any: "不限"
        case .a_day: "一天内"
        case .a_week: "一周内"
        case .a_month: "一月内"
        case .three_months: "三月内"
        case .half_a_year: "半年内"
        case .a_year: "一年内"
        }
    }
}

enum SearchResult: Identifiable, Hashable {
    case content(FeedItem, highlight: String?)
    case person(Person)
    case topic(TopicDetail)

    var id: String {
        switch self {
        case .content(let item, _): "c-\(item.id)"
        case .person(let p): "p-\(p.id)"
        case .topic(let t): "t-\(t.id)"
        }
    }
}

struct Person: Identifiable, Hashable {
    var id: String
    var urlToken: String
    var name: String
    var headline: String
    var avatarURL: URL?
    /// Profile header image (`cover_url`), if the user set one.
    var coverURL: URL?
    var answerCount: Int = 0
    var articleCount: Int = 0
    var pinCount: Int = 0
    var questionCount: Int = 0
    var videoCount: Int = 0
    var columnCount: Int = 0
    var followerCount: Int = 0
    var voteupCount: Int = 0
    var isFollowing: Bool = false
    /// "IP 属地" of the account, when the profile payload carries it.
    var ipInfo: String?
    /// 我关注的 counts (nil when the payload doesn't carry them).
    var followingCount: Int?
    var followingQuestionCount: Int?
    var followingTopicCount: Int?
    var followingCollectionCount: Int?
}

struct TopicDetail: Identifiable, Hashable {
    var id: String
    var name: String
    var intro: String
    var avatarURL: URL?
    var followerCount: Int
    var questionCount: Int
    var isFollowing: Bool = false
}

struct CollectionFolder: Identifiable, Hashable {
    var id: String
    var title: String
    var itemCount: Int
    var isPublic: Bool
    var updatedAt: Date?
    /// Zhihu's built-in "默认收藏夹" (`is_default`).
    var isDefault: Bool = false
    /// Followers of the folder (shown for followed folders).
    var followerCount: Int = 0
    /// Owner's display name, when the payload carries `creator` (followed folders).
    var creatorName: String?
}

struct HistoryItem: Identifiable, Hashable, Codable {
    var id: String { "\(ref.kind.rawValue)-\(ref.id)" }
    var ref: ContentRef
    var title: String
    var authorName: String
    var readAt: Date
    /// Everything below is optional so history saved by older builds still decodes.
    var excerpt: String? = nil
    var thumbnailURL: URL? = nil
    var voteCount: Int? = nil
    var commentCount: Int? = nil
    /// Ready-made metrics line ("2,318 赞同 · 186 评论"); wins over the counts when present.
    var metricsText: String? = nil
    /// Reading progress 0...1. Cloud items carry the server's "已读 N%"; local items are computed
    /// from the reader's saved anchor and `blockCount`.
    var progress: Double? = nil
    /// Number of reader blocks when the item was opened (denominator for local progress).
    var blockCount: Int? = nil
    /// Set for 用户 entries of the cloud history (`ref` is then `.unknown`).
    var personToken: String? = nil
}

struct NotificationItem: Identifiable, Hashable {
    var id: String
    var who: String
    var what: String
    var target: String
    var ref: ContentRef?
    var date: Date?
    var isUnread: Bool
    var avatarURL: URL?
}

// MARK: - Message center (消息)

/// The five category timelines of the official app's 消息 page.
enum NotificationCategory: String, CaseIterable, Identifiable, Hashable, Codable {
    case comment, like, favorite = "favlist_me", follow, invite
    var id: String { rawValue }

    var label: String {
        switch self {
        case .comment: "评论与@"
        case .like: "赞同与喜欢"
        case .favorite: "收藏"
        case .follow: "新增关注"
        case .invite: "邀请回答"
        }
    }

    var systemImage: String {
        switch self {
        case .comment: "bubble.left"
        case .like: "arrowtriangle.up"
        case .favorite: "star"
        case .follow: "person.badge.plus"
        case .invite: "envelope"
        }
    }
}

/// Who a conversation in the message center is with.
enum ConversationKind: String, Hashable {
    case user, official, system, marketing
}

/// A row in the 私信 / 官方与系统 lists.
struct Conversation: Identifiable, Hashable {
    var id: String
    /// Peer user id used for the message thread endpoints (may be negative for official inboxes).
    var peerID: String
    var peer: Author
    var lastMessage: String
    var date: Date?
    var unreadCount: Int
    var kind: ConversationKind
    /// Web link for kinds we can't open natively.
    var link: URL?
}

struct MessageCenter: Hashable {
    var unread: [NotificationCategory: Int]
    var conversations: [Conversation]
}

/// One notification inside a category timeline. Grouping by `target` happens in the UI.
struct NotificationEvent: Identifiable, Hashable {
    var id: String
    var actors: [Author]
    /// Total people behind an aggregated event ("等 12 人").
    var actorCount: Int
    /// "赞同了你的回答", "评论了你的回答" ...
    var action: String
    /// Comment text / reply text when the event carries one.
    var quote: String?
    var target: NotificationTarget?
    var date: Date?
    var isUnread: Bool
    /// The row's own unread count (an aggregated row can hold several new people); 0 when not sent.
    var unreadCount: Int = 0
}

struct NotificationTarget: Hashable {
    var ref: ContentRef?
    /// Stable grouping key (content id, or the target link).
    var key: String
    var title: String
    /// 回答 / 文章 / 想法 / 评论 / 问题
    var kindLabel: String
}

struct PrivateMessage: Identifiable, Hashable {
    var id: String
    var text: String
    var isMine: Bool
    var date: Date?
}

enum VoteValue: String, Hashable {
    case up, down, neutral
}

struct Me: Hashable, Codable {
    var id: String
    var urlToken: String
    var name: String
    var headline: String
    var avatarURL: URL?
    /// 盐选会员 (`vip_info.is_vip`).
    var isVip: Bool? = nil
}

enum ZhihuError: LocalizedError {
    case notLoggedIn
    case http(Int, String)
    case decoding(String)
    case riskControl

    var errorDescription: String? {
        switch self {
        case .notLoggedIn: "需要登录后才能查看"
        case .http(let code, let message): message.isEmpty ? "请求失败（\(code)）" : message
        case .decoding(let what): "解析失败：\(what)"
        case .riskControl: "知乎要求验证，请在设置中重新登录"
        }
    }
}
