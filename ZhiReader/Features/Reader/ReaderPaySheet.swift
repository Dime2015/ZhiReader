import SwiftUI
import WebKit

/// Zhihu's own page (a column, answer or article), signed in with the app's session, where 订阅 / 购买 go
/// through Zhihu's official checkout (it hands off to 支付宝 / 微信). Payment details never pass through
/// this app. The reader reloads when the sheet closes, so a purchase shows up right away.
struct ReaderPaySheet: View {
    var url: URL
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var model = ReaderPayWebModel()

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                Button {
                    model.webView.goBack()
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 16, weight: .medium))
                        .frame(width: 36, height: 36)
                }
                .disabled(!model.canGoBack)
                .opacity(model.canGoBack ? 1 : 0.3)
                .accessibilityLabel("返回上一页")
                Spacer()
                Text(model.title.isEmpty ? "解锁全文" : model.title)
                    .font(Typo.title(1, weight: .bold))
                    .lineLimit(1)
                Spacer()
                Button {
                    model.setDesktop(!model.isDesktop)
                } label: {
                    Image(systemName: model.isDesktop ? "desktopcomputer" : "iphone")
                        .font(.system(size: 15, weight: .medium))
                        .frame(width: 36, height: 36)
                }
                .accessibilityLabel(model.isDesktop ? "切换到手机版网页" : "切换到电脑版网页")
                Button("完成") { dismiss() }
                    .font(Typo.sans(15, weight: .semibold))
            }
            .foregroundStyle(Palette.ink)
            .padding(.horizontal, Metrics.gutter - 8)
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

            ReaderPayWebView(webView: model.webView)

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
        .swipeRightToDismissSheet(enabled: !model.canGoBack)
        .task { await model.load(url, cookies: ZhihuSession.shared.cookieSnapshot().cookies) }
        .onChange(of: scenePhase) { _, phase in
            model.setBackgroundSuspended(phase != .active, stopLoading: phase == .background)
        }
        .onDisappear { model.teardown() }
    }
}

private struct ReaderPayWebView: UIViewRepresentable {
    let webView: WKWebView
    func makeUIView(context: Context) -> WKWebView { webView }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
}

@Observable
@MainActor
final class ReaderPayWebModel: NSObject, WKNavigationDelegate, WKUIDelegate {
    var progress: Double = 0
    var isLoading = false
    var canGoBack = false
    var title = ""
    var errorMessage: String?
    /// Zhihu's desktop site (its mobile site has no checkout). Remembered between sheets.
    private(set) var isDesktop = UserDefaults.standard.bool(forKey: ReaderPayWebModel.desktopKey)

    private static let desktopKey = "zhihuWeb.desktop"
    private static let desktopUserAgent =
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15"

    @ObservationIgnored let webView: WKWebView
    @ObservationIgnored private var observations: [NSKeyValueObservation] = []
    @ObservationIgnored private var lifecycleObservers: [NSObjectProtocol] = []

    override init() {
        let config = WKWebViewConfiguration()
        // Fresh store each time: only the session cookies handed in below, nothing left behind.
        config.websiteDataStore = .nonPersistent()
        config.allowsInlineMediaPlayback = false
        config.mediaTypesRequiringUserActionForPlayback = .all
        let view = WKWebView(frame: .zero, configuration: config)
        view.allowsBackForwardNavigationGestures = true
        view.isOpaque = false
        view.backgroundColor = UIColor(Palette.background)
        webView = view
        super.init()
        applyUserAgent()
        view.navigationDelegate = self
        view.uiDelegate = self
        observations = [
            view.observe(\.estimatedProgress, options: [.new]) { [weak self] web, _ in
                MainActor.assumeIsolated {
                    self?.progress = web.estimatedProgress
                }
            },
            view.observe(\.isLoading, options: [.new]) { [weak self] web, _ in
                MainActor.assumeIsolated {
                    self?.isLoading = web.isLoading
                }
            },
            view.observe(\.canGoBack, options: [.new]) { [weak self] web, _ in
                MainActor.assumeIsolated {
                    self?.canGoBack = web.canGoBack
                }
            },
            view.observe(\.title, options: [.new]) { [weak self] web, _ in
                MainActor.assumeIsolated {
                    self?.title = web.title ?? ""
                }
            },
        ]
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

    func setDesktop(_ desktop: Bool) {
        isDesktop = desktop
        UserDefaults.standard.set(desktop, forKey: Self.desktopKey)
        applyUserAgent()
        webView.reload()
    }

    private func applyUserAgent() {
        webView.customUserAgent = isDesktop ? Self.desktopUserAgent : LoginWebModel.mobileUserAgent
        // The desktop site is laid out for ~1200 pt; let it render wide and pinch-zoom like Safari's desktop mode.
        webView.configuration.defaultWebpagePreferences.preferredContentMode = isDesktop ? .desktop : .mobile
    }

    func load(_ url: URL, cookies: [String: String]) async {
        let store = webView.configuration.websiteDataStore.httpCookieStore
        let builtCookies = cookies.compactMap { name, value in
            HTTPCookie(properties: [
                .domain: ".zhihu.com", .path: "/", .name: name, .value: value, .secure: "TRUE",
            ])
        }
        await withTaskGroup(of: Void.self) { group in
            for cookie in builtCookies {
                group.addTask {
                    await store.setCookie(cookie)
                }
            }
        }
        webView.load(URLRequest(url: url))
    }

    func teardown() {
        for observer in lifecycleObservers { NotificationCenter.default.removeObserver(observer) }
        lifecycleObservers.removeAll()
        observations.removeAll()
        webView.pauseAllMediaPlayback(completionHandler: nil)
        webView.setAllMediaPlaybackSuspended(true, completionHandler: nil)
        webView.stopLoading()
        webView.navigationDelegate = nil
        webView.uiDelegate = nil
        webView.loadHTMLString("", baseURL: nil)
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

    // MARK: Navigation policy

    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void
    ) {
        guard let url = navigationAction.request.url, let scheme = url.scheme?.lowercased() else {
            decisionHandler(.allow)
            return
        }
        if ["http", "https", "about", "blob", "data"].contains(scheme) {
            decisionHandler(.allow)
            return
        }
        // The page's "打开 App" and any cashier hand off to the Zhihu App or 支付宝 / 微信: let iOS open those.
        if Self.appSchemes.contains(scheme) {
            UIApplication.shared.open(url)
        }
        decisionHandler(.cancel)
    }

    private static let appSchemes: Set<String> = ["zhihu", "alipay", "alipays", "weixin", "wechat", "unionpay", "uppaywallet"]

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        errorMessage = nil
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        report(error)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        report(error)
    }

    private func report(_ error: Error) {
        let ns = error as NSError
        // Cancelled loads and handed-off app links (WebKit "frame load interrupted") are not failures.
        guard ns.code != NSURLErrorCancelled, ns.code != 102 else { return }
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

/// Shown under the free part of paid content the account can't read in full yet.
struct ReaderPaywallCard: View {
    var paywall: ReaderPaywall
    /// False when Zhihu sent no free part at all.
    var hasPreview: Bool
    var theme: ReaderTheme
    var onUnlock: () -> Void
    var onOpenApp: () -> Void

    private var title: String {
        switch (paywall.kind, hasPreview) {
        case (.paidColumn, true): "以下内容来自付费专栏"
        case (.paidColumn, false): "这是付费专栏内容"
        case (.paid, true): "以下内容需要付费阅读"
        case (.paid, false): "这是付费内容"
        }
    }

    /// Column name, then what unlocks it, with Zhihu's prices when the paywall card has them.
    private var message: String {
        var lines: [String] = []
        if let column = paywall.card?.columnTitle { lines.append("「\(column)」") }
        var ways: [String] = []
        if let price = paywall.card?.columnPrice, price > 0 { ways.append("订阅专栏 \(Self.yuan(price))") }
        if let card = paywall.card, card.canSinglePurchase, card.price > 0 { ways.append("单篇购买 \(Self.yuan(card.price))") }
        if ways.isEmpty {
            lines.append(paywall.kind == .paidColumn ? "订阅专栏后可阅读全文。" : "购买后可阅读全文。")
        } else {
            lines.append(ways.joined(separator: "，或") + " 后可阅读全文。")
        }
        return lines.joined(separator: "\n")
    }

    /// 6900 → "¥69"，990 → "¥9.9".
    static func yuan(_ fen: Int) -> String {
        fen % 100 == 0 ? "¥\(fen / 100)" : String(format: "¥%.2f", Double(fen) / 100).replacingOccurrences(of: #"0$"#, with: "", options: .regularExpression)
    }

    var body: some View {
        VStack(spacing: 10) {
            if hasPreview {
                // Fades the end of the free part into the card.
                LinearGradient(colors: [theme.background.opacity(0), theme.background], startPoint: .top, endPoint: .bottom)
                    .frame(height: 56)
                    .padding(.top, -56)
                    .allowsHitTesting(false)
            }
            Image(systemName: "lock")
                .font(.system(size: 20))
                .foregroundStyle(theme.secondary)
            Text(title)
                .font(Typo.title(1, weight: .semibold))
                .foregroundStyle(theme.text)
            Text(message)
                .font(Typo.rowExcerpt)
                .foregroundStyle(theme.secondary)
                .multilineTextAlignment(.center)
            Button(action: onUnlock) {
                Text(paywall.kind == .paidColumn ? "去订阅" : "去购买")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Palette.onBlue)
                    .padding(.horizontal, 28).frame(height: 40)
                    .background(theme.accent, in: Capsule())
            }
            .buttonStyle(.plain)
            .padding(.top, 6)
            Button(action: onOpenApp) {
                Text("在知乎 App 中打开")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(theme.accent)
                    .frame(height: 32)
            }
            .buttonStyle(.plain)
            Label("知乎官方页面付款", systemImage: "lock")
                .font(.system(size: 11))
                .foregroundStyle(theme.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, hasPreview ? 8 : 56)
        .padding(.bottom, 40)
        .padding(.horizontal, 32)
    }
}
