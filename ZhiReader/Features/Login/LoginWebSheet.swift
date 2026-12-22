import SwiftUI
import WebKit

/// Full-height sheet hosting Zhihu's official sign-in page in a non-persistent WKWebView.
struct LoginWebSheet: View {
    @Environment(ZhihuSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var model = LoginWebModel()

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button("取消") {
                    model.stop()
                    dismiss()
                }
                .font(Typo.sans(15))
                .foregroundStyle(Palette.ink)
                Spacer()
                Text("登录知乎")
                    .font(Typo.title(1, weight: .bold))
                    .foregroundStyle(Palette.ink)
                Spacer()
                Button {
                    model.reload()
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(Palette.ink)
                        .frame(width: 36, height: 36)
                }
                .accessibilityLabel("重新加载")
            }
            .padding(.horizontal, Metrics.gutter)
            .frame(height: 48)

            ZStack(alignment: .top) {
                Palette.hairline.frame(height: 1)
                if model.isLoading {
                    GeometryReader { geo in
                        Palette.blue
                            .frame(width: geo.size.width * max(0.04, model.progress), height: 2)
                            .animation(.easeOut(duration: 0.2), value: model.progress)
                    }
                    .frame(height: 2)
                }
            }
            .frame(height: 2)

            ZStack {
                LoginWebView(webView: model.webView)
                if model.isFinishing {
                    Palette.background.opacity(0.85)
                    ProgressView("正在完成登录…")
                        .font(Typo.sans(13))
                }
            }

            if let message = model.errorMessage {
                Text(message)
                    .font(Typo.sans(12))
                    .foregroundStyle(Palette.destructive)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, Metrics.gutter)
                    .padding(.vertical, 10)
                    .background(Palette.groupedBackground)
            }
        }
        .background(Palette.background.ignoresSafeArea())
        .onAppear {
            model.onLogin = { cookies in
                session.completeLogin(cookies: cookies)
                dismiss()
            }
            model.start()
        }
        .onChange(of: scenePhase) { _, phase in
            model.setBackgroundSuspended(phase != .active, stopLoading: phase == .background)
        }
        .onDisappear { model.stop() }
    }
}

private struct LoginWebView: UIViewRepresentable {
    let webView: WKWebView
    func makeUIView(context: Context) -> WKWebView { webView }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
}

@MainActor
@Observable
final class LoginWebModel: NSObject, WKNavigationDelegate, WKUIDelegate, WKHTTPCookieStoreObserver {
    static let signInURL = URL(string: "https://www.zhihu.com/signin?next=%2F")!
    static let homeURL = "https://www.zhihu.com/"
    static let mobileUserAgent =
        "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"

    var progress: Double = 0
    var isLoading = false
    var isFinishing = false
    var errorMessage: String?
    @ObservationIgnored var onLogin: (([String: String]) -> Void)?
    @ObservationIgnored let webView: WKWebView
    @ObservationIgnored private var progressObservation: NSKeyValueObservation?
    @ObservationIgnored private var loadingObservation: NSKeyValueObservation?
    @ObservationIgnored private var started = false
    @ObservationIgnored private var completed = false
    @ObservationIgnored private var cancelled = false
    /// A login check is running; further cookie changes only ask it to look again.
    @ObservationIgnored private var checking = false
    @ObservationIgnored private var recheckRequested = false
    @ObservationIgnored private var retriedForDeviceCookie = false
    @ObservationIgnored private var lifecycleObservers: [NSObjectProtocol] = []

    override init() {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.allowsInlineMediaPlayback = false
        config.mediaTypesRequiringUserActionForPlayback = .all
        let view = WKWebView(frame: .zero, configuration: config)
        view.customUserAgent = Self.mobileUserAgent
        view.allowsBackForwardNavigationGestures = true
        view.isOpaque = false
        view.backgroundColor = UIColor(Palette.background)
        webView = view
        super.init()
        view.navigationDelegate = self
        view.uiDelegate = self
        progressObservation = view.observe(\.estimatedProgress, options: [.new]) { [weak self] web, _ in
            MainActor.assumeIsolated {
                self?.progress = web.estimatedProgress
            }
        }
        loadingObservation = view.observe(\.isLoading, options: [.new]) { [weak self] web, _ in
            MainActor.assumeIsolated {
                self?.isLoading = web.isLoading
            }
        }
        let center = NotificationCenter.default
        lifecycleObservers = [
            center.addObserver(forName: UIApplication.willResignActiveNotification, object: nil, queue: nil) { [weak self] _ in
                let run: @MainActor () -> Void = { self?.setBackgroundSuspended(true, stopLoading: false) }
                if Thread.isMainThread { MainActor.assumeIsolated(run) } else { DispatchQueue.main.async { MainActor.assumeIsolated(run) } }
            },
            center.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: nil) { [weak self] _ in
                let run: @MainActor () -> Void = { self?.setBackgroundSuspended(true, stopLoading: true) }
                if Thread.isMainThread { MainActor.assumeIsolated(run) } else { DispatchQueue.main.async { MainActor.assumeIsolated(run) } }
            },
        ]
    }

    deinit {
        for observer in lifecycleObservers { NotificationCenter.default.removeObserver(observer) }
    }

    func start() {
        guard !started else { return }
        started = true
        webView.configuration.websiteDataStore.httpCookieStore.add(self)
        webView.load(URLRequest(url: Self.signInURL))
    }

    func stop() {
        cancelled = true
        isFinishing = false
        onLogin = nil
        for observer in lifecycleObservers { NotificationCenter.default.removeObserver(observer) }
        lifecycleObservers.removeAll()
        progressObservation = nil
        loadingObservation = nil
        webView.configuration.websiteDataStore.httpCookieStore.remove(self)
        webView.pauseAllMediaPlayback(completionHandler: nil)
        webView.setAllMediaPlaybackSuspended(true, completionHandler: nil)
        webView.stopLoading()
        webView.navigationDelegate = nil
        webView.uiDelegate = nil
        webView.loadHTMLString("", baseURL: nil)
    }

    func reload() {
        errorMessage = nil
        if webView.url == nil {
            webView.load(URLRequest(url: Self.signInURL))
        } else {
            webView.reload()
        }
    }

    func setBackgroundSuspended(_ suspended: Bool, stopLoading: Bool = false) {
        if suspended {
            webView.pauseAllMediaPlayback(completionHandler: nil)
            webView.setAllMediaPlaybackSuspended(true, completionHandler: nil)
            if stopLoading, webView.isLoading { webView.stopLoading() }
        } else {
            webView.setAllMediaPlaybackSuspended(false, completionHandler: nil)
        }
    }

    // MARK: Success detection

    /// `z_c0` appearing in the cookie store.
    nonisolated func cookiesDidChange(in cookieStore: WKHTTPCookieStore) {
        Task { @MainActor [weak self] in await self?.checkForLogin() }
    }

    /// Navigation finished on the home page.
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        if LoginWebModel.isHome(webView.url) {
            Task { [weak self] in await self?.checkForLogin() }
        }
    }

    private static func isHome(_ url: URL?) -> Bool {
        url?.absoluteString == homeURL
    }

    private func zhihuCookies() async -> [String: String] {
        let all = await webView.configuration.websiteDataStore.httpCookieStore.allCookies()
        return Self.flattenZhihuCookies(all)
    }

    /// zhihu.com cookies by name. When a name exists for several domains/paths, the one for
    /// `.zhihu.com` with path `/` wins (that is the one the API requests need).
    nonisolated static func flattenZhihuCookies(_ all: [HTTPCookie]) -> [String: String] {
        var best: [String: (value: String, rank: Int)] = [:]
        for cookie in all where !cookie.value.isEmpty {
            let domain = cookie.domain.hasPrefix(".") ? String(cookie.domain.dropFirst()) : cookie.domain
            guard domain == "zhihu.com" || domain.hasSuffix(".zhihu.com") else { continue }
            let rank = (cookie.domain == ".zhihu.com" ? 2 : 0) + (cookie.path == "/" ? 1 : 0)
            if let current = best[cookie.name], current.rank >= rank { continue }
            best[cookie.name] = (cookie.value, rank)
        }
        return best.mapValues { $0.value }
    }

    /// Re-entrant callers (cookie changes, page loads) never run two checks at once; a call
    /// made while one is running makes it look again when it finds no `z_c0` yet.
    private func checkForLogin() async {
        guard !completed, !cancelled else { return }
        guard !checking else {
            recheckRequested = true
            return
        }
        checking = true
        defer { checking = false }
        repeat {
            recheckRequested = false
            if await attemptLogin() { return }
        } while recheckRequested && !completed && !cancelled
    }

    /// Returns false when there is no `z_c0` yet, true once this attempt has finished either way.
    private func attemptLogin() async -> Bool {
        var cookies = await zhihuCookies()
        guard !completed, !cancelled else { return true }
        guard let z = cookies["z_c0"], !z.isEmpty else { return false }
        isFinishing = true
        errorMessage = nil

        // d_c0 is set by zhihu.com pages themselves; give it a moment, then reload once.
        var attempts = 0
        while cookies["d_c0"] == nil, attempts < 6, !cancelled {
            try? await Task.sleep(for: .milliseconds(500))
            cookies = await zhihuCookies()
            attempts += 1
        }
        if cookies["d_c0"] == nil, !retriedForDeviceCookie, !cancelled {
            retriedForDeviceCookie = true
            if let home = URL(string: Self.homeURL) { webView.load(URLRequest(url: home)) }
            for _ in 0..<10 where cookies["d_c0"] == nil && !cancelled {
                try? await Task.sleep(for: .milliseconds(500))
                cookies = await zhihuCookies()
            }
        }
        // Cancelled (sheet closed) while waiting: do not log in behind the user's back.
        guard !completed, !cancelled else {
            isFinishing = false
            return true
        }
        guard cookies["d_c0"] != nil else {
            isFinishing = false
            errorMessage = "登录没有完成，请点右上角重新加载后重试。"
            return true
        }
        completed = true
        isFinishing = false
        onLogin?(cookies)
        return true
    }

    // MARK: Navigation policy

    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
    ) {
        // Ignore app deep links such as zhihu:// that the sign-in page may try to open.
        if let scheme = navigationAction.request.url?.scheme?.lowercased(),
           scheme != "http", scheme != "https", scheme != "about" {
            decisionHandler(.cancel)
        } else {
            decisionHandler(.allow)
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        report(error)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        report(error)
    }

    private func report(_ error: Error) {
        let ns = error as NSError
        guard ns.code != NSURLErrorCancelled else { return }
        errorMessage = "页面加载失败：\(ns.userMessage)"
    }

    /// Open `target=_blank` links in the same web view.
    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        if navigationAction.targetFrame == nil, let url = navigationAction.request.url {
            webView.load(URLRequest(url: url))
        }
        return nil
    }
}

private extension WKHTTPCookieStore {
    func allCookies() async -> [HTTPCookie] {
        await withCheckedContinuation { continuation in
            getAllCookies { continuation.resume(returning: $0) }
        }
    }
}
