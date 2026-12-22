import Foundation

/// Pure JSON -> model mapping for the 消息 page (message center, category timelines, private messages).
///
/// Field names follow the reference client's `MobileNotification*` models
/// (`api.zhihu.com/notifications/v3/...`) and its redacted real sample
/// (`notification-timeline-item.json`). The *classification* of conversations
/// (user / official / system / marketing) is best-effort: the API has no explicit field for it, so
/// the rules below combine the few signals we know about. They are all in `classify` so they can be
/// tuned from a real `messageCenterRawJSON()` dump.
enum MessageMapper {
    // MARK: - Message center

    /// Titles used by `head[].detail_title` (reference client: `MobileNotificationCategory.detailTitle`).
    /// Matching is by keyword so small wording changes ("评论转发@" vs "评论与@") still work.
    static func category(forTitle title: String) -> NotificationCategory? {
        if title.contains("评论") || title.contains("@") { return .comment }
        if title.contains("赞同") || title.contains("喜欢") { return .like }
        if title.contains("收藏") { return .favorite }
        if title.contains("关注") { return .follow }
        if title.contains("邀请") { return .invite }
        return nil
    }

    /// One page of the message center: unread counters + conversation rows.
    static func messageCenter(_ json: JSONValue) -> MessageCenter {
        var unread = unreadCounts(json)
        var conversations: [Conversation] = []
        for item in json["data"].array {
            if item["type"].string == "empty" { continue }
            // Category entry cards (if the server ever sends them inside `data`) feed the counters
            // instead of becoming rows.
            if let entry = entryCategory(item) {
                unread[entry] = max(unread[entry] ?? 0, item["unread_count"].intValue)
                continue
            }
            if let conversation = conversation(item) { conversations.append(conversation) }
        }
        return MessageCenter(unread: unread, conversations: conversations)
    }

    /// Unread counters from `head[]` (comment / like / favourite / follow) and `column_head[]` (invitations).
    static func unreadCounts(_ json: JSONValue) -> [NotificationCategory: Int] {
        var result: [NotificationCategory: Int] = [:]
        for entry in json["head"].array {
            guard let category = category(forTitle: entry["detail_title"].stringValue) else { continue }
            result[category, default: 0] += entry["unread_count"].intValue
        }
        // The invitation entry lives in `column_head` (`title` ≈ "邀请回答", link `…/compose_answer_tab`).
        let columns = json["column_head"].array
        let invite = columns.first { column in
            let probe = [column["id"], column["title"], column["target_link"]].map(\.stringValue).joined(separator: " ")
            return probe.contains("邀请") || probe.contains("invite") || probe.contains("compose_answer_tab")
        }
        if let invite { result[.invite] = invite["unread_count"].intValue }
        for category in NotificationCategory.allCases where result[category] == nil { result[category] = 0 }
        return result
    }

    /// A `data[]` item that is really a category entry card (link into `…/timeline/entry/{name}`).
    private static func entryCategory(_ item: JSONValue) -> NotificationCategory? {
        let links = links(of: item)
        for link in links {
            guard let range = link.range(of: "/timeline/entry/") else { continue }
            let name = link[range.upperBound...].prefix { $0 != "/" && $0 != "?" }
            if let match = NotificationCategory(rawValue: String(name)) { return match }
        }
        let type = (item["card_type"].stringValue + " " + item["type"].stringValue).lowercased()
        if type.contains("entry"), let category = category(forTitle: item["detail_title"].stringValue) { return category }
        return nil
    }

    // MARK: - Conversations

    /// Link candidates of a timeline item, most specific first.
    private static func links(of item: JSONValue) -> [String] {
        [item["content"]["target_link"], item["target_source"]["target_link"], item["head"]["target_link"], item["content"]["sub_target_link"]]
            .compactMap(\.nonEmptyString)
    }

    /// `https://www.zhihu.com/inbox/-10040?title=…` -> ("-10040", "知乎圈子助手").
    static func inbox(fromLink link: String) -> (id: String, title: String)? {
        guard let components = URLComponents(string: link) else { return nil }
        let parts = components.path.split(separator: "/").map(String.init)
        guard parts.count == 2, parts[0] == "inbox" else { return nil }
        let title = components.queryItems?.first { $0.name == "title" }?.value ?? ""
        return (parts[1], title)
    }

    static func conversation(_ j: JSONValue) -> Conversation? {
        guard j.isObject, j["type"].string != "empty" else { return nil }
        let head = j["head"]
        let author = head["author"]
        let content = j["content"]
        let source = j["target_source"]
        let allLinks = links(of: j)
        let inbox = allLinks.compactMap(inbox(fromLink:)).first

        let authorName = ZhihuMapper.stripTags(author["name"].string)
        let contentTitle = ZhihuMapper.stripTags(content["title"].string)
        let name = [contentTitle, inbox?.title ?? "", authorName, ZhihuMapper.stripTags(j["detail_title"].string)]
            .first { !$0.isEmpty } ?? "消息"
        let text = ZhihuMapper.stripTags(
            [content["text"], source["text"], content["sub_title"], j["push_info"]["body"]].compactMap(\.nonEmptyString).first
        )

        // Thread id: the inbox link (the same id the official app opens); else the sender's id/token.
        let senderID = author["id"].idString ?? author["url_token"].nonEmptyString
        let peerID = inbox?.id ?? senderID ?? ""
        let unread = j["unread_count"].intValue
        let isRead = j["is_read"].bool ?? true

        let kind = classify(j, name: name, linkTitle: inbox?.title ?? "", text: text, inboxID: inbox?.id)

        let avatar = ZhihuMapper.avatar(head["avatar_url"].nonEmptyString ?? author["avatar_url"].nonEmptyString ?? head["avatar_urls"][0].nonEmptyString)
        let id = j["unique_id"].idString ?? j["id"].idString ?? "\(peerID)-\(j["created"].intValue)"
        return Conversation(
            id: id,
            peerID: peerID,
            peer: Author(
                id: peerID.isEmpty ? "0" : peerID,
                urlToken: author["url_token"].stringValue,
                name: name,
                headline: ZhihuMapper.plain(author["headline"].string),
                avatarURL: avatar
            ),
            lastMessage: text,
            date: j["created"].date ?? j["created_str"].date,
            unreadCount: unread > 0 ? unread : (isRead ? 0 : 1),
            kind: kind,
            link: allLinks.first.flatMap { ZhihuURL.parse($0) }
        )
    }

    // MARK: Classification rules

    /// Names of Zhihu-run accounts that are not system notices.
    static let officialNames: Set<String> = [
        "知乎小管家", "知乎圈子助手", "知乎团队", "知乎官方", "知乎社区", "知乎众裁", "知乎安全中心", "知乎盐选",
        "知乎盐选会员", "知乎读书", "知乎知学堂", "知乎热榜", "知乎日报", "知乎创作者中心", "知乎创作中心", "知乎学院",
        "知乎直播", "知乎周刊", "知乎小助手", "知乎客服", "知乎帮助中心", "知乎隐私保护",
    ]

    /// Names of system-notice rows ("系统通知" etc.).
    static let systemNames: Set<String> = [
        "系统通知", "系统消息", "账号通知", "账号安全", "安全通知", "通知中心", "社区公告", "知乎公告", "社区规范",
    ]

    /// Substrings of `card_type` / `noti_type` / `type` / `action_name` that mark promo pushes.
    static let marketingTypeTokens = ["marketing", "campaign", "promot", "activity", "operat", "advert", "coupon", "live_remind"]
    /// Substrings of `card_type` / `noti_type` that mark system notices.
    static let systemTypeTokens = ["system", "sys_notice", "announce", "notice"]
    /// Promo words. Only applied to non-person senders, and never to the core service accounts.
    static let marketingKeywords = ["福利", "红包", "优惠", "限时", "抽奖", "立即领取", "领取", "折扣", "活动", "会员", "直播", "报名", "课程", "新品", "大促", "秒杀"]
    /// Service accounts that send legitimate (non-promo) notices even when the text contains a promo word.
    static let serviceAccounts: Set<String> = ["知乎小管家", "知乎圈子助手", "知乎安全中心", "知乎客服", "知乎帮助中心"]

    /// Rules, evaluated in this order:
    ///
    /// 1. **marketing** - a non-person sender (not `user`, see 2-4) whose `card_type`/`noti_type`/`type`
    ///    contains a promo token, or `extra.campaign_id` is set, or (official sender, not a core
    ///    service account) the text/name contains a promo keyword.
    /// 2. **system** - `card_type`/`noti_type`/`type` contains a system token, or the author's
    ///    `message_user_type` mentions "system", or the name is a known system-notice name, or the row
    ///    has no chat thread (no inbox link) and no sender at all (a bare notice).
    /// 3. **official** - inbox id is negative (`/inbox/-10040`, the official app's convention for
    ///    Zhihu-run inboxes), or the author is an organisation (`is_org`, `user_type`/`message_user_type`
    ///    mentioning org/official/institution/…), or the name is a known Zhihu account.
    /// 4. **user** - everything else.
    static func classify(_ j: JSONValue, name: String, linkTitle: String, text: String, inboxID: String?) -> ConversationKind {
        let author = j["head"]["author"]
        let typeProbe = [j["card_type"], j["noti_type"], j["noti_subtype"], j["type"], j["action_name"]]
            .map { $0.stringValue.lowercased() }.joined(separator: " ")
        let userTypeProbe = [author["message_user_type"], author["message_user_sub_type"], author["user_type"], author["type"]]
            .map { $0.stringValue.lowercased() }.joined(separator: " ")
        let names = [name, linkTitle, ZhihuMapper.stripTags(author["name"].string)]
        let hasCampaign = j["extra"]["campaign_id"].nonEmptyString != nil

        let isSystem = systemTypeTokens.contains { typeProbe.contains($0) }
            || userTypeProbe.contains("system")
            || names.contains { systemNames.contains($0) }
            || (inboxID == nil && author["id"].idString == nil && author["url_token"].nonEmptyString == nil)

        let negativeInbox = inboxID?.hasPrefix("-") == true
        let orgMarkers = ["org", "official", "institution", "company", "enterprise", "media", "service", "robot"]
        let isOfficial = negativeInbox
            || author["is_org"].boolValue
            || orgMarkers.contains { userTypeProbe.contains($0) }
            || names.contains { officialNames.contains($0) }

        let isPerson = !isSystem && !isOfficial
        if !isPerson {
            let promoType = marketingTypeTokens.contains { typeProbe.contains($0) }
            let promoText = isOfficial && !isSystem
                && !names.contains { serviceAccounts.contains($0) }
                && marketingKeywords.contains { (name + text).contains($0) }
            if promoType || hasCampaign || promoText { return .marketing }
        }
        if isSystem { return .system }
        if isOfficial { return .official }
        return .user
    }

    // MARK: - Category timeline events

    static func eventsPage(_ json: JSONValue, category: NotificationCategory) -> Page<NotificationEvent> {
        ZhihuMapper.page(json, items: json["data"].array.compactMap { event($0, category: category) })
    }

    private static let actorCountRegex = try! NSRegularExpression(pattern: "等\\s*(\\d+)\\s*(?:位|人|个)")
    private static let actorSeparators = CharacterSet(charactersIn: "、,，")

    /// `"纸上谈兵、Moss 等 12 人"` -> (["纸上谈兵", "Moss"], 12).
    static func parseActorTitle(_ title: String) -> (names: [String], count: Int?) {
        var namesPart = title
        var count: Int?
        let ns = title as NSString
        if let m = actorCountRegex.firstMatch(in: title, range: NSRange(location: 0, length: ns.length)) {
            namesPart = ns.substring(to: m.range.location)
            count = Int(ns.substring(with: m.range(at: 1)))
        }
        let names = namesPart.components(separatedBy: actorSeparators)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        return (names, count)
    }

    static func event(_ j: JSONValue, category: NotificationCategory) -> NotificationEvent? {
        guard j.isObject, j["type"].string != "empty" else { return nil }
        let head = j["head"]
        let content = j["content"]
        let source = j["target_source"]
        let target = j["target"]
        let author = head["author"]

        // Actors: names from the aggregated title ("A、B 等 N 人"), avatars from `head.avatar_urls`.
        let title = ZhihuMapper.stripTags(content["title"].string)
        let authorName = ZhihuMapper.stripTags(author["name"].string)
        let subTitle = ZhihuMapper.stripTags(content["sub_title"].string)
        let text = ZhihuMapper.stripTags(content["text"].string)
        // When neither sub_title nor text carries the verb, the title may be the verb phrase itself.
        let titleIsVerb = subTitle.isEmpty && text.isEmpty && !authorName.isEmpty && !title.isEmpty && !title.hasPrefix(authorName)
        let parsed = titleIsVerb ? (names: [authorName], count: nil as Int?) : parseActorTitle(title)
        var names = parsed.names
        if names.isEmpty, !authorName.isEmpty { names = [authorName] }
        var avatars = head["avatar_urls"].array.compactMap(\.nonEmptyString)
        if avatars.isEmpty, let single = head["avatar_url"].nonEmptyString ?? author["avatar_url"].nonEmptyString { avatars = [single] }
        var actors: [Author] = names.enumerated().map { index, name in
            let isAuthor = (name == authorName) || (index == 0 && authorName.isEmpty)
            let avatar = (index < avatars.count ? avatars[index] : nil) ?? (isAuthor ? author["avatar_url"].string : nil)
            return Author(
                id: isAuthor ? (author["id"].idString ?? "0") : "0",
                urlToken: isAuthor ? author["url_token"].stringValue : "",
                name: name,
                headline: isAuthor ? ZhihuMapper.plain(author["headline"].string) : "",
                avatarURL: ZhihuMapper.avatar(avatar)
            )
        }
        if actors.isEmpty, author.isObject, let mapped = ZhihuMapper.author(author), !authorName.isEmpty { actors = [mapped] }
        let actorCount = max(parsed.count ?? 0, actors.count, avatars.count, 1)

        // Action ("赞同了你的回答") and the quoted text that goes with it.
        var action = [subTitle, text].first { !$0.isEmpty } ?? (titleIsVerb ? title : "")
        action = action.trimmingCharacters(in: CharacterSet(charactersIn: "：: \n"))

        let isCommentTarget = action.contains("评论") && (action.contains("赞") || action.contains("喜欢"))
        var quote: String?
        if !isCommentTarget, action.contains("评论") || action.contains("回复") || action.contains("@") {
            let candidates = [ZhihuMapper.stripTags(content["abstract_text"].string), subTitle.isEmpty ? "" : text]
            quote = candidates.first { !$0.isEmpty && $0 != action }
        }

        let resolvedTarget = category == .follow ? nil : eventTarget(j, category: category, action: action, isCommentTarget: isCommentTarget)
        let isRead = j["is_read"].bool ?? true
        let id = j["unique_id"].idString ?? j["id"].idString ?? "\(category.rawValue)-\(j["created"].intValue)-\(title)-\(action)"
        return NotificationEvent(
            id: id,
            actors: actors,
            actorCount: actorCount,
            action: action,
            quote: quote,
            target: resolvedTarget,
            date: j["created"].date ?? j["created_str"].date,
            isUnread: !isRead || j["unread_count"].intValue > 0,
            unreadCount: j["unread_count"].intValue
        )
    }

    /// Unread count worked out from a timeline page itself: each unread row counts its own
    /// `unread_count` (at least 1).
    static func unreadCount(in events: [NotificationEvent]) -> Int {
        events.filter(\.isUnread).reduce(0) { $0 + max($1.unreadCount, 1) }
    }

    private static func kindLabel(forType type: String) -> String? {
        switch type {
        case "answer": "回答"
        case "article", "p": "文章"
        case "pin": "想法"
        case "question": "问题"
        case "comment": "评论"
        case "zvideo", "video": "视频"
        default: nil
        }
    }

    private static func kindLabel(for ref: ContentRef) -> String? {
        switch ref.kind {
        case .answer: "回答"
        case .article: "文章"
        case .pin: "想法"
        case .question: "问题"
        case .video: "视频"
        default: nil
        }
    }

    /// The thing the notification is about, with a stable grouping key.
    private static func eventTarget(_ j: JSONValue, category: NotificationCategory, action: String, isCommentTarget: Bool) -> NotificationTarget? {
        let content = j["content"]
        let source = j["target_source"]
        let target = j["target"]
        let head = j["head"]

        // Link candidates; `head.target_link` usually points at the actor's profile, so it comes last.
        var candidates = [content["target_link"], source["target_link"], content["sub_target_link"], target["url"]].compactMap(\.nonEmptyString)
        if let headLink = head["target_link"].nonEmptyString, !headLink.contains("/people/"), !headLink.contains("/inbox/") {
            candidates.append(headLink)
        }
        var ref = candidates.compactMap(ContentLinks.ref(fromLink:)).first
        let targetType = target["type"].stringValue
        if ref == nil, let id = target["id"].idString, id.allSatisfy(\.isNumber) {
            let kind = ZhihuMapper.kind(ofType: category == .invite ? "question" : targetType)
            if kind != .unknown { ref = ContentRef(kind: kind, id: id) }
        }
        if category == .invite, let id = target["id"].idString, id.allSatisfy(\.isNumber) {
            ref = ContentRef(kind: .question, id: id) // an invitation always targets the question
        }

        // Kind label: explicit target type > wording of the action > kind of the resolved ref.
        var label = kindLabel(forType: targetType)
        let aboutComment = isCommentTarget || action.contains("你的评论")
        if aboutComment {
            label = "评论"
        } else if label == nil || label == "评论" {
            // A comment event ("评论了你的回答") is about the answer, not the comment.
            label = nil
            for word in ["回答", "文章", "想法", "问题"] where action.contains(word) {
                label = word
                break
            }
        }
        if label == nil, let ref { label = kindLabel(for: ref) }
        if category == .invite { label = "问题" }

        // Title: a comment target shows the comment text itself; everything else the content title.
        let commentText = ZhihuMapper.stripTags(content["sub_text"].string)
        let titleCandidates: [String] = label == "评论"
            ? [commentText, source["text"].stringValue, target["content"].stringValue]
            : [source["text"].stringValue, target["title"].stringValue, commentText]
        let title = titleCandidates.map { ZhihuMapper.stripTags($0) }.first { !$0.isEmpty } ?? ""
        guard ref != nil || !title.isEmpty else { return nil }

        // Grouping key. Comments group by comment (anchor id / target id), contents by kind+id.
        let key: String
        if label == "评论" {
            let anchor = candidates.lazy.compactMap { link in
                URLComponents(string: link)?.queryItems?.first { $0.name == "anchor_comment_id" }?.value
            }.first
            key = "comment-" + (target["id"].idString ?? anchor ?? candidates.first ?? title)
        } else if let ref {
            key = "\(ref.kind.rawValue)-\(ref.id)"
        } else {
            key = target["id"].idString ?? candidates.first ?? "title-\(title)"
        }
        return NotificationTarget(ref: ref, key: key, title: title, kindLabel: label ?? "内容")
    }

    // MARK: - Private messages

    static func messagesPage(_ json: JSONValue, peerID: String) -> Page<PrivateMessage> {
        ZhihuMapper.page(json, items: json["data"].array.compactMap { privateMessage($0, peerID: peerID) })
    }

    /// The reference client's `displayContent`: the plugin excerpt if present, else the content, tags stripped.
    static func privateMessage(_ j: JSONValue, peerID: String) -> PrivateMessage? {
        guard j.isObject else { return nil }
        let sender = j["sender"]
        let receiver = j["receiver"]
        func isPeer(_ user: JSONValue) -> Bool {
            user["id"].idString == peerID || (!peerID.isEmpty && user["url_token"].string == peerID)
        }
        // Incoming = sent by the peer. Fall back to the receiver when the sender is missing.
        let isMine = sender.isObject ? !isPeer(sender) : isPeer(receiver)
        let raw = [j["plugin"]["excerpt"], j["content"]].compactMap(\.nonEmptyString).first
        let text = raw.map { ZhihuMapper.stripTags($0) } ?? ""
        let created = j["created_time"].date
        let id = j["id"].idString ?? "\(j["created_time"].intValue)-\(sender["id"].stringValue)-\(receiver["id"].stringValue)"
        return PrivateMessage(id: id, text: text.isEmpty ? "暂不支持显示这条消息" : text, isMine: isMine, date: created)
    }
}
