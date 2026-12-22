import Foundation

extension LiveZhihuService {
    func myCollections(next: URL?) async throws -> Page<CollectionFolder> {
        let url: URL
        if let next {
            url = next
        } else {
            let token = try await myURLToken()
            url = URL(string: "https://www.zhihu.com/api/v4/people/\(segment(token))/collections")!
        }
        let json = try await get(url)
        return CollectionsMapper.folders(json)
    }

    func collectionItems(collectionID: String, next: URL?) async throws -> Page<FeedItem> {
        let url = pagedURL(next: next, first: ZhihuURL.make("https://www.zhihu.com/api/v4/collections/\(segment(collectionID))/items", query: [
            ("include", Self.defaultInclude),
        ]))
        return ZhihuMapper.collectionItems(try await get(url))
    }

    func followedCollections(next: URL?) async throws -> Page<CollectionFolder> {
        let include = "data[*].updated_time,answer_count,follower_count,creator"
        let url: URL
        if let next {
            url = ZhihuURL.settingInclude(next, include)
        } else {
            let token = try await myURLToken()
            url = ZhihuURL.make("https://www.zhihu.com/api/v4/members/\(segment(token))/following-favlists", query: [
                ("include", include), ("offset", "0"), ("limit", "20"),
            ])
        }
        return CollectionsMapper.folders(try await get(url))
    }

    /// Preview rows need only title / excerpt / cover / counts / dates (see `ZhihuMapper.feedItem`), not the body HTML.
    private static let collectionPreviewInclude = "data[*].excerpt,headline,thumbnail,voteup_count,comment_count,created_time,updated_time,target.author.badge_v2"

    func collectionLatest(collectionID: String, limit: Int) async throws -> [FeedItem] {
        let url = ZhihuURL.make("https://www.zhihu.com/api/v4/collections/\(segment(collectionID))/items", query: [
            ("include", Self.collectionPreviewInclude), ("offset", "0"), ("limit", String(max(1, limit))),
        ])
        return ZhihuMapper.collectionItems(try await get(url)).items
    }

    func setCollected(_ ref: ContentRef, collectionID: String, collected: Bool) async throws {
        let type: String
        switch ref.kind {
        case .answer: type = "answer"
        case .article: type = "article"
        default: throw ZhihuError.decoding("此类内容不能收藏")
        }
        let url = URL(string: "https://api.zhihu.com/collections/contents/\(type)/\(segment(ref.id))")!
        var options = ZhihuHTTPClient.Options()
        options.signed = false // the reference client sends this PUT unsigned
        try await http.putForm(url, form: [(collected ? "add_collections" : "remove_collections", collectionID)], options: options)
    }

    func readHistory(next: URL?) async throws -> Page<HistoryItem> {
        let url = pagedURL(next: next, first: ZhihuURL.make("https://api.zhihu.com/unify-consumption/read_history", query: [
            ("offset", "0"), ("limit", "20"),
        ]), include: nil)
        let json = try await get(url)
        return ZhihuMapper.page(json, items: json["data"].array.compactMap(ZhihuMapper.historyItem))
    }

    /// POST https://www.zhihu.com/api/v4/read_history/add — the cloud history only lists what is reported here.
    func addReadHistory(_ ref: ContentRef) async {
        switch ref.kind {
        case .answer, .article, .pin, .question: break
        default: return
        }
        guard session.cookieSnapshot().isLoggedIn else { return }
        // 设置 → 阅读记录 → 同步到知乎云端: off means nothing is reported.
        guard await MainActor.run(body: { AppSettings.shared.syncReadHistory }) else { return }
        guard await readHistoryDedup.shouldReport(ref) else { return }
        let url = URL(string: "https://www.zhihu.com/api/v4/read_history/add")!
        var options = ZhihuHTTPClient.Options()
        options.timeout = 6
        _ = try? await http.post(url, json: ["content_token": ref.id, "content_type": ref.kind.rawValue], options: options)
    }

    func notifications(next: URL?) async throws -> Page<NotificationItem> {
        let url = next ?? URL(string: "https://api.zhihu.com/notifications/v3/message/v3?limit=20")!
        let json = try await get(url, mobile: true)
        return ZhihuMapper.page(json, items: json["data"].array.compactMap(ZhihuMapper.notification))
    }

    func markAllNotificationsRead() async throws {
        var options = ZhihuHTTPClient.Options()
        options.mobile = true
        options.signed = false
        let postOptions = options
        let entries = NotificationCategory.allCases.map(\.rawValue)
        let succeeded = await withTaskGroup(of: String?.self) { group in
            for entry in entries {
                group.addTask {
                    let url = URL(string: "https://api.zhihu.com/notifications/v3/timeline/entry/\(entry)/actions/readall")!
                    do { try await self.http.post(url, options: postOptions); return entry } catch { return nil }
                }
            }
            var done: [String] = []
            for await entry in group { if let entry { done.append(entry) } }
            return done
        }
        // Only categories the server accepted get a baseline; the badge of a failed one stays.
        NotificationReadBaseline.markRead(NotificationCategory.allCases.filter { succeeded.contains($0.rawValue) })
        await messageCache.invalidate()
        if succeeded.count < entries.count { throw ZhihuError.http(0, "标记已读失败") }
    }

    // MARK: Actions

    func vote(_ ref: ContentRef, up: Bool) async throws {
        try await setVote(ref, up ? .up : .neutral)
    }

    func followQuestion(id: String, follow: Bool) async throws {
        let url = URL(string: "https://www.zhihu.com/api/v4/questions/\(segment(id))/followers")!
        if follow { try await http.post(url) } else { try await http.delete(url) }
    }
}
