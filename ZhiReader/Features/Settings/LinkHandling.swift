import SafariServices
import SwiftUI

/// Opens http(s) links the way 设置 → 链接打开方式 says: in an in-app `SFSafariViewController`
/// (App 内) or in the system browser (Safari).
enum LinkOpener {
    static func isWebURL(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased() else { return false }
        return scheme == "http" || scheme == "https"
    }

    @MainActor
    static func open(_ url: URL, mode: LinkOpenMode) {
        switch mode {
        case .safari:
            UIApplication.shared.open(url)
        case .inApp:
            guard let top = topViewController() else {
                UIApplication.shared.open(url)
                return
            }
            let safari = SFSafariViewController(url: url)
            safari.dismissButtonStyle = .close
            top.present(safari, animated: true)
        }
    }

    @MainActor
    private static func topViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
        let window = scene?.windows.first(where: \.isKeyWindow) ?? scene?.windows.first
        var top = window?.rootViewController
        while let presented = top?.presentedViewController, !presented.isBeingDismissed { top = presented }
        return top
    }
}

/// App-level `OpenURLAction`: every `openURL(...)` in the app that the reader does not handle itself
/// (the reader has its own router for Zhihu links) ends up here. Also configures the image cache once.
private struct LinkHandlingModifier: ViewModifier {
    init() { ImageCacheStore.configure() }

    func body(content: Content) -> some View {
        content.environment(\.openURL, OpenURLAction { url in
            guard LinkOpener.isWebURL(url) else { return .systemAction }
            let mode = AppSettings.shared.linkOpenMode
            MainActor.assumeIsolated { LinkOpener.open(url, mode: mode) }
            return .handled
        })
    }
}

extension View {
    /// Install once at the root of the app.
    func zhiLinkHandling() -> some View { modifier(LinkHandlingModifier()) }
}

/// Opens content that the reader cannot render natively in the official Zhihu app via `zhihu://`,
/// falling back to the corresponding web page when the official app is not installed.
enum ZhihuAppOpener {
    static func appURL(for ref: ContentRef) -> URL? {
        guard !ref.id.isEmpty else { return nil }
        switch ref.kind {
        case .answer: return URL(string: "zhihu://answers/\(ref.id)")
        case .article: return URL(string: "zhihu://articles/\(ref.id)")
        case .pin: return URL(string: "zhihu://pin/\(ref.id)")
        case .question: return URL(string: "zhihu://questions/\(ref.id)")
        case .video: return URL(string: "zhihu://zvideo/\(ref.id)")
        case .daily, .unknown: return nil
        }
    }

    static func webURL(for ref: ContentRef, questionID: String? = nil) -> URL? {
        guard !ref.id.isEmpty else { return nil }
        switch ref.kind {
        case .answer:
            if let questionID, !questionID.isEmpty {
                return URL(string: "https://www.zhihu.com/question/\(questionID)/answer/\(ref.id)")
            }
            return URL(string: "https://www.zhihu.com/answer/\(ref.id)")
        case .article: return URL(string: "https://zhuanlan.zhihu.com/p/\(ref.id)")
        case .pin: return URL(string: "https://www.zhihu.com/pin/\(ref.id)")
        case .question: return URL(string: "https://www.zhihu.com/question/\(ref.id)")
        case .video: return URL(string: "https://www.zhihu.com/zvideo/\(ref.id)")
        case .daily: return URL(string: "https://daily.zhihu.com/story/\(ref.id)")
        case .unknown: return nil
        }
    }

    static func appURL(forWebURL url: URL) -> URL? {
        if url.scheme?.lowercased() == "zhihu" { return url }
        if let ref = ContentLinks.ref(fromLink: url.absoluteString) {
            return appURL(for: ref)
        }
        guard let host = url.host?.lowercased(), host == "zhihu.com" || host.hasSuffix(".zhihu.com") else {
            return nil
        }
        let parts = url.pathComponents.filter { $0 != "/" }
        if host == "zhuanlan.zhihu.com", parts.count == 1, !["write", "p", "api"].contains(parts[0]) {
            return URL(string: "zhihu://columns/\(parts[0])")
        }
        guard parts.count >= 2 else { return nil }
        switch parts[0] {
        case "people", "org": return URL(string: "zhihu://people/\(parts[1])")
        case "topic": return URL(string: "zhihu://topics/\(parts[1])")
        case "column": return URL(string: "zhihu://columns/\(parts[1])")
        case "roundtable": return URL(string: "zhihu://roundtable/\(parts[1])")
        case "lives": return URL(string: "zhihu://lives/\(parts[1])")
        default: return nil
        }
    }

    static func canOpenExternally(ref: ContentRef, questionID: String? = nil, fallbackURL: URL? = nil) -> Bool {
        appURL(for: ref) != nil || fallbackURL != nil || webURL(for: ref, questionID: questionID) != nil
    }

    @MainActor
    static func open(
        ref: ContentRef,
        questionID: String? = nil,
        fallbackURL: URL? = nil,
        completion: (@MainActor (Bool) -> Void)? = nil
    ) {
        let app = appURL(for: ref) ?? fallbackURL.flatMap(appURL(forWebURL:))
        let web = fallbackURL ?? webURL(for: ref, questionID: questionID)
        if let app {
            UIApplication.shared.open(app) { opened in
                Task { @MainActor in
                    if opened {
                        completion?(true)
                    } else if let web {
                        LinkOpener.open(web, mode: AppSettings.shared.linkOpenMode)
                        completion?(false)
                    } else {
                        completion?(false)
                    }
                }
            }
        } else if let web {
            LinkOpener.open(web, mode: AppSettings.shared.linkOpenMode)
            completion?(false)
        } else {
            completion?(false)
        }
    }

    @MainActor
    static func open(url: URL, completion: (@MainActor (Bool) -> Void)? = nil) {
        if let app = appURL(forWebURL: url) {
            UIApplication.shared.open(app) { opened in
                Task { @MainActor in
                    if opened {
                        completion?(true)
                    } else {
                        LinkOpener.open(url, mode: AppSettings.shared.linkOpenMode)
                        completion?(false)
                    }
                }
            }
        } else {
            LinkOpener.open(url, mode: AppSettings.shared.linkOpenMode)
            completion?(false)
        }
    }
}
