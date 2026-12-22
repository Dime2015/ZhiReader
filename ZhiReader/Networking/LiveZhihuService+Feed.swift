import Foundation

extension LiveZhihuService {
    func recommendFeed(next: URL?) async throws -> Page<FeedItem> {
        let page: Page<FeedItem>
        if let next {
            // Report shown refs concurrently so pagination never blocks behind /lastread/touch.
            Task { await self.reportTouched() }
            page = ZhihuMapper.feedPage(try await get(ZhihuURL.settingInclude(next, Self.defaultInclude)))
        } else {
            await recommendTouches.reset()
            // Kotlin's current endpoint first; the web endpoint as a fallback.
            let primary = ZhihuURL.make("https://api.zhihu.com/topstory/recommend", query: [("limit", "10"), ("include", Self.defaultInclude)])
            do {
                page = ZhihuMapper.feedPage(try await get(primary))
            } catch let error where Self.shouldSkipRecommendFallback(error) {
                throw error
            } catch {
                let web = ZhihuURL.make("https://www.zhihu.com/api/v3/feed/topstory/recommend", query: [
                    ("desktop", "true"), ("limit", "10"), ("offset", "0"),
                    ("include", "data[*].content,excerpt,headline,target.author.badge_v2,target.question.author"),
                ])
                page = ZhihuMapper.feedPage(try await get(web))
            }
        }
        await recommendTouches.add(page.items.map(\.ref))
        return page
    }

    private static func shouldSkipRecommendFallback(_ error: Error) -> Bool {
        if error is CancellationError { return true }
        if case ZhihuError.notLoggedIn = error { return true }
        if case ZhihuError.riskControl = error { return true }
        if let urlError = error as? URLError {
            switch urlError.code {
            case .cancelled, .notConnectedToInternet, .networkConnectionLost, .timedOut, .dataNotAllowed:
                return true
            default:
                break
            }
        }
        return false
    }

    func seedRecommendShown(_ refs: [ContentRef]) async {
        await recommendTouches.seed(refs)
    }

    /// POST https://www.zhihu.com/lastread/touch with `items=[["answer","123","touch"], …]` as multipart form.
    private func reportTouched() async {
        let pending = await recommendTouches.pending()
        guard !pending.isEmpty, session.cookieSnapshot().isLoggedIn else { return }
        let items = pending.map { [$0.kind.rawValue, $0.id, "touch"] }
        guard let itemsJSON = try? JSONSerialization.data(withJSONObject: items),
              let itemsText = String(data: itemsJSON, encoding: .utf8) else { return }
        let boundary = "ZhiReader-\(UUID().uuidString)"
        let body = "--\(boundary)\r\nContent-Disposition: form-data; name=\"items\"\r\n\r\n\(itemsText)\r\n--\(boundary)--\r\n"
        var options = ZhihuHTTPClient.Options()
        options.timeout = 4 // best effort: must not hold up loading the next page
        do {
            _ = try await http.send(
                url: URL(string: "https://www.zhihu.com/lastread/touch")!,
                method: "POST",
                body: Data(body.utf8),
                contentType: "multipart/form-data; boundary=\(boundary)",
                options: options
            )
            await recommendTouches.markReported(pending)
        } catch {
            await recommendTouches.markFailed(pending)
        }
    }

    /// Normalises `moments` pagination URLs so `desktop=true` stays attached across pages
    /// and server-provided `include` parameters are never overwritten.
    static func momentsPageURL(next: URL?, first: URL, include: String? = LiveZhihuService.defaultInclude) -> URL {
        guard var url = next else { return first }
        if let host = url.host?.lowercased(), host == "api.zhihu.com", url.path.hasPrefix("/moments"),
           var components = URLComponents(url: url, resolvingAgainstBaseURL: false) {
            components.host = "www.zhihu.com"
            components.path = "/api/v3" + url.path
            if let rewritten = components.url { url = rewritten }
        }
        var extras: [(String, String)] = [("desktop", "true")]
        if let include { extras.append(("include", include)) }
        return ZhihuURL.addingIfMissing(url, extras)
    }

    func followFeed(next: URL?) async throws -> Page<FeedItem> {
        let first = ZhihuURL.make("https://www.zhihu.com/api/v3/moments", query: [
            ("limit", "10"), ("desktop", "true"), ("include", Self.defaultInclude),
        ])
        let url = Self.momentsPageURL(next: next, first: first, include: Self.defaultInclude)
        return ZhihuMapper.feedPage(try await get(url), following: true)
    }

    func hotList() async throws -> [HotItem] {
        let url = ZhihuURL.make("https://www.zhihu.com/api/v3/feed/topstory/hot-lists/total", query: [
            ("limit", "50"), ("mobile", "true"),
        ])
        return ZhihuMapper.hotItems(try await get(url))
    }

    // MARK: Daily (no signing, no cookies)

    private func dailyJSON(_ path: String) async throws -> JSONValue {
        var options = ZhihuHTTPClient.Options()
        options.anonymous = true
        options.signed = false
        do {
            return try await http.getJSON(URL(string: "https://news-at.zhihu.com/api/4/\(path)")!, options: options)
        } catch let error as URLError where error.code == .cannotFindHost || error.code == .dnsLookupFailed {
            return try await http.getJSON(URL(string: "https://daily.zhihu.com/api/4/\(path)")!, options: options)
        }
    }

    func dailyLatest() async throws -> DailyDay {
        ZhihuMapper.dailyDay(try await dailyJSON("stories/latest"))
    }

    func dailyBefore(date: String) async throws -> DailyDay {
        ZhihuMapper.dailyDay(try await dailyJSON("stories/before/\(segment(date))"))
    }

    func dailyStory(id: String) async throws -> DailyStoryDetail {
        var options = ZhihuHTTPClient.Options()
        options.anonymous = true
        options.signed = false
        let json = try await http.getJSON(URL(string: "https://daily.zhihu.com/api/7/story/\(segment(id))")!, options: options)
        return ZhihuMapper.dailyDetail(json, id: id)
    }
}
