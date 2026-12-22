import CryptoKit
import Foundation

/// Signed, cookie-carrying HTTP client for Zhihu. Uses its own ephemeral URLSession that
/// ignores the shared cookie storage; cookies live in `ZhihuSession` only.
final class ZhihuHTTPClient: @unchecked Sendable {
    static let webUserAgent = "Mozilla/5.0 (X11; U; Linux x86_64; en-US) AppleWebKit/540.0 (KHTML, like Gecko) Ubuntu/10.10 Chrome/9.1.0.0 Safari/540.0"
    static let desktopUserAgent = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/145.0.0.0 Safari/537.36"
    static let androidUserAgent = "com.zhihu.android/Futureve/10.61.0 Mozilla/5.0 (Linux; Android 12; sdk_gphone64_arm64 Build/SE1A.220630.001.A1; wv) AppleWebKit/537.36 (KHTML, like Gecko) Version/4.0 Chrome/57.0.1000.10 Mobile Safari/537.36"
    static let androidHeaders: [String: String] = [
        "User-Agent": androidUserAgent,
        "x-api-version": "3.1.8",
        "x-app-version": "10.61.0",
        "x-app-za": "OS=Android&Release=12&Model=sdk_gphone64_arm64&VersionName=10.61.0&VersionCode=26107&Product=com.zhihu.android&Width=1440&Height=2952&Installer=%E7%81%B0%E5%BA%A6&DeviceType=AndroidPhone&Brand=google",
    ]

    struct Options {
        /// Sign with x-zse-93/96 (needs d_c0, fetched on demand).
        var signed = true
        /// Android-app headers (unsigned).
        var mobile = false
        /// Plain request: no cookies, no signing, plain UA (Zhihu Daily).
        var anonymous = false
        var allowRefresh = true
        var headers: [String: String] = [:]
        /// Per-request timeout in seconds; nil uses the default (30 s).
        var timeout: TimeInterval? = nil
    }

    private static let defaultTimeout: TimeInterval = 30

    private let urlSession: URLSession
    private let session: ZhihuSession
    private let lock = NSLock()
    /// Single-flight `/udid`; `lastUDIDFailure` throttles retries after a failure.
    private var udidTask: Task<Bool, Never>?
    private var lastUDIDFailure: Date = .distantPast
    /// Single-flight token refresh; the last result is reused for 10 s.
    private var refreshTask: Task<Bool, Never>?
    private var lastRefresh: (date: Date, succeeded: Bool) = (.distantPast, false)

    init(session: ZhihuSession) {
        self.session = session
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.httpCookieAcceptPolicy = .never
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 60
        config.waitsForConnectivity = false
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        urlSession = URLSession(configuration: config, delegate: RedirectGuard(), delegateQueue: nil)
    }

    deinit {
        urlSession.finishTasksAndInvalidate()
    }

    // MARK: - Convenience helpers

    func getJSON(_ url: URL, options: Options = Options()) async throws -> JSONValue {
        try await json(url: url, method: "GET", body: nil, contentType: nil, options: options)
    }

    /// POST a JSON body (signed including the body unless `options.signed` is false).
    @discardableResult
    func post(_ url: URL, json body: [String: Any]? = nil, options: Options = Options()) async throws -> JSONValue {
        var data: Data?
        if let body {
            data = try JSONSerialization.data(withJSONObject: body, options: [.withoutEscapingSlashes])
        }
        return try await json(url: url, method: "POST", body: data, contentType: body == nil ? nil : "application/json", options: options)
    }

    @discardableResult
    func delete(_ url: URL, options: Options = Options()) async throws -> JSONValue {
        try await json(url: url, method: "DELETE", body: nil, contentType: nil, options: options)
    }

    @discardableResult
    func putForm(_ url: URL, form: [(String, String)], options: Options) async throws -> JSONValue {
        let body = form.map { "\(ZhihuURL.encode($0.0, spaceAsPlus: true))=\(ZhihuURL.encode($0.1, spaceAsPlus: true))" }.joined(separator: "&")
        return try await json(url: url, method: "PUT", body: Data(body.utf8), contentType: "application/x-www-form-urlencoded", options: options)
    }

    private func json(url: URL, method: String, body: Data?, contentType: String?, options: Options) async throws -> JSONValue {
        let (data, http) = try await send(url: url, method: method, body: body, contentType: contentType, options: options)
        let value: JSONValue
        do {
            value = try JSONValue(data: data)
        } catch {
            // Only a Zhihu page that is actually a verification page means risk control;
            // anything else (captive portal, proxy error page) is a plain bad response.
            if Self.isRiskControlPage(data, url: http.url ?? url) { throw ZhihuError.riskControl }
            throw ZhihuError.http(http.statusCode, "网络返回了无法识别的内容，请检查网络")
        }
        if let error = Self.errorPayload(in: value, statusCode: http.statusCode) { throw error }
        return value
    }

    /// Markers of Zhihu's verification / captcha pages.
    static let riskControlMarkers = ["risk_control", "captcha", "unhuman"]

    /// Whether a non-JSON body from `url` is Zhihu's risk-control (verification) page.
    static func isRiskControlPage(_ data: Data, url: URL?) -> Bool {
        guard isZhihuHost(url?.host) else { return false }
        let location = (url?.absoluteString ?? "").lowercased()
        let text = String(decoding: data.prefix(4000), as: UTF8.self).lowercased()
        return riskControlMarkers.contains { text.contains($0) || location.contains($0) }
    }

    /// A 2xx body of the form `{"error": {...}}` without `data` is a failure in disguise.
    static func errorPayload(in json: JSONValue, statusCode: Int) -> ZhihuError? {
        guard let object = json.raw as? [String: Any], object["data"] == nil,
              let error = object["error"] as? [String: Any],
              error["message"] != nil || error["code"] != nil
        else { return nil }
        let info = JSONValue(error)
        let message = info["message"].stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if info["code"].intValue == 100 || message == "ERR_TICKET_NOT_EXIST" { return .notLoggedIn }
        return .http(statusCode, message)
    }

    /// `zhihu.com` or one of its subdomains: the only hosts that may receive the session cookies.
    static func isZhihuHost(_ host: String?) -> Bool {
        guard let host = host?.lowercased(), !host.isEmpty else { return false }
        return host == "zhihu.com" || host.hasSuffix(".zhihu.com")
    }

    // MARK: - Core

    func send(url: URL, method: String = "GET", body: Data? = nil, contentType: String? = nil, options: Options = Options()) async throws -> (Data, HTTPURLResponse) {
        var snapshot = session.cookieSnapshot()
        let wantsSignature = options.signed && !options.mobile && !options.anonymous
        if wantsSignature, (snapshot.cookies["d_c0"] ?? "").isEmpty {
            await ensureDeviceID()
            snapshot = session.cookieSnapshot()
        }
        let cookies = snapshot.cookies

        var request = URLRequest(url: url)
        request.httpMethod = method
        request.httpBody = body
        request.httpShouldHandleCookies = false
        request.timeoutInterval = options.timeout ?? Self.defaultTimeout

        if options.mobile {
            for (k, v) in Self.androidHeaders { request.setValue(v, forHTTPHeaderField: k) }
        } else {
            request.setValue(options.anonymous ? "Mozilla/5.0" : Self.webUserAgent, forHTTPHeaderField: "User-Agent")
        }
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if !options.anonymous {
            if !snapshot.cookieHeader.isEmpty { request.setValue(snapshot.cookieHeader, forHTTPHeaderField: "Cookie") }
            if let xsrf = cookies["_xsrf"], !xsrf.isEmpty, !options.mobile {
                request.setValue(xsrf, forHTTPHeaderField: "x-xsrftoken")
            }
        }
        if let contentType { request.setValue(contentType, forHTTPHeaderField: "Content-Type") }
        for (k, v) in options.headers { request.setValue(v, forHTTPHeaderField: k) }

        if wantsSignature {
            // Per the reference client the body is only part of the signature for JSON bodies.
            let signedBody: String?
            if let body, contentType?.hasPrefix("application/json") == true {
                signedBody = String(data: body, encoding: .utf8)
            } else {
                signedBody = nil
            }
            ZseSigner.apply(to: &request, dc0: cookies["d_c0"], body: signedBody)
        }

        let (data, response) = try await perform(request)
        guard let http = response as? HTTPURLResponse else {
            throw ZhihuError.http(0, "无效的响应")
        }
        if !options.anonymous { await captureCookies(from: http, url: url, previous: cookies, generation: snapshot.generation) }

        if (200..<300).contains(http.statusCode) { return (data, http) }
        return try await handleFailure(data: data, http: http, url: url, method: method, body: body, contentType: contentType, options: options, hadZC0: !(cookies["z_c0"] ?? "").isEmpty)
    }

    private func handleFailure(data: Data, http: HTTPURLResponse, url: URL, method: String, body: Data?, contentType: String?, options: Options, hadZC0: Bool) async throws -> (Data, HTTPURLResponse) {
        let error = (try? JSONValue(data: data))?["error"] ?? JSONValue(nil)
        let message = error["message"].stringValue
        switch http.statusCode {
        case 401:
            if options.allowRefresh, hadZC0, await refreshToken() {
                var retry = options
                retry.allowRefresh = false
                return try await send(url: url, method: method, body: body, contentType: contentType, options: retry)
            }
            throw ZhihuError.notLoggedIn
        case 403:
            let code = error["code"].intValue
            let needLogin = error["need_login"].boolValue
            let redirect = error["redirect"].stringValue
            // Guests hit 40352 on most signed endpoints; that means "log in", not "re-verify".
            if !hadZC0 && (code == 40352 || needLogin) { throw ZhihuError.notLoggedIn }
            if code == 40352 || redirect.contains("risk_control") || (needLogin && hadZC0) {
                throw ZhihuError.riskControl
            }
            if needLogin || code == 100 || message == "ERR_TICKET_NOT_EXIST" { throw ZhihuError.notLoggedIn }
            if let text = String(data: data.prefix(2000), encoding: .utf8), text.contains("risk_control") || text.contains("captcha") {
                throw ZhihuError.riskControl
            }
            throw ZhihuError.http(403, message)
        default:
            if error["code"].intValue == 100 || message == "ERR_TICKET_NOT_EXIST" { throw ZhihuError.notLoggedIn }
            throw ZhihuError.http(http.statusCode, message)
        }
    }

    /// `urlSession.data(for:)` reports task cancellation as `URLError(.cancelled)`; callers expect `CancellationError`.
    private func perform(_ request: URLRequest) async throws -> (Data, URLResponse) {
        do {
            return try await urlSession.data(for: request)
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        }
    }

    // MARK: - Cookies

    /// Merges Set-Cookie from a Zhihu response, unless the session logged out or switched
    /// account (`generation` changed) while the request was in flight.
    private func captureCookies(from http: HTTPURLResponse, url: URL, previous: [String: String], generation: Int) async {
        let finalURL = http.url ?? url
        guard Self.isZhihuHost(finalURL.host) else { return }
        let fields = http.allHeaderFields.reduce(into: [String: String]()) { result, pair in
            if let k = pair.key as? String, let v = pair.value as? String { result[k] = v }
        }
        let parsed = HTTPCookie.cookies(withResponseHeaderFields: fields, for: finalURL)
        var updates: [String: String] = [:]
        for cookie in parsed {
            // Blank values (notably z_c0) would log us out; expired cookies are deletions we ignore.
            guard !cookie.value.isEmpty else { continue }
            if let expires = cookie.expiresDate, expires < Date() { continue }
            if previous[cookie.name] != cookie.value { updates[cookie.name] = cookie.value }
        }
        guard !updates.isEmpty else { return }
        await MainActor.run {
            guard session.generation == generation else { return }
            session.updateCookies(updates)
        }
    }

    /// `POST /udid` sets d_c0 for guests and for sessions that lost it. Single-flight; after a
    /// failure it is not retried for 60 s (signed requests then go out unsigned).
    func ensureDeviceID() async {
        let task: Task<Bool, Never>? = lock.withLock {
            if let existing = udidTask { return existing }
            guard Date().timeIntervalSince(lastUDIDFailure) > 60 else { return nil }
            let created = Task { [self] in
                await fetchDeviceID()
            }
            udidTask = created
            return created
        }
        guard let task else { return }
        let succeeded = await task.value
        lock.withLock {
            guard udidTask == task else { return }
            udidTask = nil
            if !succeeded { lastUDIDFailure = Date() }
        }
    }

    /// Whether d_c0 is present afterwards.
    private func fetchDeviceID() async -> Bool {
        guard let url = URL(string: "https://www.zhihu.com/udid") else { return false }
        let snapshot = session.cookieSnapshot()
        let cookies = snapshot.cookies
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.httpBody = Data("{}".utf8)
        request.httpShouldHandleCookies = false
        request.timeoutInterval = Self.defaultTimeout
        request.setValue(Self.desktopUserAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("application/json, text/plain, */*", forHTTPHeaderField: "Accept")
        request.setValue("application/json;charset=UTF-8", forHTTPHeaderField: "Content-Type")
        request.setValue("https://www.zhihu.com", forHTTPHeaderField: "Origin")
        request.setValue("https://www.zhihu.com/signin", forHTTPHeaderField: "Referer")
        request.setValue("fetch", forHTTPHeaderField: "x-requested-with")
        if !snapshot.cookieHeader.isEmpty { request.setValue(snapshot.cookieHeader, forHTTPHeaderField: "Cookie") }
        if let xsrf = cookies["_xsrf"], !xsrf.isEmpty { request.setValue(xsrf, forHTTPHeaderField: "x-xsrftoken") }
        guard let (_, response) = try? await perform(request), let http = response as? HTTPURLResponse else { return false }
        await captureCookies(from: http, url: url, previous: cookies, generation: snapshot.generation)
        let after = session.cookieSnapshot()
        return !(after.cookies["d_c0"] ?? "").isEmpty
    }

    // MARK: - Token refresh (single-flight; the result is reused for 10 s)

    /// Concurrent 401s share one refresh and all retry when it succeeded. A result younger than
    /// 10 s is reused, so a failure does not trigger a stampede of new refresh attempts.
    private func refreshToken() async -> Bool {
        enum Plan { case wait(Task<Bool, Never>), cached(Bool) }
        let plan: Plan = lock.withLock {
            if let existing = refreshTask { return .wait(existing) }
            if Date().timeIntervalSince(lastRefresh.date) <= 10 { return .cached(lastRefresh.succeeded) }
            let created = Task { [self] in
                await performTokenRefresh()
            }
            refreshTask = created
            return .wait(created)
        }
        switch plan {
        case .cached(let succeeded):
            return succeeded
        case .wait(let task):
            let succeeded = await task.value
            lock.withLock {
                guard refreshTask == task else { return }
                refreshTask = nil
                lastRefresh = (Date(), succeeded)
            }
            return succeeded
        }
    }

    private func performTokenRefresh() async -> Bool {
        let formHeaders: [String: String] = [
            "Content-Type": "application/x-www-form-urlencoded;charset=UTF-8",
            "Origin": "https://www.zhihu.com",
            "Referer": "https://www.zhihu.com/signin",
            "x-requested-with": "fetch",
        ]
        var plain = Options()
        plain.signed = false
        plain.allowRefresh = false
        plain.headers = formHeaders
        do {
            let step1 = try await json(url: URL(string: "https://www.zhihu.com/api/account/prod/token/refresh")!, method: "POST", body: nil, contentType: nil, options: plain)
            guard let refreshToken = step1["refresh_token"].nonEmptyString else { return false }

            let clientID = "c3cef7c66a1843f8b3a9e6a1e3160e20"
            let timestamp = String(Int(Date().timeIntervalSince1970 * 1000))
            let signature = Self.hmacSHA1Hex(key: "d1b964811afb40118a12068ff74a12f4", message: "refresh_token" + clientID + "com.zhihu.web" + timestamp)
            let fields: [(String, String)] = [
                ("client_id", clientID),
                ("grant_type", "refresh_token"),
                ("timestamp", timestamp),
                ("source", "com.zhihu.web"),
                ("signature", signature),
                ("refresh_token", refreshToken),
            ]
            let form = fields.map { "\($0.0)=\(ZhihuURL.encode($0.1, spaceAsPlus: true))" }.joined(separator: "&")
            var signIn = plain
            signIn.headers["x-zse-83"] = "3_3.0"
            _ = try await send(
                url: URL(string: "https://www.zhihu.com/api/v3/oauth/sign_in")!,
                method: "POST",
                body: Data(ZseV4.encrypt(form).utf8),
                contentType: "application/x-www-form-urlencoded;charset=UTF-8",
                options: signIn
            )
            return true
        } catch {
            return false
        }
    }

    static func hmacSHA1Hex(key: String, message: String) -> String {
        let code = HMAC<Insecure.SHA1>.authenticationCode(for: Data(message.utf8), using: SymmetricKey(data: Data(key.utf8)))
        return code.map { String(format: "%02x", $0) }.joined()
    }

    // MARK: - Redirects

    /// Headers that carry the session or its signature; never forwarded off zhihu.com.
    static let credentialHeaders = [
        "Cookie", "Authorization", "x-xsrftoken", "x-zse-93", "x-zse-96", "x-zse-83", "x-zst-81", "x-udid",
    ]

    /// The request to follow for a redirect: unchanged within https zhihu.com, otherwise
    /// (zhimg.com CDN, any other host, or a downgrade to http) without credential headers.
    static func sanitizedRedirect(_ request: URLRequest) -> URLRequest {
        if request.url?.scheme?.lowercased() == "https", isZhihuHost(request.url?.host) { return request }
        var stripped = request
        for name in credentialHeaders { stripped.setValue(nil, forHTTPHeaderField: name) }
        return stripped
    }

    /// Session delegate: we set the Cookie header by hand, so URLSession would otherwise
    /// copy it onto a redirect to any host.
    private final class RedirectGuard: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
        func urlSession(
            _ session: URLSession,
            task: URLSessionTask,
            willPerformHTTPRedirection response: HTTPURLResponse,
            newRequest request: URLRequest,
            completionHandler: @escaping (URLRequest?) -> Void
        ) {
            completionHandler(ZhihuHTTPClient.sanitizedRedirect(request))
        }
    }
}
