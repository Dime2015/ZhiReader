import Foundation

/// Pure JSON → model mapping. Everything is tolerant of missing or extra fields.
enum ZhihuMapper {
    // MARK: - Text helpers

    private static let highlightEmRegex = try! NSRegularExpression(pattern: "<em>(.*?)</em>", options: [.dotMatchesLineSeparators])
    private static let tagStripRegex = try! NSRegularExpression(pattern: "<[^>]+>")
    private static let avatarSizeRegex = try! NSRegularExpression(pattern: "_(is|s|xs|m|im|xl)\\.(jpg|jpeg|png|webp)")
    private static let commentAttachmentRegex = try! NSRegularExpression(
        pattern: #"<a\b([^>]*class="[^"]*comment_(img|gif|sticker)[^"]*"[^>]*)>(.*?)</a>"#,
        options: [.caseInsensitive, .dotMatchesLineSeparators]
    )
    private static let attrPairRegex = try! NSRegularExpression(pattern: #"([A-Za-z0-9_-]+)\s*=\s*(?:"([^"]*)"|'([^']*)')"#)
    private static let anchorRegex = try! NSRegularExpression(pattern: "<a\\b([^>]*)>(.*?)</a>", options: [.caseInsensitive, .dotMatchesLineSeparators])
    private static let whitespaceCollapseRegex = try! NSRegularExpression(pattern: "\\s+")
    private static let blockTagRegex = try! NSRegularExpression(
        pattern: #"</?(?:p|div|blockquote|h[1-6]|ul|ol|section|article|tr)\b[^>]*>|<hr\s*/?>"#,
        options: [.caseInsensitive]
    )
    private static let brTagRegex = try! NSRegularExpression(pattern: #"<br\s*/?>"#, options: [.caseInsensitive])
    private static let liOpenRegex = try! NSRegularExpression(pattern: #"<li\b[^>]*>"#, options: [.caseInsensitive])
    private static let liCloseRegex = try! NSRegularExpression(pattern: #"</li>"#, options: [.caseInsensitive])
    private static let excessNewlinesRegex = try! NSRegularExpression(pattern: #"\n{3,}"#)
    private static let entityCheckRegex = try! NSRegularExpression(pattern: #"&(#[0-9]{1,7}|#[xX][0-9a-fA-F]{1,6}|[a-zA-Z]{2,8});"#)

    static func plain(_ html: String?) -> String {
        guard let html, !html.isEmpty else { return "" }
        return html.strippingHTML
    }

    /// Converts HTML into readable plain text preserving paragraph (`\n\n`) and line (`\n`) breaks.
    static func formattedPlain(_ html: String?) -> String {
        guard let html, !html.isEmpty else { return "" }
        var text = html
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        if text.contains("<") {
            let ns1 = text as NSString
            text = brTagRegex.stringByReplacingMatches(in: text, range: NSRange(location: 0, length: ns1.length), withTemplate: "\n")
            let ns2 = text as NSString
            text = liOpenRegex.stringByReplacingMatches(in: text, range: NSRange(location: 0, length: ns2.length), withTemplate: "\n• ")
            let ns3 = text as NSString
            text = liCloseRegex.stringByReplacingMatches(in: text, range: NSRange(location: 0, length: ns3.length), withTemplate: "\n")
            let ns4 = text as NSString
            text = blockTagRegex.stringByReplacingMatches(in: text, range: NSRange(location: 0, length: ns4.length), withTemplate: "\n\n")
            let ns5 = text as NSString
            text = tagStripRegex.stringByReplacingMatches(in: text, range: NSRange(location: 0, length: ns5.length), withTemplate: "")
        }
        if text.contains("&") {
            text = ReaderHTMLParser.decodeEntities(text)
            let nsEntity = text as NSString
            if text.contains("&"),
               entityCheckRegex.firstMatch(in: text, range: NSRange(location: 0, length: nsEntity.length)) != nil {
                text = ReaderHTMLParser.decodeEntities(text)
            }
        }
        if text.contains("\u{00A0}") {
            text = text.replacingOccurrences(of: "\u{00A0}", with: " ")
        }
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false).map { line in
            line.trimmingCharacters(in: CharacterSet(charactersIn: " \t"))
        }
        text = lines.joined(separator: "\n")
        let nsExcess = text as NSString
        text = excessNewlinesRegex.stringByReplacingMatches(in: text, range: NSRange(location: 0, length: nsExcess.length), withTemplate: "\n\n")
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Strips tags (search highlights) without touching line breaks.
    static func stripTags(_ s: String?) -> String {
        guard let s else { return "" }
        return plain(s).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func highlightKeyword(_ html: String?) -> String? {
        guard let html else { return nil }
        let ns = html as NSString
        guard let m = highlightEmRegex.firstMatch(in: html, range: NSRange(location: 0, length: ns.length)) else { return nil }
        let inner = ns.substring(with: m.range(at: 1))
        let word = inner.contains("<")
            ? tagStripRegex.stringByReplacingMatches(in: inner, range: NSRange(location: 0, length: (inner as NSString).length), withTemplate: "")
            : inner
        return word.isEmpty ? nil : word
    }

    static func url(_ s: String?) -> URL? { ZhihuURL.parse(s) }

    static func avatar(_ s: String?) -> URL? {
        guard var str = s, !str.isEmpty else { return nil }
        if str.contains("_") {
            let ns = str as NSString
            str = avatarSizeRegex.stringByReplacingMatches(in: str, range: NSRange(location: 0, length: ns.length), withTemplate: "_l.$2")
        }
        return ZhihuURL.parse(str)
    }

    static func readMinutes(forHTML html: String) -> Int? {
        guard !html.isEmpty else { return nil }
        let count = plain(html).count
        guard count > 0 else { return nil }
        return max(1, (count + 399) / 400)
    }

    static func readMinutes(plainCount count: Int) -> Int? {
        guard count > 0 else { return nil }
        return max(1, (count + 399) / 400)
    }

    static func hasPromotionMarkers(_ html: String) -> Bool {
        ["xg.zhihu.com", "d.zhihu.com", "data-edu-card-id", "mp.weixin.qq.com"].contains { html.contains($0) }
    }

    // MARK: - People

    static func author(_ j: JSONValue) -> Author? {
        guard j.isObject else { return nil }
        let token = j["url_token"].stringValue
        let rawName = plain(j["name"].string)
        return Author(
            id: j["id"].idString ?? "0",
            urlToken: token,
            name: rawName.isEmpty ? "匿名用户" : rawName,
            headline: plain(j["headline"].string),
            avatarURL: avatar(j["avatar_url"].string),
            badgeTitle: badgeTitle(j),
            badgeIconURL: badgeIcon(j, night: false),
            badgeNightIconURL: badgeIcon(j, night: true),
            vipIconURL: vipIcon(j, night: false),
            vipNightIconURL: vipIcon(j, night: true)
        )
    }

    /// `badge_v2.title`, else the first passed badge's description ("…话题下的优秀答主", "已认证的个人").
    static func badgeTitle(_ author: JSONValue) -> String? {
        let badge = author["badge_v2"]
        if let title = badge["title"].string.map(plain), !title.isEmpty { return title }
        let entries = badge["detail_badges"].array + badge["merged_badges"].array + author["badge"].array
        for entry in entries where entry["badge_status"].string.map({ $0 == "passed" }) ?? true {
            let desc = plain(entry["description"].string)
            let text = desc.isEmpty ? plain(entry["title"].string) : desc
            if !text.isEmpty { return text }
        }
        return nil
    }

    /// `badge_v2.icon` / `night_icon`, else the first detail or merged badge that has one.
    static func badgeIcon(_ author: JSONValue, night: Bool) -> URL? {
        let badge = author["badge_v2"]
        let key = night ? "night_icon" : "icon"
        if let url = httpsURL(badge[key].string) { return url }
        for entry in badge["detail_badges"].array + badge["merged_badges"].array {
            if let url = httpsURL(entry[key].string) { return url }
        }
        return nil
    }

    static func vipIcon(_ author: JSONValue, night: Bool) -> URL? {
        let vip = author["vip_info"]
        guard vip["is_vip"].bool == true else { return nil }
        return httpsURL(vip["vip_icon"][night ? "night_mode_url" : "url"].string)
    }

    private static func httpsURL(_ string: String?) -> URL? {
        guard var s = string?.trimmingCharacters(in: .whitespaces), !s.isEmpty else { return nil }
        if s.hasPrefix("//") { s = "https:" + s }
        if s.hasPrefix("http://") { s = "https://" + s.dropFirst(7) }
        return URL(string: s)
    }

    static func person(_ j: JSONValue) -> Person {
        Person(
            id: j["id"].idString ?? j["url_token"].stringValue,
            urlToken: j["url_token"].string ?? j["id"].stringValue,
            name: stripTags(j["name"].string),
            headline: stripTags(j["headline"].string),
            avatarURL: avatar(j["avatar_url"].string),
            coverURL: coverURL(j),
            answerCount: j["answer_count"].intValue,
            articleCount: j["articles_count"].int ?? j["article_count"].intValue,
            pinCount: j["pins_count"].intValue,
            questionCount: j["question_count"].intValue,
            videoCount: j["zvideo_count"].intValue,
            columnCount: j["columns_count"].intValue,
            followerCount: j["follower_count"].int ?? j["followers_count"].intValue,
            voteupCount: j["voteup_count"].intValue,
            isFollowing: j["is_following"].boolValue,
            ipInfo: ipInfo(j),
            followingCount: j["following_count"].int,
            followingQuestionCount: j["following_question_count"].int,
            followingTopicCount: j["following_topic_count"].int,
            followingCollectionCount: j["following_favlists_count"].int
        )
    }

    /// "IP 属地" region. Usually a bare region ("上海"); strip a leading "IP 属地：" if present.
    static func ipInfo(_ j: JSONValue) -> String? {
        guard var text = j["ip_info"].nonEmptyString ?? j["ip_location"].nonEmptyString else { return nil }
        for prefix in ["IP 属地：", "IP属地：", "IP 属地", "IP属地"] where text.hasPrefix(prefix) {
            text = String(text.dropFirst(prefix.count))
        }
        text = text.trimmingCharacters(in: .whitespaces)
        return text.isEmpty ? nil : text
    }

    /// Profile header image. `cover_url` is what the web/app profile payloads use; a couple of
    /// alternate spellings are tolerated. Empty strings mean "no cover".
    static func coverURL(_ j: JSONValue) -> URL? {
        for key in ["cover_url", "coverUrl", "background_url"] {
            if let s = j[key].nonEmptyString, let u = url(s) { return u }
        }
        return nil
    }

    static func me(_ j: JSONValue) -> Me {
        Me(id: j["id"].idString ?? "", urlToken: j["url_token"].stringValue, name: j["name"].stringValue,
           headline: plain(j["headline"].string), avatarURL: avatar(j["avatar_url"].string),
           isVip: j["vip_info"]["is_vip"].bool)
    }

    // MARK: - Paging

    static func page<T>(_ j: JSONValue, items: [T]) -> Page<T> {
        let next = ZhihuURL.nextPage(j["paging"]["next"].nonEmptyString)
        let isEnd = j["paging"]["is_end"].bool ?? (next == nil)
        return Page(items: items, next: isEnd ? nil : next, isEnd: isEnd || next == nil)
    }

    // MARK: - Feed items

    static func kind(ofType type: String) -> ContentKind {
        switch type {
        case "answer": .answer
        case "article": .article
        case "pin": .pin
        case "question": .question
        case "zvideo", "video": .video
        default: .unknown
        }
    }

    static func isPaid(_ target: JSONValue) -> Bool {
        let info = target["paid_info"]
        if info.isObject, info["type"].nonEmptyString != nil || info["content"].nonEmptyString != nil { return true }
        return ["paid", "paid_column_content"].contains(target["answer_type"].string ?? "")
    }

    static func paidAccess(_ target: JSONValue) -> PaidAccess? {
        guard isPaid(target) else { return nil }
        let info = target["paid_info"]
        let salt = target["answer_type"].string == "paid_column_content" || target["column"]["column_type"].string == "paid_column"
        return PaidAccess(kind: salt ? .paidColumn : .paid, hasPurchased: info["has_purchased"].boolValue,
                          fullHTML: info["content"].nonEmptyString)
    }

    static func paidCard(_ json: JSONValue) -> PaidCard? {
        let d = json["data"]
        guard d.isObject else { return nil }
        let column = d["column"]
        return PaidCard(
            hasOwnership: d["has_ownership"].boolValue || d["has_purchased"].boolValue,
            canSinglePurchase: d["can_single_purchase"].boolValue,
            price: d["price"].intValue,
            columnTitle: column["title"].nonEmptyString,
            columnID: column["id"].idString,
            columnPrice: column["price"].int,
            columnURL: url(column["url"].nonEmptyString),
            columnImageURL: url(column["image_url"].nonEmptyString),
            columnExtra: column["extra"].nonEmptyString,
            columnUpdated: column["updated"].nonEmptyString,
            columnSubscribed: column["has_purchased"].boolValue || column["has_ownership"].boolValue,
            columnAuthor: author(d["author"]),
            recentTitle: column["recent_update"]["content_title"].nonEmptyString,
            recentURL: url(column["recent_update"]["content_url"].nonEmptyString)
        )
    }

    static func column(_ j: JSONValue) -> ColumnDetail {
        ColumnDetail(
            id: j["id"].idString ?? "",
            title: stripTags(j["title"].string),
            intro: plain(j["intro"].nonEmptyString ?? j["description"].nonEmptyString ?? j["excerpt"].string),
            imageURL: url(j["image_url"].nonEmptyString),
            author: author(j["author"]),
            isPaid: j["column_type"].string == "paid_column",
            itemsCount: j["items_count"].int ?? j["articles_count"].intValue,
            followerCount: j["followers"].intValue,
            voteupCount: j["voteup_count"].intValue,
            purchaseCount: j["purchase_count"].intValue,
            updatedAt: j["updated"].date
        )
    }

    static func topicIDs(_ target: JSONValue) -> [String] {
        var ids: [String] = []
        for t in target["topics"].array + target["question"]["topics"].array {
            if let id = t["id"].idString { ids.append(id) }
        }
        for t in target["question"]["bound_topic_ids"].array + target["bound_topic_ids"].array {
            if let id = t.idString { ids.append(id) }
        }
        var seen = Set<String>()
        return ids.filter { seen.insert($0).inserted }
    }

    static func primaryTopic(_ target: JSONValue) -> FeedTopic? {
        for t in target["topics"].array + target["question"]["topics"].array {
            if let id = t["id"].idString, let name = t["name"].nonEmptyString { return FeedTopic(id: id, name: name) }
        }
        return nil
    }

    static func thumbnail(_ target: JSONValue) -> URL? {
        if let s = target["thumbnail"].nonEmptyString { return url(s) }
        for t in target["thumbnail_info"]["thumbnails"].array {
            if t["type"].string != "video", let s = t["url"].nonEmptyString { return url(s) }
        }
        if let s = target["thumbnail_info"]["thumbnails"][0]["url"].nonEmptyString { return url(s) }
        if let s = target["thumbnail_extra_info"]["url"].nonEmptyString { return url(s) }
        if let s = target["image_url"].nonEmptyString { return url(s) }
        if let s = target["title_image"].nonEmptyString { return url(s) }
        return nil
    }

    /// Pin title/excerpt/thumbnail per the spec's rules (both the `content[]` array form and the topic-feed form).
    static func pinParts(_ target: JSONValue, authorName: String?) -> (title: String, excerpt: String, thumb: URL?, votes: Int, comments: Int) {
        var title = ""
        var body = ""
        var thumb: URL?
        let content = target["content"]
        if content.isArray {
            for part in content.array {
                switch part["type"].stringValue {
                case "text":
                    if title.isEmpty, let t = part["title"].nonEmptyString { title = t }
                    if body.isEmpty { body = plain(part["content"].nonEmptyString ?? part["own_text"].nonEmptyString) }
                case "quote":
                    if body.isEmpty { body = plain(part["content"].nonEmptyString ?? part["title"].nonEmptyString) }
                case "link", "link-card", "link_card":
                    if title.isEmpty, let t = part["title"].nonEmptyString { title = plain(t) }
                    if body.isEmpty, let t = part["content"].nonEmptyString ?? part["title"].nonEmptyString { body = plain(t) }
                    if thumb == nil { thumb = url(part["image_url"].nonEmptyString ?? part["thumbnail"].nonEmptyString) }
                case "image":
                    if thumb == nil { thumb = url(part["thumbnail"].nonEmptyString ?? part["url"].nonEmptyString ?? part["original_url"].nonEmptyString) }
                case "video", "zvideo":
                    if title.isEmpty, let t = part["title"].nonEmptyString { title = plain(t) }
                    if thumb == nil { thumb = url(part["thumbnail"].nonEmptyString) }
                default: break
                }
            }
        } else {
            title = target["title"].stringValue
            body = plain(target["plain_content"].string ?? content.string ?? target["excerpt"].string)
        }
        if body.isEmpty { body = plain(target["excerpt_title"].string ?? target["content_html"].string) }
        if body.isEmpty, target["origin_pin"].isObject {
            let origin = target["origin_pin"]
            let originAuthor = author(origin["author"])?.name
            let originParts = pinParts(origin, authorName: originAuthor)
            let originSummary = originParts.excerpt.isEmpty ? originParts.title : originParts.excerpt
            if !originSummary.isEmpty {
                if let originAuthor, !originAuthor.isEmpty, originAuthor != "匿名用户" {
                    body = "转发 @\(originAuthor)：\(originSummary)"
                } else {
                    body = originSummary
                }
            }
            if thumb == nil { thumb = originParts.thumb }
        }
        if title.isEmpty {
            if body.isEmpty {
                if target["is_deleted"].boolValue || target["state"].stringValue.lowercased() == "deleted" {
                    title = "该想法已被删除"
                } else {
                    title = "\(authorName ?? "匿名用户")的想法"
                }
            } else {
                title = String(body.prefix(60))
            }
        }
        let excerpt = body == title ? "" : body
        let counter = target["counter"]
        let votes = target["like_count"].int ?? target["reaction_count"].int ?? counter["applaud"].intValue
        let comments = target["comment_count"].int ?? counter["comment"].intValue
        return (title, excerpt, thumb, votes, comments)
    }

    private static func publicWebURL(for target: JSONValue) -> URL? {
        for raw in [target["url"].nonEmptyString, target["share_url"].nonEmptyString] {
            guard let s = raw, let candidate = url(s),
                  let host = candidate.host?.lowercased(),
                  host != "api.zhihu.com" else { continue }
            return candidate
        }
        return nil
    }

    /// Maps a feed target (answer/article/pin/question/zvideo) into a row. Nil for unsupported types.
    static func feedItem(target: JSONValue, rowID: String? = nil, entry: JSONValue = JSONValue(nil)) -> FeedItem? {
        let type = target["type"].stringValue
        let kind = kind(ofType: type)
        guard kind != .unknown, let targetID = target["id"].idString else { return nil }
        let author = author(target["author"])
        var item = FeedItem(
            id: rowID ?? "\(kind.rawValue)-\(targetID)",
            ref: ContentRef(kind: kind, id: targetID),
            title: ""
        )
        item.author = author
        item.topicIDs = topicIDs(target)
        item.primaryTopic = primaryTopic(target)
        item.isPaid = isPaid(target)
        item.webURL = publicWebURL(for: target)
        let contentHTML = target["content"].nonEmptyString ?? target["content_html"].nonEmptyString ?? target["excerpt_new"].nonEmptyString ?? ""
        item.isPromotion = hasPromotionMarkers(contentHTML)
        lazy var contentPlain = plain(contentHTML) // computed at most once, reused for excerpt fallback and reading time
        item.contentDate = (target["created_time"].exists ? target["created_time"] : target["created"]).date
            ?? target["updated_time"].date ?? target["updated"].date
        item.date = item.contentDate

        switch kind {
        case .answer:
            item.title = stripTags(target["question"]["title"].string ?? target["question"]["name"].string ?? target["title"].string)
            item.excerpt = plain(
                target["excerpt"].nonEmptyString
                    ?? target["excerpt_new"].nonEmptyString
                    ?? target["preview_text"].nonEmptyString
                    ?? entry["excerpt"].nonEmptyString
                    ?? entry["detail_text"].nonEmptyString
            )
            if item.excerpt.isEmpty { item.excerpt = String(contentPlain.prefix(120)) }
            item.voteCount = target["voteup_count"].intValue
            item.commentCount = target["comment_count"].intValue
            item.thumbnailURL = thumbnail(target)
            item.questionID = target["question"]["id"].idString
            item.readMinutes = readMinutes(plainCount: contentPlain.count)
        case .article:
            item.title = stripTags(target["title"].string)
            item.excerpt = plain(
                target["excerpt"].nonEmptyString
                    ?? target["excerpt_new"].nonEmptyString
                    ?? target["preview_text"].nonEmptyString
                    ?? entry["excerpt"].nonEmptyString
                    ?? entry["detail_text"].nonEmptyString
            )
            if item.excerpt.isEmpty { item.excerpt = String(contentPlain.prefix(120)) }
            item.voteCount = target["voteup_count"].intValue
            item.commentCount = target["comment_count"].intValue
            item.thumbnailURL = thumbnail(target)
            item.readMinutes = readMinutes(plainCount: contentPlain.count)
        case .pin:
            let parts = pinParts(target, authorName: author?.name)
            item.title = parts.title
            item.excerpt = parts.excerpt
            item.thumbnailURL = parts.thumb
            if target["content"].array.contains(where: { $0["type"].string == "video" || $0["type"].string == "zvideo" }) { item.isVideo = true }
            item.voteCount = parts.votes
            item.commentCount = parts.comments
            item.isPromotion = hasPromotionMarkers(target["content_html"].stringValue)
        case .question:
            item.title = stripTags(target["title"].string ?? target["name"].string)
            item.excerpt = plain(target["excerpt"].string)
            item.commentCount = target["comment_count"].intValue
            item.questionID = targetID
            let stats = target["reaction"]["statistics"]
            item.questionFollowerCount = target["follower_count"].int ?? stats["question_follower_count"].int
            item.questionAnswerCount = target["answer_count"].int ?? stats["question_answer_count"].int
        case .video:
            item.title = stripTags(target["title"].string)
            item.excerpt = plain(target["description"].string ?? target["excerpt"].string)
            item.voteCount = target["vote_count"].int ?? target["voteup_count"].intValue
            item.commentCount = target["comment_count"].intValue
            item.thumbnailURL = thumbnail(target) ?? url(target["video"]["thumbnail"].string)
        default: break
        }
        if entry.isObject {
            if entry["promotion_extra"].isMeaningful || entry["ad_info"].isMeaningful || entry["monitor_urls"].isMeaningful {
                item.isAd = true
            }
        }
        return item
    }

    /// Maps one `data[]` entry of recommend / moments / topic feeds. A `feed_group` yields several rows.
    static func feedItems(entry: JSONValue, following: Bool = false) -> [FeedItem] {
        let type = entry["type"].stringValue
        switch type {
        case "feed_group":
            let children = !entry["list"].array.isEmpty ? entry["list"].array : entry["feeds"].array
            var flattened = children.flatMap { feedItems(entry: $0, following: following) }
            if following {
                let parentActors = entry["actors"]
                let parentActor = author(parentActors[0].exists ? parentActors[0] : entry["actor"])
                var parentAction = entry["action_text_tpl"].nonEmptyString?.replacingOccurrences(of: "{}", with: "")
                    ?? entry["action_text"].stringValue
                if parentAction.isEmpty { parentAction = entry["moment_desc"].stringValue }
                if let name = parentActor?.name, parentAction.hasPrefix(name) {
                    parentAction = String(parentAction.dropFirst(name.count))
                }
                let parentDate = entry["created_time"].date ?? entry["updated_time"].date
                for index in flattened.indices {
                    if flattened[index].actor == nil { flattened[index].actor = parentActor }
                    if flattened[index].actionText == nil, !parentAction.isEmpty { flattened[index].actionText = parentAction }
                    if flattened[index].date == nil { flattened[index].date = parentDate }
                }
            }
            return flattened
        case "invited_answer", "tab_list", "feed_item_index_group":
            return []
        case "feed_advert":
            let creative = entry["ad"]["creatives"][0]
            var item = FeedItem(
                id: entry["id"].idString ?? "ad-\(UUID().uuidString)",
                ref: ContentRef(kind: .unknown, id: entry["id"].idString ?? "ad"),
                title: creative["title"].string ?? entry["action_text"].string ?? "广告"
            )
            item.excerpt = creative["description"].stringValue
            item.isAd = true
            return [item]
        default:
            break
        }
        let target = entry["target"]
        guard target.exists else {
            var item = FeedItem(
                id: entry["id"].idString ?? "ad-\(UUID().uuidString)",
                ref: ContentRef(kind: .unknown, id: entry["id"].idString ?? "ad"),
                title: "广告"
            )
            item.isAd = true
            return [item]
        }
        let rowID = entry["id"].idString
        guard var item = feedItem(target: target, rowID: rowID, entry: entry) else { return [] }
        if !item.isPromotion {
            let action = entry["action_text"].stringValue
            if action.contains("感兴趣") || action.contains("购买") { item.isPromotion = true }
        }
        if following {
            let actors = entry["actors"]
            let actorJSON = actors[0].exists ? actors[0] : entry["actor"]
            item.actor = author(actorJSON)
            var action = entry["action_text_tpl"].nonEmptyString?.replacingOccurrences(of: "{}", with: "")
                ?? entry["action_text"].stringValue
            if action.isEmpty { action = entry["moment_desc"].stringValue }
            if let name = item.actor?.name, action.hasPrefix(name) { action = String(action.dropFirst(name.count)) }
            item.actionText = action.isEmpty ? nil : action
            item.date = entry["created_time"].date ?? entry["updated_time"].date ?? item.date
        }
        return [item]
    }

    static func feedPage(_ j: JSONValue, following: Bool = false) -> Page<FeedItem> {
        page(j, items: j["data"].array.flatMap { feedItems(entry: $0, following: following) })
    }

    // MARK: - Hot list

    static func hotItems(_ j: JSONValue) -> [HotItem] {
        var result: [HotItem] = []
        for entry in j["data"].array {
            let target = entry["target"]
            var qid: String?
            var title = ""
            var excerpt = ""
            var answerCount = 0
            var heat = entry["detail_text"].stringValue
            var thumb = url(entry["children"][0]["thumbnail"].string)
            if target["title_area"].exists {
                // Newer card format.
                title = target["title_area"]["text"].stringValue
                excerpt = target["excerpt_area"]["text"].stringValue
                if heat.isEmpty { heat = target["metrics_area"]["text"].stringValue }
                if thumb == nil { thumb = url(target["image_area"]["url"].string) }
                qid = ContentLinks.ref(fromLink: target["link"]["url"].stringValue).flatMap { $0.kind == .question ? $0.id : nil }
                    ?? entry["card_id"].string.flatMap { $0.hasPrefix("Q_") ? String($0.dropFirst(2)) : nil }
            } else if target["type"].string == "question" {
                qid = target["id"].idString
                title = target["title"].stringValue
                excerpt = plain(target["excerpt"].string)
                answerCount = target["answer_count"].intValue
            } else if target["question"].exists {
                qid = target["question"]["id"].idString
                title = target["question"]["title"].stringValue
                excerpt = plain(target["excerpt"].string)
            }
            guard let qid, !title.isEmpty else { continue }
            result.append(HotItem(rank: result.count + 1, questionID: qid, title: stripTags(title), excerpt: excerpt,
                                  heatText: heat, answerCount: answerCount, thumbnailURL: thumb))
        }
        return result
    }

    // MARK: - Daily

    static func dailyDay(_ j: JSONValue) -> DailyDay {
        DailyDay(date: j["date"].stringValue, stories: j["stories"].array.compactMap { s in
            guard let id = s["id"].idString else { return nil }
            return DailyStory(id: id, title: s["title"].stringValue, hint: s["hint"].stringValue,
                              imageURL: url(s["images"][0].string ?? s["image"].string))
        })
    }

    static func dailyDetail(_ j: JSONValue, id: String) -> DailyStoryDetail {
        DailyStoryDetail(id: j["id"].idString ?? id, title: j["title"].stringValue, bodyHTML: j["body"].stringValue,
                         imageURL: url(j["image"].string ?? j["images"][0].string),
                         shareURL: url(j["share_url"].string ?? j["url"].string))
    }

    // MARK: - Details

    static func answer(_ j: JSONValue) -> AnswerDetail {
        let relation = j["reaction"]["relation"]
        let vote = relation["vote"].stringValue.lowercased()
        return AnswerDetail(
            id: j["id"].idString ?? "",
            questionID: j["question"]["id"].idString ?? "",
            questionTitle: stripTags(j["question"]["title"].string),
            author: author(j["author"]) ?? .anonymous,
            contentHTML: j["content"].stringValue,
            voteCount: j["voteup_count"].intValue,
            commentCount: j["comment_count"].intValue,
            createdAt: j["created_time"].date,
            updatedAt: j["updated_time"].date,
            isVoted: vote == "up" || j["relationship"]["voting"].int == 1,
            isDownvoted: vote == "down" || j["relationship"]["voting"].int == -1,
            isFavorited: relation["faved"].boolValue || j["relationship"]["is_favorited"].boolValue,
            paid: paidAccess(j),
            ipInfo: ipInfo(j),
            favoriteCount: favoriteCount(j)
        )
    }

    private static func favoriteCount(_ j: JSONValue) -> Int {
        j["favlists_count"].int ?? j["reaction"]["statistics"]["favorites"].int ?? 0
    }

    static func article(_ j: JSONValue) -> ArticleDetail {
        let vote = j["reaction"]["relation"]["vote"].stringValue.lowercased()
        return ArticleDetail(
            id: j["id"].idString ?? "",
            title: stripTags(j["title"].string),
            author: author(j["author"]) ?? .anonymous,
            contentHTML: j["content"].stringValue,
            voteCount: j["voteup_count"].intValue,
            commentCount: j["comment_count"].intValue,
            createdAt: (j["created"].exists ? j["created"] : j["created_time"]).date,
            updatedAt: (j["updated"].exists ? j["updated"] : j["updated_time"]).date,
            columnTitle: j["column"]["title"].nonEmptyString,
            columnID: j["column"]["id"].idString,
            imageURL: url(j["image_url"].nonEmptyString ?? j["title_image"].string),
            isVoted: vote == "up" || j["relationship"]["voting"].int == 1 || j["voting"].int == 1,
            isFavorited: j["reaction"]["relation"]["faved"].boolValue || j["relationship"]["is_favorited"].boolValue,
            paid: paidAccess(j),
            ipInfo: ipInfo(j),
            favoriteCount: favoriteCount(j)
        )
    }

    static func topicRefs(_ j: JSONValue) -> [TopicRef] {
        j.array.compactMap { t in
            guard let id = t["id"].idString, let name = t["name"].nonEmptyString else { return nil }
            return TopicRef(id: id, name: name)
        }
    }

    static func question(_ j: JSONValue) -> QuestionDetail {
        QuestionDetail(
            id: j["id"].idString ?? "",
            title: stripTags(j["title"].string),
            detailHTML: j["detail"].stringValue,
            followerCount: j["follower_count"].intValue,
            answerCount: j["answer_count"].intValue,
            visitCount: j["visit_count"].int ?? j["read_count"].intValue,
            topics: topicRefs(j["topics"]),
            isFollowing: j["relationship"]["is_following"].bool ?? j["is_following"].boolValue
        )
    }

    static func answerSummary(entry: JSONValue) -> AnswerSummary? {
        let target = entry["target"].exists ? entry["target"] : (entry["object"].exists ? entry["object"] : entry)
        guard target["type"].string == nil || target["type"].string == "answer", let id = target["id"].idString else { return nil }
        var excerpt = plain(target["excerpt"].string)
        if excerpt.isEmpty { excerpt = String(plain(target["content"].string).prefix(160)) }
        return AnswerSummary(
            id: id,
            author: author(target["author"]) ?? .anonymous,
            excerpt: excerpt,
            voteCount: target["voteup_count"].intValue,
            commentCount: target["comment_count"].intValue,
            createdAt: target["created_time"].date ?? target["created"].date ?? target["updated_time"].date,
            thumbnailURL: thumbnail(target)
        )
    }

    private static func parsePinBody(_ j: JSONValue) -> (
        text: String,
        links: [CommentLink],
        linkCards: [PinLinkCard],
        images: [URL],
        videos: [PinVideo],
        unsupportedKinds: [String]
    ) {
        var texts: [String] = []
        var links: [CommentLink] = []
        var linkCards: [PinLinkCard] = []
        var images: [URL] = []
        var videos: [PinVideo] = []
        var unsupportedKinds: [String] = []
        for part in j["content"].array {
            let type = part["type"].stringValue
            switch type {
            case "text":
                let title = part["title"].stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
                let rawContent = part["content"].nonEmptyString ?? part["own_text"].nonEmptyString ?? ""
                let parsed = richTextBody(rawContent, preserveParagraphs: true)
                if !title.isEmpty, !parsed.text.hasPrefix(title) { texts.append(title) }
                if !parsed.text.isEmpty { texts.append(parsed.text) }
                links.append(contentsOf: parsed.links)
            case "quote":
                let rawQuote = part["content"].nonEmptyString ?? part["title"].nonEmptyString ?? ""
                let parsed = richTextBody(rawQuote, preserveParagraphs: true)
                if !parsed.text.isEmpty { texts.append(parsed.text) }
                links.append(contentsOf: parsed.links)
                if let u = url(part["url"].nonEmptyString ?? part["link"].nonEmptyString) {
                    let cardTitle = plain(part["title"].nonEmptyString ?? part["content"].nonEmptyString)
                    linkCards.append(PinLinkCard(
                        title: cardTitle.isEmpty ? (u.host ?? u.absoluteString) : cardTitle,
                        url: u,
                        imageURL: url(part["image_url"].nonEmptyString ?? part["thumbnail"].nonEmptyString),
                        subtype: "quote"
                    ))
                }
            case "link", "link-card", "link_card":
                let cardURL = url(part["url"].nonEmptyString ?? part["link"].nonEmptyString)
                let cardTitle = plain(part["title"].nonEmptyString ?? part["content"].nonEmptyString)
                if let cardURL {
                    linkCards.append(PinLinkCard(
                        title: cardTitle.isEmpty ? (cardURL.host ?? cardURL.absoluteString) : cardTitle,
                        url: cardURL,
                        imageURL: url(part["image_url"].nonEmptyString ?? part["thumbnail"].nonEmptyString),
                        subtype: part["subtype"].nonEmptyString
                    ))
                } else if !cardTitle.isEmpty {
                    texts.append(cardTitle)
                }
            case "image":
                if let u = url(part["original_url"].nonEmptyString ?? part["url"].nonEmptyString ?? part["thumbnail"].nonEmptyString) {
                    images.append(u)
                }
            case "video", "zvideo":
                if let video = pinVideo(part) {
                    videos.append(video)
                } else if let u = url(part["url"].nonEmptyString ?? part["link"].nonEmptyString) {
                    let videoTitle = plain(part["title"].nonEmptyString)
                    linkCards.append(PinLinkCard(
                        title: videoTitle.isEmpty ? "视频" : videoTitle,
                        url: u,
                        imageURL: url(part["thumbnail"].nonEmptyString),
                        subtype: "video"
                    ))
                } else if !unsupportedKinds.contains(type) {
                    unsupportedKinds.append(type)
                }
            default:
                if let cardURL = url(part["url"].nonEmptyString ?? part["link"].nonEmptyString) {
                    let cardTitle = plain(part["title"].nonEmptyString ?? part["content"].nonEmptyString)
                    linkCards.append(PinLinkCard(
                        title: cardTitle.isEmpty ? (cardURL.host ?? cardURL.absoluteString) : cardTitle,
                        url: cardURL,
                        imageURL: url(part["image_url"].nonEmptyString ?? part["thumbnail"].nonEmptyString),
                        subtype: type.isEmpty ? nil : type
                    ))
                } else if let rawFallback = part["content"].nonEmptyString ?? part["title"].nonEmptyString {
                    let parsed = richTextBody(rawFallback, preserveParagraphs: true)
                    if !parsed.text.isEmpty { texts.append(parsed.text) }
                    links.append(contentsOf: parsed.links)
                }
                if !type.isEmpty, !unsupportedKinds.contains(type) {
                    unsupportedKinds.append(type)
                }
            }
        }
        if texts.isEmpty && linkCards.isEmpty {
            let fallbackHTML = j["content_html"].nonEmptyString
                ?? j["excerpt_title"].nonEmptyString
                ?? j["plain_content"].nonEmptyString
                ?? ""
            let fallback = richTextBody(fallbackHTML, preserveParagraphs: true)
            if !fallback.text.isEmpty {
                texts = [fallback.text]
                links = fallback.links
            }
        }
        return (texts.joined(separator: "\n\n"), links, linkCards, images, videos, unsupportedKinds)
    }

    static func originPin(_ j: JSONValue) -> OriginPin? {
        guard j.isObject,
              j["id"].idString != nil || !j["content"].array.isEmpty || j["is_deleted"].boolValue
        else { return nil }
        let body = parsePinBody(j)
        let isDeleted = j["is_deleted"].boolValue || j["state"].stringValue.lowercased() == "deleted"
        return OriginPin(
            id: j["id"].idString ?? "",
            author: author(j["author"]) ?? .anonymous,
            text: body.text,
            links: body.links,
            linkCards: body.linkCards,
            imageURLs: body.images,
            videos: body.videos,
            isDeleted: isDeleted,
            hasUnsupportedContent: !body.unsupportedKinds.isEmpty
        )
    }

    static func pin(_ j: JSONValue) -> PinDetail {
        let body = parsePinBody(j)
        let origin = originPin(j["origin_pin"])
        let rawSource = j["source_pin_id"].idString
        let sourcePinID = (rawSource != nil && rawSource != "0") ? rawSource : nil
        let isDeleted = j["is_deleted"].boolValue || j["state"].stringValue.lowercased() == "deleted"
        return PinDetail(
            id: j["id"].idString ?? "",
            author: author(j["author"]) ?? .anonymous,
            text: body.text,
            links: body.links,
            linkCards: body.linkCards,
            imageURLs: body.images,
            videos: body.videos,
            originPin: origin,
            sourcePinID: sourcePinID,
            isDeleted: isDeleted,
            hasUnsupportedContent: !body.unsupportedKinds.isEmpty,
            unsupportedKinds: body.unsupportedKinds,
            createdAt: j["created"].date,
            likeCount: j["like_count"].intValue,
            commentCount: j["comment_count"].intValue,
            topics: topicRefs(j["topics"]),
            isVoted: j["reaction"]["relation"]["vote"].stringValue.lowercased() == "up"
                || j["relationship"]["voting"].int == 1
                || j["virtuals"]["is_liked"].boolValue
                || j["reaction"]["relation"]["liked"].boolValue,
            isFollowingAuthor: j["author"]["is_following"].boolValue
                || j["author"]["relationship"]["is_following"].boolValue,
            isOwn: j["self_create"].boolValue || j["reaction"]["relation"]["is_author"].boolValue
        )
    }

    /// Best stream of a pin's video: HD, else SD, else LD.
    static func pinVideo(_ part: JSONValue) -> PinVideo? {
        let streams = part["playlist"].array
        let ranked = ["fhd", "hd", "sd", "ld"].compactMap { quality in streams.first { $0["quality"].string == quality } }
        guard let stream = ranked.first ?? streams.first, let src = url(stream["url"].nonEmptyString) else { return nil }
        return PinVideo(url: src, poster: url(part["thumbnail"].nonEmptyString),
                        width: part["width"].double, height: part["height"].double, duration: part["duration"].int)
    }

    // MARK: - Comments

    static func commentText(_ html: String) -> String { commentBody(html).text }

    /// `comment_img` / `comment_gif` / `comment_sticker` anchors → attachments. A sticker whose code
    /// ("[赞同]") has local artwork stays in the text as that code and is drawn inline.
    static func commentAttachments(_ html: String) -> (html: String, images: [CommentImage]) {
        guard html.contains("comment_") else { return (html, []) }
        let ns = html as NSString
        let matches = commentAttachmentRegex.matches(in: html, range: NSRange(location: 0, length: ns.length))
        guard !matches.isEmpty else { return (html, []) }
        var out = ""
        var last = 0
        var images: [CommentImage] = []
        for match in matches {
            out += ns.substring(with: NSRange(location: last, length: match.range.location - last))
            last = match.range.location + match.range.length
            let rawAttrs = ns.substring(with: match.range(at: 1))
            let attrs = htmlAttributes(rawAttrs)
            let isSticker = ns.substring(with: match.range(at: 2)).lowercased() == "sticker"
            let inner = plain(ns.substring(with: match.range(at: 3))).trimmingCharacters(in: .whitespaces)
            if isSticker, ZhihuEmoji.isKnown(inner) {
                out += inner
                continue
            }
            if let url = ReaderHTMLParser.normalizedURL(attrs["href"]), LinkOpener.isWebURL(url) {
                images.append(CommentImage(url: url, width: attrs["data-width"].flatMap(Double.init),
                                           height: attrs["data-height"].flatMap(Double.init), isSticker: isSticker))
            } else {
                out += isSticker ? "[表情]" : "[图片]"
            }
        }
        out += ns.substring(from: last)
        return (out, images)
    }

    /// HTML → plain text plus its links (web links, `@mentions`, `zhihu://` links), in the order they appear.
    /// Used by both comments and pins (想法).
    static func richTextBody(_ html: String, preserveParagraphs: Bool = false) -> (text: String, links: [CommentLink]) {
        var s = html
        var links: [CommentLink] = []
        if s.contains("<a") || s.contains("<A") {
            let ns = s as NSString
            let matches = anchorRegex.matches(in: s, range: NSRange(location: 0, length: ns.length))
            var out = ""
            var last = 0
            for match in matches {
                out += ns.substring(with: NSRange(location: last, length: match.range.location - last))
                let rawAttrs = ns.substring(with: match.range(at: 1))
                let inner = ns.substring(with: match.range(at: 2))
                let attrs = htmlAttributes(rawAttrs)
                let cleanedInner = plain(inner)
                let innerNS = cleanedInner as NSString
                var label = whitespaceCollapseRegex
                    .stringByReplacingMatches(in: cleanedInner, range: NSRange(location: 0, length: innerNS.length), withTemplate: " ")
                    .trimmingCharacters(in: .whitespaces)
                if let url = ReaderHTMLParser.anchorURL(from: attrs) {
                    // Zhihu shortens long bare links ("www.bilibili.com/video/…"): show something readable.
                    if label.isEmpty { label = url.absoluteString }
                    links.append(CommentLink(text: label, url: url))
                }
                out += label.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
                last = match.range.location + match.range.length
            }
            out += ns.substring(from: last)
            s = out
        }
        return (preserveParagraphs ? formattedPlain(s) : plain(s), links)
    }

    private static func htmlAttributes(_ raw: String) -> [String: String] {
        var result: [String: String] = [:]
        let ns = raw as NSString
        for match in attrPairRegex.matches(in: raw, range: NSRange(location: 0, length: ns.length)) {
            let key = ns.substring(with: match.range(at: 1)).lowercased()
            let valueRange = match.range(at: 2).location != NSNotFound ? match.range(at: 2) : match.range(at: 3)
            if valueRange.location != NSNotFound {
                result[key] = ReaderHTMLParser.decodeEntities(ns.substring(with: valueRange))
            }
        }
        return result
    }

    /// Comment HTML → plain text plus its links (web links, @mentions), in the order they appear.
    /// A link keeps its own text in `text`; its URL is the one the reader would open (http(s) only,
    /// `link.zhihu.com/?target=` unwrapped), so other schemes stay plain text.
    static func commentBody(_ html: String) -> (text: String, links: [CommentLink]) {
        richTextBody(commentAttachments(html).html)
    }

    static func comment(_ j: JSONValue) -> Comment {
        let extracted = commentAttachments(j["content"].stringValue)
        let body = richTextBody(extracted.html)
        return Comment(
            id: j["id"].idString ?? "",
            author: author(j["author"]) ?? .anonymous,
            content: body.text,
            links: body.links,
            images: extracted.images,
            likeCount: j["like_count"].intValue,
            isLiked: j["liked"].boolValue,
            createdAt: j["created_time"].date,
            isAuthor: j["is_author"].boolValue,
            replyToName: j["reply_to_author"]["name"].nonEmptyString,
            childCount: j["child_comment_count"].intValue,
            childPreview: j["child_comments"].array.filter { !$0["is_delete"].boolValue }.map(comment),
            // Comments carry the region as a tag: comment_tag[{type: "ip_info", text: "上海"}].
            ipInfo: j["comment_tag"].array.first { $0["type"].string == "ip_info" }?["text"].nonEmptyString
        )
    }

    static func commentPage(_ j: JSONValue) -> Page<Comment> {
        let items = j["data"].array.filter { !$0["is_delete"].boolValue }.map(comment)
        var result = page(j, items: items)
        // Closed comments keep returning is_end=false with changing `next` links.
        if j["comment_status"]["type"].int == 1 { result.next = nil; result.isEnd = true }
        return result
    }

    // MARK: - Search

    static func searchResult(_ entry: JSONValue) -> SearchResult? {
        guard entry["type"].string == "search_result" else { return nil }
        let object = entry["object"]
        let highlightTitle = entry["highlight"]["title"].string
        switch object["type"].stringValue {
        case "people":
            return .person(person(object))
        case "topic":
            return .topic(topic(object))
        default:
            guard var item = feedItem(target: object) else { return nil }
            if let h = highlightTitle, !h.isEmpty {
                item.title = stripTags(h)
            }
            if item.excerpt.isEmpty { item.excerpt = stripTags(entry["highlight"]["description"].string) }
            let keyword = highlightKeyword(highlightTitle) ?? highlightKeyword(entry["highlight"]["description"].string)
            return .content(item, highlight: keyword)
        }
    }

    static func searchPage(_ j: JSONValue) -> Page<SearchResult> {
        let entries = j["data"].array.filter { $0["type"].string == "search_result" }
        let sorted = entries.contains { $0["index"].exists }
            ? entries.enumerated().sorted { ($0.element["index"].int ?? $0.offset) < ($1.element["index"].int ?? $1.offset) }.map(\.element)
            : entries
        return page(j, items: sorted.compactMap(searchResult))
    }

    // MARK: - Topics, collections, history, notifications

    static func topic(_ j: JSONValue) -> TopicDetail {
        TopicDetail(
            id: j["id"].idString ?? j["topic_id"].idString ?? "",
            name: stripTags(j["name"].string),
            intro: stripTags(j["excerpt"].string ?? j["introduction"].string),
            avatarURL: url(j["avatar_url"].string),
            followerCount: j["followers_count"].int ?? j["follower_count"].intValue,
            questionCount: j["questions_count"].int ?? j["top_answer_count"].intValue,
            isFollowing: j["is_following"].boolValue
        )
    }

    static func collectionFolder(_ j: JSONValue) -> CollectionFolder? {
        guard let id = j["id"].idString else { return nil }
        return CollectionFolder(
            id: id,
            title: j["title"].stringValue,
            itemCount: j["item_count"].int ?? j["answer_count"].intValue,
            isPublic: j["is_public"].bool ?? true,
            updatedAt: j["updated_time"].date
        )
    }

    static func collectionItems(_ j: JSONValue) -> Page<FeedItem> {
        let items: [FeedItem] = j["data"].array.compactMap { entry in
            let target = entry["content"].exists ? entry["content"] : entry["target"]
            guard var item = feedItem(target: target) else { return nil }
            if let created = entry["created"].date { item.date = created }
            return item
        }
        return page(j, items: items)
    }

    static func historyItem(_ j: JSONValue) -> HistoryItem? {
        let data = j["data"]
        let extra = data["extra"]
        let contentType = extra["content_type"].stringValue
        let content = data["content"]
        let links = [data["action"]["url"].stringValue, data["header"]["action"]["url"].stringValue]

        var ref: ContentRef?
        var personToken: String?
        if ["people", "member", "user"].contains(contentType) {
            // 用户 entries: the profile url carries the url token; content_token is the fallback.
            let fromLink = links.compactMap { link -> String? in
                guard let url = URL(string: link) else { return nil }
                let parts = url.pathComponents.filter { $0 != "/" }
                guard let i = parts.firstIndex(where: { $0 == "people" || $0 == "member" }), parts.count > i + 1 else { return nil }
                return parts[i + 1]
            }.first
            guard let token = fromLink ?? extra["content_token"].idString else { return nil }
            personToken = token
            ref = ContentRef(kind: .unknown, id: token)
        } else if let token = extra["content_token"].idString {
            let kind: ContentKind = switch contentType {
            case "answer": .answer
            case "article": .article
            case "pin": .pin
            case "question": .question
            case "zvideo", "video": .video
            default: .unknown
            }
            if kind != .unknown { ref = ContentRef(kind: kind, id: token) }
        }
        if ref == nil { ref = links.compactMap(ContentLinks.ref(fromLink:)).first }
        guard let ref else { return nil }

        let texts = data["matrix"].array.compactMap { $0["data"]["text"].string }.map { stripTags($0) }
        let matrix = HistoryMatrix.parse(texts)
        let summary = stripTags(content["summary"].string).replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
        return HistoryItem(ref: ref, title: stripTags(data["header"]["title"].string),
                           authorName: stripTags(content["author_name"].string),
                           readAt: extra["read_time"].date ?? Date(),
                           excerpt: summary.isEmpty ? nil : summary,
                           thumbnailURL: url(content["cover_image"].nonEmptyString),
                           metricsText: matrix.metrics,
                           progress: matrix.progress,
                           personToken: personToken)
    }

    static func notification(_ j: JSONValue) -> NotificationItem? {
        if j["type"].string == "empty" { return nil }
        let head = j["head"]
        let content = j["content"]
        let source = j["target_source"]
        let who = stripTags(head["author"]["name"].string)
        let candidates = [content["title"], content["sub_title"], content["text"]].compactMap { $0.nonEmptyString }
        let what = candidates.first { $0 != who } ?? candidates.first ?? ""
        let target = [source["text"], source["top_text"], content["sub_text"], content["abstract_text"], source["sub_text"]]
            .compactMap { $0.nonEmptyString }.first { $0 != what } ?? ""
        let link = [source["target_link"], content["target_link"], head["target_link"]].compactMap { $0.nonEmptyString }
        return NotificationItem(
            id: j["unique_id"].idString ?? j["id"].idString ?? UUID().uuidString,
            who: who,
            what: stripTags(what),
            target: stripTags(target),
            ref: link.compactMap(ContentLinks.ref(fromLink:)).first,
            date: j["created"].date ?? j["created_str"].date,
            isUnread: !j["is_read"].boolValue,
            avatarURL: avatar(head["avatar_url"].string ?? head["author"]["avatar_url"].string)
        )
    }
}

/// Maps Zhihu links (web, api and `zhihu://`) to content references.
enum ContentLinks {
    static func ref(fromLink link: String) -> ContentRef? {
        guard !link.isEmpty else { return nil }
        if link.hasPrefix("zhihu://") {
            let rest = link.dropFirst("zhihu://".count).split(separator: "?").first.map(String.init) ?? ""
            let parts = rest.split(separator: "/").map(String.init)
            if parts.count >= 4, parts[0] == "comment", parts[1] == "list" {
                return make(parts[2], parts[3])
            }
            if parts.count >= 2 { return make(parts[0], parts[1]) }
            return nil
        }
        guard let url = URL(string: link), let host = url.host else { return nil }
        if host == "link.zhihu.com",
           let target = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "target" })?.value {
            return ref(fromLink: target)
        }
        let parts = url.pathComponents.filter { $0 != "/" }
        guard !parts.isEmpty else { return nil }
        var i = 0
        if parts[0] == "api", parts.count > 1 { i = 1 }
        if parts[i].hasPrefix("v"), parts.count > i + 1, Double(parts[i].dropFirst()) != nil { i += 1 }
        if parts[i] == "appview", parts.count > i + 2 { return make(parts[i + 1], parts[i + 2]) }
        if parts[i] == "oia", parts.count > i + 2 { return make(parts[i + 1], parts[i + 2]) }
        if parts[i] == "question", parts.count > i + 3, parts[i + 2] == "answer" { return ContentRef(kind: .answer, id: parts[i + 3]) }
        if parts.count > i + 1 { return make(parts[i], parts[i + 1]) }
        return nil
    }

    private static func make(_ type: String, _ id: String) -> ContentRef? {
        let kind: ContentKind
        switch type {
        case "answer", "answers": kind = .answer
        case "p", "article", "articles": kind = .article
        case "pin", "pins": kind = .pin
        case "question", "questions": kind = .question
        case "zvideo", "zvideos", "video": kind = .video
        default: return nil
        }
        guard !id.isEmpty, id.allSatisfy(\.isNumber) else { return nil }
        return ContentRef(kind: kind, id: id)
    }
}
