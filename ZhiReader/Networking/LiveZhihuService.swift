import Foundation

/// The real Zhihu backend. Endpoints and headers follow the Kotlin reference client.
final class LiveZhihuService: ZhihuService {
    actor MessageCenterCache {
        private var inFlight: (task: Task<MessageCenter, Error>, generation: Int)?
        private var cached: (center: MessageCenter, fetchedAt: Date, generation: Int)?
        private let ttl: TimeInterval = 20

        func get(generation: Int, force: Bool, fetch: @Sendable @escaping () async throws -> MessageCenter) async throws -> MessageCenter {
            if !force, let cached, cached.generation == generation, Date().timeIntervalSince(cached.fetchedAt) < ttl {
                return cached.center
            }
            if let current = inFlight, current.generation == generation {
                return try await current.task.value
            }
            let task = Task { try await fetch() }
            inFlight = (task, generation)
            do {
                let result = try await task.value
                if inFlight?.task == task { inFlight = nil }
                cached = (result, Date(), generation)
                return result
            } catch {
                if inFlight?.task == task { inFlight = nil }
                throw error
            }
        }

        func invalidate() {
            cached = nil
            inFlight?.task.cancel()
            inFlight = nil
        }
    }

    actor ReadHistoryDeduplicator {
        private var recent: [ContentRef: Date] = [:]
        private let window: TimeInterval = 300

        func shouldReport(_ ref: ContentRef, now: Date = Date()) -> Bool {
            if recent.count > 200 {
                recent = recent.filter { now.timeIntervalSince($0.value) < window }
            }
            if let last = recent[ref], now.timeIntervalSince(last) < window { return false }
            recent[ref] = now
            return true
        }
    }

    let session: ZhihuSession
    let settings: AppSettings
    let http: ZhihuHTTPClient
    let recommendTouches = RecommendTouchTracker()
    let messageCache = MessageCenterCache()
    let readHistoryDedup = ReadHistoryDeduplicator()
    private let meLock = NSLock()
    private var meTask: Task<Me, Error>?

    static let defaultInclude = "data[*].content,excerpt,headline,target.author.badge_v2"
    static let topicInclude = "data[*].content,excerpt,target.author.badge_v2"

    init(session: ZhihuSession, settings: AppSettings) {
        self.session = session
        self.settings = settings
        self.http = ZhihuHTTPClient(session: session)
    }

    // MARK: Helpers shared by the extensions

    func get(_ url: URL, mobile: Bool = false) async throws -> JSONValue {
        var options = ZhihuHTTPClient.Options()
        options.mobile = mobile
        options.signed = !mobile
        return try await http.getJSON(url, options: options)
    }

    /// First page: build from `base`; later pages: the server's `next` (include re-applied when given).
    func pagedURL(next: URL?, first: @autoclosure () -> URL, include: String? = LiveZhihuService.defaultInclude) -> URL {
        if let next {
            return include.map { ZhihuURL.settingInclude(next, $0) } ?? next
        }
        return first()
    }

    func segment(_ s: String) -> String { ZhihuURL.encodePathComponent(s) }

    // MARK: Account

    /// Single-flight: concurrent callers (cold start) share one `/me` request.
    func me() async throws -> Me {
        let task: Task<Me, Error> = {
            meLock.lock()
            defer { meLock.unlock() }
            if let meTask { return meTask }
            let created = Task { try await self.fetchMe() }
            meTask = created
            return created
        }()
        do {
            let me = try await task.value
            clearMeTask(ifMatching: task)
            return me
        } catch {
            clearMeTask(ifMatching: task)
            throw error
        }
    }

    private func clearMeTask(ifMatching task: Task<Me, Error>) {
        meLock.lock()
        if meTask == task { meTask = nil }
        meLock.unlock()
    }

    private func fetchMe() async throws -> Me {
        let json = try await get(URL(string: "https://www.zhihu.com/api/v4/me")!)
        guard json["id"].exists else { throw ZhihuError.notLoggedIn }
        let me = ZhihuMapper.me(json)
        await MainActor.run { session.me = me }
        return me
    }

    /// Own url_token, loading `/me` if the session doesn't have it yet.
    func myURLToken() async throws -> String {
        if let token = await MainActor.run(body: { session.me?.urlToken }), !token.isEmpty { return token }
        let me = try await self.me()
        guard !me.urlToken.isEmpty else { throw ZhihuError.notLoggedIn }
        return me.urlToken
    }
}
