import Foundation

/// 消息: message center, category timelines and private messages (`api.zhihu.com`, Android headers).
extension LiveZhihuService {
    private static let messageCenterURL = "https://api.zhihu.com/notifications/v3/message/v3"
    private static let timelineURL = "https://api.zhihu.com/notifications/v3/timeline/entry"
    private static let messagesURL = "https://api.zhihu.com/messages"

    /// Unread counters + every non-entry row, coalesced across concurrent callers with a short TTL.
    func messageCenter() async throws -> MessageCenter {
        let gen = session.cookieSnapshot().generation
        return try await messageCache.get(generation: gen, force: false) { [self] in
            try await self.fetchMessageCenter(maxPages: 3)
        }
    }

    /// Lightweight badge refresh for `UnreadCenter` (first page only: 1 request instead of 3–4).
    func unreadMessageCenter() async throws -> MessageCenter {
        try await fetchMessageCenter(maxPages: 1)
    }

    private func fetchMessageCenter(maxPages: Int) async throws -> MessageCenter {
        let first = try await get(URL(string: "\(Self.messageCenterURL)?limit=20")!, mobile: true)
        var center = MessageMapper.messageCenter(first)
        var paging = ZhihuMapper.page(first, items: [Int]())
        var pages = 1
        var seen = Set(center.conversations.map(\.id))
        while pages < maxPages, let next = paging.next {
            guard let json = try? await get(next, mobile: true) else { break }
            let more = MessageMapper.messageCenter(json)
            center.conversations += more.conversations.filter { seen.insert($0.id).inserted }
            paging = ZhihuMapper.page(json, items: [Int]())
            pages += 1
        }
        center.unread = NotificationReadBaseline.apply(center.unread)
        if maxPages > 1, (center.unread[.follow] ?? 0) > 0,
           let page = try? await notificationEvents(category: .follow, next: nil) {
            center.unread[.follow] = MessageMapper.unreadCount(in: page.items)
        }
        return center
    }

    /// The first message-center page, pretty-printed, for tuning the conversation classification.
    func messageCenterRawJSON() async throws -> String {
        let json = try await get(URL(string: "\(Self.messageCenterURL)?limit=20")!, mobile: true)
        guard let raw = json.raw,
              let data = try? JSONSerialization.data(withJSONObject: raw, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]),
              let text = String(data: data, encoding: .utf8) else {
            throw ZhihuError.decoding("响应不是有效的 JSON")
        }
        return text
    }

    func notificationEvents(category: NotificationCategory, next: URL?) async throws -> Page<NotificationEvent> {
        let url: URL
        if let next {
            url = next
        } else {
            var query: [(String, String)] = []
            if category == .invite { query.append(("invite_with_time_slice", "1")) }
            query.append(("limit", "20"))
            url = ZhihuURL.make("\(Self.timelineURL)/\(segment(category.rawValue))", query: query)
        }
        let json = try await get(url, mobile: true)
        return MessageMapper.eventsPage(json, category: category)
    }

    func markNotificationsRead(category: NotificationCategory) async throws {
        var options = ZhihuHTTPClient.Options()
        options.mobile = true
        options.signed = false
        let url = URL(string: "\(Self.timelineURL)/\(segment(category.rawValue))/actions/readall")!
        try await http.post(url, options: options)
        NotificationReadBaseline.markRead([category]) // only once the server accepted readall
        await messageCache.invalidate()
    }

    /// Newest message first (the API order); the thread view reverses for display.
    func conversationMessages(peerID: String, next: URL?) async throws -> Page<PrivateMessage> {
        let url = next ?? ZhihuURL.make(Self.messagesURL, query: [("limit", "20"), ("sender_id", peerID)])
        let json = try await get(url, mobile: true)
        return MessageMapper.messagesPage(json, peerID: peerID)
    }

    /// `POST /messages`: a form body encrypted with the Android client's body cipher and flagged
    /// with `X-Zse-93: 101_1_1.0` (see `ZhihuMessageBodyEncryptor`).
    func sendMessage(peerID: String, text: String) async throws -> PrivateMessage {
        let content = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !content.isEmpty else { throw ZhihuError.decoding("消息不能为空") }
        let fields: [(String, String)] = [
            ("receiver_id", peerID), ("content", content), ("content_type", "0"), ("source_type", "message_list"),
        ]
        let form = fields.map { "\(ZhihuURL.encode($0.0, spaceAsPlus: true))=\(ZhihuURL.encode($0.1, spaceAsPlus: true))" }.joined(separator: "&")
        var options = ZhihuHTTPClient.Options()
        options.mobile = true
        options.signed = false
        options.headers = ["X-Zse-93": "101_1_1.0"]
        let (data, _) = try await http.send(
            url: URL(string: Self.messagesURL)!,
            method: "POST",
            body: Data(ZhihuMessageBodyEncryptor.encrypt(form).utf8),
            contentType: "application/x-www-form-urlencoded",
            options: options
        )
        let json = (try? JSONValue(data: data)) ?? JSONValue(nil)
        if !json["id"].exists, json["error"].isObject {
            let message = json["error"]["message"].nonEmptyString ?? "发送失败"
            throw ZhihuError.http(json["error"]["code"].intValue, message)
        }
        if var sent = MessageMapper.privateMessage(json, peerID: peerID), json["id"].exists {
            sent.isMine = true // we just sent it; the sender block of the echo can be sparse
            return sent
        }
        return PrivateMessage(id: "local-\(UUID().uuidString)", text: content, isMine: true, date: Date())
    }
}
