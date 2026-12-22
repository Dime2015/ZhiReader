import Foundation

extension LiveZhihuService {
    static let personInclude = "allow_message,is_followed,is_following,is_org,is_blocking,badge_v2,answer_count,follower_count,following_count,articles_count,question_count,pins_count,voteup_count,thanked_count,cover_url,ip_info,zvideo_count,columns_count,following_question_count,following_topic_count,following_favlists_count"
    static let memberAnswersInclude = "data[*].is_normal,admin_closed_comment,reward_info,is_collapsed,annotation_action,annotation_detail,collapse_reason,collapsed_by,suggest_edit,comment_count,thanks_count,can_comment,content,attachment,voteup_count,reshipment_settings,comment_permission,created_time,updated_time,review_info,excerpt,paid_info,reaction_instruction,is_labeled,label_info,relationship.is_authorized,voting,is_author,is_thanked,is_nothelp,author.badge_v2"
    static let memberArticlesInclude = "data[*].comment_count,suggest_edit,is_normal,thumbnail_extra_info,thumbnail,can_comment,comment_permission,admin_closed_comment,content,voteup_count,created,updated,upvoted_followees,voting,review_info,reaction_instruction,is_labeled,label_info,author.badge_v2;data[*].vessay_info;data[*].author.badge[?(type=best_answerer)].topics;"
    static let followeesInclude = "data[*].answer_count,articles_count,gender,follower_count,is_followed,is_following,badge[?(type=best_answerer)].topics"
    static let followingQuestionsInclude = "data[*].created,answer_count,follower_count,author"
    static let followingTopicsInclude = "data.topic.introduction"
    static let memberPinsInclude = "data[*].like_count,comment_count,created,updated,content"
    static let memberQuestionsInclude = "data[*].created,answer_count,follower_count,author,visit_count,comment_count,detail,relationship,topics,voteup_count"

    func search(query: String, type: SearchType, sort: SearchSort, time: SearchTime, next: URL?) async throws -> Page<SearchResult> {
        let include = "data[*].highlight,object,type"
        if let next {
            return ZhihuMapper.searchPage(try await get(ZhihuURL.settingInclude(next, include)))
        }
        let t: String
        var vertical: String?
        switch type {
        case .general: t = "general"
        case .answer: t = "general"; vertical = "answer"
        case .article: t = "general"; vertical = "article"
        case .people: t = "people"
        case .topic: t = "topic"
        }
        let general = t == "general"
        let filtered = general && (vertical != nil || sort != .default || time != .any)
        var params: [(String, String)] = [
            ("gk_version", "gz-gaokao"), ("t", t), ("q", query), ("correction", "1"), ("offset", "0"), ("limit", "20"),
            ("search_source", filtered ? "Filter" : "Normal"), ("show_all_topics", t == "topic" ? "1" : "0"),
        ]
        if let vertical {
            params.append(("vertical", vertical))
            params.append(("vertical_info", "0,0,0,0,0,0,0,0,0,0,0,0"))
        }
        if general, sort != .default { params.append(("sort", sort.rawValue)) }
        if general, time != .any { params.append(("time_interval", time.rawValue)) }
        params.append(("include", include))
        let url = ZhihuURL.make("https://www.zhihu.com/api/v4/search_v3", query: params, spaceAsPlus: true)
        return ZhihuMapper.searchPage(try await get(url))
    }

    func person(urlToken: String) async throws -> Person {
        let url = ZhihuURL.make("https://api.zhihu.com/people/\(segment(urlToken))", query: [("include", Self.personInclude)])
        let json = try await get(url)
        guard json["id"].exists || json["url_token"].exists else { throw ZhihuError.decoding("用户") }
        var person = ZhihuMapper.person(json)
        if person.urlToken.isEmpty { person.urlToken = urlToken }
        return person
    }

    func personContent(urlToken: String, kind: ContentKind, sort: PersonContentSort, next: URL?) async throws -> Page<FeedItem> {
        let m = segment(urlToken)
        let first: URL
        let include: String
        switch kind {
        case .answer:
            include = Self.memberAnswersInclude
            first = ZhihuURL.make("https://www.zhihu.com/api/v4/members/\(m)/answers", query: [("sort_by", sort.rawValue), ("include", include)])
        case .article:
            include = Self.memberArticlesInclude
            first = ZhihuURL.make("https://www.zhihu.com/api/v4/members/\(m)/articles", query: [("sort_by", sort.rawValue), ("include", include)])
        case .pin:
            include = Self.memberPinsInclude
            first = ZhihuURL.make("https://www.zhihu.com/api/v4/v2/pins/\(m)/moments", query: [("include", include)])
        case .question:
            include = Self.memberQuestionsInclude
            first = ZhihuURL.make("https://www.zhihu.com/api/v4/members/\(m)/questions", query: [("include", include)])
        case .video:
            // Videos are video 想法 now; the list is newest first.
            include = Self.memberPinsInclude
            first = ZhihuURL.make("https://www.zhihu.com/api/v4/members/\(m)/zvideos", query: [("limit", "20")])
        default:
            throw ZhihuError.decoding("不支持的内容类型")
        }
        let json = try await get(pagedURL(next: next, first: first, include: include))
        // Items are either bare targets or wrapped in `target`.
        let items = json["data"].array.compactMap { entry -> FeedItem? in
            let target = entry["target"].exists ? entry["target"] : entry
            return ZhihuMapper.feedItem(target: target)
        }
        return ZhihuMapper.page(json, items: items)
    }

    func personActivities(urlToken: String, next: URL?) async throws -> Page<FeedItem> {
        let first = ZhihuURL.make("https://www.zhihu.com/api/v3/moments/\(segment(urlToken))/activities", query: [("limit", "10"), ("desktop", "true")])
        let url = Self.momentsPageURL(next: next, first: first, include: nil)
        let json = try await get(url)
        let items = json["data"].array.flatMap { ZhihuMapper.feedItems(entry: $0, following: true) }
        return ZhihuMapper.page(json, items: items)
    }

    func personColumns(urlToken: String, next: URL?) async throws -> Page<ColumnDetail> {
        let include = "data[*].column.intro,followers,articles_count,items_count,voteup_count,column_type,purchase_count,updated"
        let first = ZhihuURL.make("https://www.zhihu.com/api/v4/members/\(segment(urlToken))/column-contributions",
                                  query: [("include", include), ("limit", "20")])
        let json = try await get(pagedURL(next: next, first: first, include: include))
        let columns = json["data"].array.map { ZhihuMapper.column($0["column"]) }.filter { !$0.id.isEmpty }
        return ZhihuMapper.page(json, items: columns)
    }

    func topic(id: String) async throws -> TopicDetail {
        let url = ZhihuURL.make("https://www.zhihu.com/api/v5.1/topics/\(segment(id))", query: [
            ("include", "name,excerpt,avatar_url,followers_count,questions_count,is_following,topic_id,total_pv,discuss_count"),
        ])
        var topic = ZhihuMapper.topic(try await get(url))
        if topic.id.isEmpty { topic.id = id }
        return topic
    }

    func topicFeed(id: String, next: URL?) async throws -> Page<FeedItem> {
        let url = pagedURL(next: next, first: ZhihuURL.make("https://www.zhihu.com/api/v5.1/topics/\(segment(id))/feeds/top_activity/v2", query: [
            ("limit", "20"), ("offset", "0"), ("include", Self.topicInclude),
        ]), include: Self.topicInclude)
        return ZhihuMapper.feedPage(try await get(url))
    }

    // MARK: 我关注的

    func followingPeople(next: URL?) async throws -> Page<Person> {
        let include = Self.followeesInclude
        let json = try await get(try await followingURL(next: next, path: "followees", include: include))
        return MeMapper.people(json)
    }

    func followingQuestions(next: URL?) async throws -> Page<FeedItem> {
        let include = Self.followingQuestionsInclude
        let json = try await get(try await followingURL(next: next, path: "following-questions", include: include))
        return MeMapper.questions(json)
    }

    func followingTopics(next: URL?) async throws -> Page<TopicDetail> {
        let include = Self.followingTopicsInclude
        let json = try await get(try await followingURL(next: next, path: "following-topic-contributions", include: include))
        return MeMapper.topics(json)
    }

    private func followingURL(next: URL?, path: String, include: String) async throws -> URL {
        if let next { return ZhihuURL.settingInclude(next, include) }
        let token = try await myURLToken()
        return ZhihuURL.make("https://www.zhihu.com/api/v4/members/\(segment(token))/\(path)", query: [
            ("include", include), ("offset", "0"), ("limit", "20"),
        ])
    }

    // MARK: Actions

    func followPerson(urlToken: String, follow: Bool) async throws {
        let url = URL(string: "https://www.zhihu.com/api/v4/members/\(segment(urlToken))/followers")!
        if follow { try await http.post(url) } else { try await http.delete(url) }
    }
}
