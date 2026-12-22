import Foundation

/// Mapping for the 我的 tab's 我关注的 lists (people, questions, topics). Kept apart from `ZhihuMapper`.
enum MeMapper {
    /// `/members/{token}/followees`: bare people, or wrapped in `target` / `member`.
    static func people(_ j: JSONValue) -> Page<Person> {
        let items = j["data"].array.compactMap { entry -> Person? in
            let node = [entry["target"], entry["member"]].first(where: \.isObject) ?? entry
            guard node["url_token"].exists || node["id"].exists else { return nil }
            return ZhihuMapper.person(node)
        }
        return ZhihuMapper.page(j, items: items)
    }

    /// `/members/{token}/following-questions`, as `.question` feed items.
    static func questions(_ j: JSONValue) -> Page<FeedItem> {
        let items = j["data"].array.compactMap { entry -> FeedItem? in
            let node = entry["target"].isObject ? entry["target"] : (entry["question"].isObject ? entry["question"] : entry)
            guard let id = node["id"].idString else { return nil }
            var item = FeedItem(id: "question-\(id)", ref: ContentRef(kind: .question, id: id),
                                title: ZhihuMapper.stripTags(node["title"].string ?? node["name"].string))
            guard !item.title.isEmpty else { return nil }
            item.questionID = id
            item.questionAnswerCount = node["answer_count"].int
            item.questionFollowerCount = node["follower_count"].int
            item.contentDate = (node["created"].exists ? node["created"] : node["created_time"]).date
            return item
        }
        return ZhihuMapper.page(j, items: items)
    }

    /// `/members/{token}/following-topic-contributions`: each entry wraps the topic in `topic`
    /// (plus the user's contribution count); bare topics are accepted too.
    static func topics(_ j: JSONValue) -> Page<TopicDetail> {
        let items = j["data"].array.compactMap { entry -> TopicDetail? in
            let node = entry["topic"].isObject ? entry["topic"] : entry
            let topic = ZhihuMapper.topic(node)
            guard !topic.id.isEmpty, !topic.name.isEmpty else { return nil }
            return topic
        }
        return ZhihuMapper.page(j, items: items)
    }
}
