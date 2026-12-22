import Foundation

/// On-device reading history ("仅本机"), newest first, capped at 500 entries.
///
/// Changes are written ~1 s later (debounced) on a background serial queue, so opening a reader page
/// never encodes the whole history on the main thread; `flush()` writes immediately. A file that can't
/// be decoded is moved aside to `history.json.bak` instead of being overwritten.
@Observable
final class LocalHistoryStore {
    static let shared = LocalHistoryStore()

    static let maxItems = 500

    /// Where `shared` keeps its file.
    static var defaultURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("history.json")
    }

    private(set) var items: [HistoryItem] = []
    private(set) var revision = 0
    private let url: URL
    private let writeDelay: TimeInterval
    private let io = DispatchQueue(label: "ZhiReader.LocalHistoryStore.io", qos: .utility)
    @ObservationIgnored private var pendingWrite: DispatchWorkItem?

    /// Tests pass a temporary file URL (and a short or zero delay).
    init(url: URL = LocalHistoryStore.defaultURL, writeDelay: TimeInterval = 1.0) {
        self.url = url
        self.writeDelay = writeDelay
        if let data = try? Data(contentsOf: url) {
            if let decoded = try? JSONDecoder().decode([HistoryItem].self, from: data) {
                items = decoded
            } else {
                // Unreadable (corrupt, or written by an incompatible build): keep it rather than overwrite it.
                let backup = url.appendingPathExtension("bak")
                try? FileManager.default.removeItem(at: backup)
                try? FileManager.default.moveItem(at: url, to: backup)
            }
        }
    }

    func record(_ item: HistoryItem) {
        items.removeAll { $0.id == item.id }
        items.insert(item, at: 0)
        if items.count > Self.maxItems { items.removeLast(items.count - Self.maxItems) }
        revision &+= 1
        scheduleWrite()
    }

    func remove(_ item: HistoryItem) {
        items.removeAll { $0.id == item.id }
        revision &+= 1
        scheduleWrite()
    }

    func clear() {
        items = []
        revision &+= 1
        scheduleWrite()
    }

    /// Forgets everything including the file and its backup (logout).
    func clearAll() {
        pendingWrite?.cancel()
        pendingWrite = nil
        items = []
        revision &+= 1
        let url = url
        io.async {
            try? FileManager.default.removeItem(at: url)
            try? FileManager.default.removeItem(at: url.appendingPathExtension("bak"))
        }
    }

    /// Writes a pending change synchronously and waits until queued file work finishes (tests).
    func flush() {
        guard let pending = pendingWrite else {
            io.sync {}
            return
        }
        pending.cancel()
        pendingWrite = nil
        let snapshot = items
        let url = url
        io.sync { Self.write(snapshot, to: url) }
    }

    var hasPendingWrite: Bool { pendingWrite != nil }

    /// Enqueues any pending write asynchronously on the serial IO queue (zero main-thread block).
    func flushAsync(completion: (@Sendable () -> Void)? = nil) {
        guard let pending = pendingWrite else {
            completion?()
            return
        }
        pending.cancel()
        pendingWrite = nil
        let snapshot = items
        let url = url
        io.async {
            Self.write(snapshot, to: url)
            completion?()
        }
    }

    /// Call on the main thread (all callers are views / main-actor models).
    private func scheduleWrite() {
        pendingWrite?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.pendingWrite = nil
            let snapshot = self.items
            let url = self.url
            self.io.async { Self.write(snapshot, to: url) }
        }
        pendingWrite = work
        DispatchQueue.main.asyncAfter(deadline: .now() + writeDelay, execute: work)
    }

    /// Runs on the IO queue.
    private static func write(_ items: [HistoryItem], to url: URL) {
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(items) { try? data.write(to: url, options: .atomic) }
    }
}

private enum HTMLStripRegex {
    static let lineBreak = try! NSRegularExpression(pattern: #"<br\s*/?>"#, options: [.caseInsensitive])
    static let tag = try! NSRegularExpression(pattern: #"<[^>]+>"#)
    static let entity = try! NSRegularExpression(pattern: #"&(#[0-9]{1,7}|#[xX][0-9a-fA-F]{1,6}|[a-zA-Z]{2,8});"#)
}

extension String {
    /// Rough HTML → plain text for excerpts and question descriptions.
    var strippingHTML: String {
        guard !isEmpty else { return "" }
        if !contains("<") && !contains("&") && !contains("\u{00A0}") {
            return trimmingCharacters(in: .whitespacesAndNewlines)
        }
        var text = self
        if text.contains("<") {
            let ns1 = text as NSString
            text = HTMLStripRegex.lineBreak.stringByReplacingMatches(in: text, range: NSRange(location: 0, length: ns1.length), withTemplate: "\n")
            text = text.replacingOccurrences(of: "</p>", with: "\n")
            let ns2 = text as NSString
            text = HTMLStripRegex.tag.stringByReplacingMatches(in: text, range: NSRange(location: 0, length: ns2.length), withTemplate: "")
        }
        // Named and numeric entities (`&quot;`, `&#34;`, `&#x201C;`…). Some excerpts arrive escaped twice
        // (`&amp;#34;`), so a second pass runs when the first one still leaves an entity behind.
        if text.contains("&") {
            text = ReaderHTMLParser.decodeEntities(text)
            let ns3 = text as NSString
            if text.contains("&"),
               HTMLStripRegex.entity.firstMatch(in: text, range: NSRange(location: 0, length: ns3.length)) != nil {
                text = ReaderHTMLParser.decodeEntities(text)
            }
        }
        if text.contains("\u{00A0}") {
            text = text.replacingOccurrences(of: "\u{00A0}", with: " ")
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
