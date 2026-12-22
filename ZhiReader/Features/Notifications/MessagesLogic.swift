import SwiftUI

/// Locally echoed messages (`local-…` ids, used when the send response carries no id) and how they are
/// retired once the server's own copy shows up.
enum MessagesLocalEcho {
    static let idPrefix = "local-"

    static func isLocal(_ message: PrivateMessage) -> Bool { message.id.hasPrefix(idPrefix) }

    /// Drops every local echo that a server message matches (same side, identical text, times within
    /// `window` seconds). Each server message retires at most one echo, so sending "ok" twice keeps the
    /// second echo until the server has two. Non-local entries and the order are kept.
    static func pruned(_ local: [PrivateMessage], against server: [PrivateMessage], window: TimeInterval = 120) -> [PrivateMessage] {
        var used = Set<Int>()
        return local.filter { echo in
            guard isLocal(echo), let echoDate = echo.date else { return true }
            let text = echo.text.trimmingCharacters(in: .whitespacesAndNewlines)
            for (index, candidate) in server.enumerated() where !used.contains(index) {
                guard !isLocal(candidate), candidate.isMine == echo.isMine,
                      let date = candidate.date, abs(date.timeIntervalSince(echoDate)) <= window,
                      candidate.text.trimmingCharacters(in: .whitespacesAndNewlines) == text else { continue }
                used.insert(index)
                return false
            }
            return true
        }
    }
}

/// Turns bare http(s) URLs in message text into tappable links.
enum MessagesLinkifier {
    private static let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)

    /// Each detected http/https link with its exact range in `text` (not a re-search for its text, which
    /// would always find the first occurrence).
    static func linkSpans(in text: String) -> [(url: URL, range: Range<String.Index>)] {
        guard let detector else { return [] }
        let whole = NSRange(location: 0, length: (text as NSString).length)
        return detector.matches(in: text, range: whole).compactMap { match in
            guard let url = match.url,
                  let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
                  let range = Range(match.range, in: text) else { return nil }
            return (url, range)
        }
    }

    static func attributed(_ text: String, mine: Bool) -> AttributedString {
        var result = AttributedString(text)
        for span in linkSpans(in: text) {
            guard let range = Range<AttributedString.Index>(span.range, in: result) else { continue }
            result[range].link = span.url
            result[range].underlineStyle = .single
            if mine { result[range].foregroundColor = Palette.onBlue }
        }
        return result
    }
}

/// Linkified text per message id, so scrolling and typing don't re-run `NSDataDetector`.
@MainActor
final class MessagesLinkCache {
    private var store: [String: AttributedString] = [:]

    func attributed(for message: PrivateMessage) -> AttributedString {
        if let hit = store[message.id] { return hit }
        if store.count > 400 { store.removeAll() }
        let value = MessagesLinkifier.attributed(message.text, mine: message.isMine)
        store[message.id] = value
        return value
    }
}
