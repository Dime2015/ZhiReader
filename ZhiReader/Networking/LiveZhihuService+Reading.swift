import Foundation

extension LiveZhihuService {
    static let answerInclude = ".settings,content,paid_info,can_comment,excerpt,thanks_count,voteup_count,comment_count,visited_count,attachment,reaction,ip_info,pagination_info,endorsements,question.topics,question.author,reaction.relation.voting,author.badge_v2,settings.table_of_contents.enabled,relationship,favlists_count"
    static let articleInclude = "content,topics,paid_info,can_comment,excerpt,thanks_count,voteup_count,comment_count,visited_count,relationship,ip_info,relationship.vote,author.badge_v2,favlists_count"
    static let questionInclude = "read_count,visit_count,answer_count,voteup_count,comment_count,follower_count,detail,excerpt,author,relationship.is_following,topics"

    func answer(id: String) async throws -> AnswerDetail {
        let url = ZhihuURL.make("https://www.zhihu.com/api/v4/answers/\(segment(id))", query: [("include", Self.answerInclude)])
        let json = try await get(url)
        guard json["id"].exists else { throw ZhihuError.decoding("回答") }
        return ZhihuMapper.answer(json)
    }

    func article(id: String) async throws -> ArticleDetail {
        let url = ZhihuURL.make("https://www.zhihu.com/api/v4/articles/\(segment(id))", query: [("include", Self.articleInclude)])
        let json = try await get(url)
        guard json["id"].exists else { throw ZhihuError.decoding("文章") }
        return ZhihuMapper.article(json)
    }

    func paidCard(for ref: ContentRef) async throws -> PaidCard? {
        let type = ref.kind == .article ? "article" : "answer"
        let url = ZhihuURL.make("https://www.zhihu.com/api/v4/column/paid-column/card",
                                query: [("content_type", type), ("content_id", ref.id)])
        return ZhihuMapper.paidCard(try await get(url))
    }

    static let columnInclude = "intro,description,articles_count,items_count,followers,voteup_count,purchase_count,column_type,updated"

    func column(id: String) async throws -> ColumnDetail {
        let url = ZhihuURL.make("https://www.zhihu.com/api/v4/columns/\(segment(id))", query: [("include", Self.columnInclude)])
        let json = try await get(url)
        guard json["id"].exists else { throw ZhihuError.decoding("专栏") }
        return ZhihuMapper.column(json)
    }

    func columnItems(id: String, next: URL?) async throws -> Page<FeedItem> {
        let first = ZhihuURL.make("https://www.zhihu.com/api/v4/columns/\(segment(id))/items", query: [("limit", "20")])
        let json = try await get(pagedURL(next: next, first: first, include: nil))
        let items = json["data"].array.compactMap { target -> FeedItem? in
            guard var item = ZhihuMapper.feedItem(target: target) else { return nil }
            if target["is_free"].exists { item.isFreeInColumn = target["is_free"].boolValue }
            return item
        }
        return ZhihuMapper.page(json, items: items)
    }

    func question(id: String) async throws -> QuestionDetail {
        let url = ZhihuURL.make("https://www.zhihu.com/api/v4/questions/\(segment(id))", query: [("include", Self.questionInclude)])
        let json = try await get(url)
        guard json["id"].exists else { throw ZhihuError.decoding("问题") }
        return ZhihuMapper.question(json)
    }

    func questionAnswers(questionID: String, sort: AnswerSort, next: URL?) async throws -> Page<AnswerSummary> {
        let url = pagedURL(next: next, first: ZhihuURL.make("https://www.zhihu.com/api/v4/questions/\(segment(questionID))/feeds", query: [
            ("limit", "20"), ("order", sort.rawValue), ("include", Self.defaultInclude),
        ]))
        let json = try await get(url)
        return ZhihuMapper.page(json, items: json["data"].array.compactMap(ZhihuMapper.answerSummary))
    }

    private func commentResource(_ kind: ContentKind) throws -> String {
        switch kind {
        case .answer: return "answers"
        case .article: return "articles"
        case .question: return "questions"
        case .pin: return "pins"
        default: throw ZhihuError.decoding("此类内容暂不支持评论")
        }
    }

    func comments(for ref: ContentRef, sort: CommentSort, next: URL?) async throws -> Page<Comment> {
        let resource = try commentResource(ref.kind)
        let url = pagedURL(next: next, first: ZhihuURL.make(
            "https://www.zhihu.com/api/v4/comment_v5/\(resource)/\(segment(ref.id))/root_comment",
            query: [("order_by", sort.rawValue)]
        ), include: nil)
        return ZhihuMapper.commentPage(try await get(url))
    }

    /// POST `comment_v5/{resource}/{id}/comment` with `{"content": "<p>…</p>"}` (as Zhihu++ does).
    func postComment(on ref: ContentRef, text: String) async throws -> Comment {
        let resource = try commentResource(ref.kind)
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw ZhihuError.decoding("评论不能为空") }
        let url = URL(string: "https://www.zhihu.com/api/v4/comment_v5/\(resource)/\(segment(ref.id))/comment")!
        let body = "<p>" + Self.escapeCommentHTML(trimmed).replacingOccurrences(of: "\n", with: "<br>") + "</p>"
        return ZhihuMapper.comment(try await http.post(url, json: ["content": body]))
    }

    /// POST / DELETE `api/v4/comments/{id}/like` (as Zhihu++ does).
    func setCommentLiked(_ commentID: String, liked: Bool) async throws {
        let url = URL(string: "https://www.zhihu.com/api/v4/comments/\(segment(commentID))/like")!
        if liked {
            try await http.post(url)
        } else {
            _ = try await http.delete(url)
        }
    }

    static func escapeCommentHTML(_ text: String) -> String {
        var out = ""
        for char in text {
            switch char {
            case "&": out += "&amp;"
            case "<": out += "&lt;"
            case ">": out += "&gt;"
            case "\"": out += "&quot;"
            case "'": out += "&#39;"
            default: out.append(char)
            }
        }
        return out
    }

    func childComments(rootID: String, next: URL?) async throws -> Page<Comment> {
        let url = next ?? URL(string: "https://www.zhihu.com/api/v4/comment_v5/comment/\(segment(rootID))/child_comment")!
        return ZhihuMapper.commentPage(try await get(url))
    }

    func pin(id: String) async throws -> PinDetail {
        let url = ZhihuURL.make("https://www.zhihu.com/api/v4/pins/\(segment(id))", query: [("include", "topics")])
        let json = try await get(url)
        guard json["id"].exists else { throw ZhihuError.decoding("想法") }
        var detail = ZhihuMapper.pin(json)
        if detail.originPin == nil, let sourceID = detail.sourcePinID, sourceID != detail.id {
            let originURL = ZhihuURL.make("https://www.zhihu.com/api/v4/pins/\(segment(sourceID))", query: [("include", "topics")])
            if let originJSON = try? await get(originURL) {
                detail.originPin = ZhihuMapper.originPin(originJSON)
            }
        }
        return detail
    }
}
