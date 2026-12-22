import Foundation

/// Chinese, user-facing text for errors shown on screen (instead of `localizedDescription`, which is
/// system English for URL errors and technical for HTTP / parsing failures).
extension Error {
    /// What to tell the user. Empty for cancellations, which should show nothing.
    var userMessage: String { ErrorText.message(for: self) }

    /// The error means the session is gone (logged out / Zhihu wants verification): offer 重新登录.
    var needsLogin: Bool {
        guard let error = self as? ZhihuError else { return false }
        switch error {
        case .notLoggedIn, .riskControl: return true
        case .http, .decoding: return false
        }
    }
}

enum ErrorText {
    static func message(for error: Error) -> String {
        if error is CancellationError { return "" }
        if let zhihu = error as? ZhihuError { return message(for: zhihu) }
        if let url = error as? URLError { return message(for: url.code) ?? error.localizedDescription }
        let ns = error as NSError
        if ns.domain == NSURLErrorDomain, let text = message(for: URLError.Code(rawValue: ns.code)) { return text }
        return error.localizedDescription
    }

    private static func message(for code: URLError.Code) -> String? {
        switch code {
        case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed:
            return "当前没有网络连接"
        case .timedOut:
            return "请求超时，请稍后重试"
        case .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed, .secureConnectionFailed:
            return "连接不上知乎，请检查网络"
        case .cancelled:
            return ""
        default:
            return nil
        }
    }

    private static func message(for error: ZhihuError) -> String {
        switch error {
        case .notLoggedIn:
            return "登录已失效，请重新登录"
        case .riskControl:
            return error.errorDescription ?? "知乎要求验证，请重新登录"
        case .http(let code, let message):
            let text = message.trimmingCharacters(in: .whitespacesAndNewlines)
            if containsChinese(text) { return text }
            switch code {
            case 500...599: return "知乎暂时无法访问（错误 \(code)）"
            case 403: return "没有权限查看（错误 \(code)）"
            case 404: return "内容不存在或已删除"
            default: return "请求失败（\(code)）"
            }
        case .decoding(let what):
            // `decoding` also carries complete messages written for the user ("评论不能为空",
            // "你已经回答过这个问题"); only a bare noun ("回答") or a technical note is replaced.
            let text = what.trimmingCharacters(in: .whitespacesAndNewlines)
            if text.count <= 3 || !containsChinese(text) || text.localizedCaseInsensitiveContains("JSON") {
                return "数据格式有变化，暂时无法显示"
            }
            return text
        }
    }

    static func containsChinese(_ text: String) -> Bool {
        text.unicodeScalars.contains { (0x4E00...0x9FFF).contains($0.value) }
    }
}
