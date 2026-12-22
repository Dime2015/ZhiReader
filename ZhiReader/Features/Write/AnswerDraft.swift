import Foundation

/// An image uploaded to Zhihu for an answer.
struct UploadedImage: Codable, Hashable {
    var url: String
    var rawWidth: Int
    var rawHeight: Int
    var watermark: Bool?
    var watermarkURL: String?
}

/// The answer's 设置 panel: who may comment, 禁止转载 and 创作声明. Sent with the draft and the publish request.
struct AnswerSettings: Codable, Hashable {
    /// `comment_permission`. Values from the `zhihuapi` docs (Answers › Add Answer / Set Comment Permission),
    /// which list `all`, `censor`, `followee` and `nobody`; Zhihu++ only ever sends `all`.
    enum CommentPermission: String, Codable, CaseIterable, Identifiable {
        case all, followee, nobody
        var id: String { rawValue }
        var label: String {
            switch self {
            case .all: "所有人"
            case .followee: "我关注的人"
            case .nobody: "关闭评论"
            }
        }
    }

    /// `disclaimer_type` (创作声明). Only the value Zhihu++ sends is known; the other official types aren't.
    enum Disclaimer: String, Codable, CaseIterable, Identifiable {
        case none
        var id: String { rawValue }
        var label: String { "无声明" }
        /// `disclaimer_status`.
        var status: String { self == .none ? "close" : "open" }
    }

    var commentPermission: CommentPermission = .all
    /// 禁止转载 (`reshipment_settings` "disallowed" instead of "allowed").
    var forbidReshipment = false
    var disclaimer: Disclaimer = .none

    var reshipmentValue: String { forbidReshipment ? "disallowed" : "allowed" }
}

/// Local drafts of answers, per question: the editor's HTML plus its settings.
enum AnswerDraft {
    struct Stored: Codable, Equatable {
        var html: String
        var settings: AnswerSettings
    }

    /// Every draft key starts with this (current, per-account and legacy keys alike).
    private static let keyPrefix = "answerDraft."
    private static let fileQueue = DispatchQueue(label: "ZhiReader.AnswerDraft.io", qos: .utility)
    private static let cacheLock = NSLock()
    private static var memoryCache: [String: Stored] = [:]
    private static var removedKeys = Set<String>()

    private static var defaultDirectory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("AnswerDrafts", isDirectory: true)
    }

    private static func usesFileStore(defaults: UserDefaults, directory: URL?) -> Bool {
        directory != nil || defaults === UserDefaults.standard
    }

    private static func fileURL(for storageKey: String, in directory: URL) -> URL {
        let safe = storageKey.map { ch -> Character in
            (ch.isASCII && (ch.isLetter || ch.isNumber || ch == "." || ch == "-" || ch == "_")) ? ch : "_"
        }
        return directory.appendingPathComponent(String(safe) + ".json")
    }

    private static func cacheKey(_ storageKey: String, in directory: URL) -> String {
        "\(directory.path)#\(storageKey)"
    }

    /// Drafts of `account` (the member id) are kept apart from other accounts' drafts; without an account
    /// (not known yet) the shared key of earlier versions is used.
    static func key(_ questionID: String, account: String? = nil) -> String {
        guard let account, !account.isEmpty else { return "answerDraft.v2.\(questionID)" }
        return "answerDraft.v2.\(account).\(questionID)"
    }
    /// Drafts written by the earlier block editor (`[{content: text | image}]`).
    private static func legacyKey(_ questionID: String) -> String { "answerDraft.\(questionID)" }

    static func load(questionID: String, account: String? = nil, defaults: UserDefaults = .standard,
                     directory: URL? = nil) -> Stored? {
        if usesFileStore(defaults: defaults, directory: directory) {
            let dir = directory ?? defaultDirectory
            let primaryKey = key(questionID, account: account)
            if let hit = loadFromFileStore(storageKey: primaryKey, in: dir) {
                return hit
            }
            if let data = defaults.data(forKey: primaryKey),
               let stored = try? JSONDecoder().decode(Stored.self, from: data) {
                save(stored, questionID: questionID, account: account, defaults: defaults, directory: dir)
                defaults.removeObject(forKey: primaryKey)
                return stored
            }
            if account?.isEmpty == false {
                let sharedKey = key(questionID)
                if let shared = loadFromFileStore(storageKey: sharedKey, in: dir) {
                    save(shared, questionID: questionID, account: account, defaults: defaults, directory: dir)
                    clearKeyFromFileStore(sharedKey, in: dir)
                    return shared
                }
                if let data = defaults.data(forKey: sharedKey),
                   let stored = try? JSONDecoder().decode(Stored.self, from: data) {
                    save(stored, questionID: questionID, account: account, defaults: defaults, directory: dir)
                    defaults.removeObject(forKey: sharedKey)
                    return stored
                }
            }
            guard let data = defaults.data(forKey: legacyKey(questionID)),
                  let blocks = try? JSONDecoder().decode([LegacyBlock].self, from: data)
            else { return nil }
            let migrated = Stored(html: legacyHTML(blocks), settings: AnswerSettings())
            save(migrated, questionID: questionID, account: account, defaults: defaults, directory: dir)
            defaults.removeObject(forKey: legacyKey(questionID))
            return migrated
        }

        if let data = defaults.data(forKey: key(questionID, account: account)),
           let stored = try? JSONDecoder().decode(Stored.self, from: data) {
            return stored
        }
        if account?.isEmpty == false {
            // A draft saved before drafts were kept per account: it moves to this account.
            let shared = key(questionID)
            if let data = defaults.data(forKey: shared), let stored = try? JSONDecoder().decode(Stored.self, from: data) {
                save(stored, questionID: questionID, account: account, defaults: defaults)
                defaults.removeObject(forKey: shared)
                return stored
            }
        }
        guard let data = defaults.data(forKey: legacyKey(questionID)),
              let blocks = try? JSONDecoder().decode([LegacyBlock].self, from: data)
        else { return nil }
        let migrated = Stored(html: legacyHTML(blocks), settings: AnswerSettings())
        save(migrated, questionID: questionID, account: account, defaults: defaults)
        return migrated
    }

    /// An empty answer removes the draft.
    static func save(_ draft: Stored, questionID: String, defaults: UserDefaults = .standard) {
        save(draft, questionID: questionID, account: nil, isEmpty: nil, defaults: defaults, directory: nil)
    }

    /// An empty answer removes the draft. `isEmpty`, when the caller already knows it, saves parsing the HTML.
    static func save(_ draft: Stored, questionID: String, account: String?, isEmpty: Bool? = nil,
                     defaults: UserDefaults = .standard, directory: URL? = nil) {
        defaults.removeObject(forKey: legacyKey(questionID))
        let storageKey = key(questionID, account: account)
        let empty = isEmpty ?? AnswerHTML.isEmpty(AnswerHTML.parse(draft.html))

        if usesFileStore(defaults: defaults, directory: directory) {
            let dir = directory ?? defaultDirectory
            defaults.removeObject(forKey: storageKey)
            let cKey = cacheKey(storageKey, in: dir)
            let url = fileURL(for: storageKey, in: dir)
            cacheLock.lock()
            if empty {
                memoryCache.removeValue(forKey: cKey)
                removedKeys.insert(cKey)
            } else {
                memoryCache[cKey] = draft
                removedKeys.remove(cKey)
            }
            cacheLock.unlock()

            fileQueue.async {
                if empty {
                    try? FileManager.default.removeItem(at: url)
                } else {
                    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                    if let data = try? JSONEncoder().encode(draft) {
                        try? data.write(to: url, options: .atomic)
                    }
                }
            }
            return
        }

        if empty {
            defaults.removeObject(forKey: storageKey)
        } else if let data = try? JSONEncoder().encode(draft) {
            defaults.set(data, forKey: storageKey)
        }
    }

    static func clear(questionID: String, account: String? = nil, defaults: UserDefaults = .standard,
                      directory: URL? = nil) {
        defaults.removeObject(forKey: key(questionID, account: account))
        defaults.removeObject(forKey: key(questionID))
        defaults.removeObject(forKey: legacyKey(questionID))
        if usesFileStore(defaults: defaults, directory: directory) {
            let dir = directory ?? defaultDirectory
            clearKeyFromFileStore(key(questionID, account: account), in: dir)
            clearKeyFromFileStore(key(questionID), in: dir)
        }
    }

    /// Removes every local draft (all accounts); for logout.
    static func removeAll(defaults: UserDefaults = .standard, directory: URL? = nil) {
        for key in defaults.dictionaryRepresentation().keys where key.hasPrefix(keyPrefix) {
            defaults.removeObject(forKey: key)
        }
        if usesFileStore(defaults: defaults, directory: directory) {
            let dir = directory ?? defaultDirectory
            let prefix = "\(dir.path)#"
            cacheLock.lock()
            let existingKeys = Array(memoryCache.keys.filter { $0.hasPrefix(prefix) })
            for k in existingKeys {
                memoryCache.removeValue(forKey: k)
                removedKeys.insert(k)
            }
            cacheLock.unlock()
            fileQueue.async {
                try? FileManager.default.removeItem(at: dir)
            }
        }
    }

    /// Waits for queued file writes/deletes to finish (tests).
    static func flush() {
        fileQueue.sync {}
    }

    /// Invokes `completion` once all previously queued draft writes/deletes have finished.
    static func flushAsync(completion: @escaping @Sendable () -> Void) {
        fileQueue.async { completion() }
    }

    private static func loadFromFileStore(storageKey: String, in directory: URL) -> Stored? {
        let cKey = cacheKey(storageKey, in: directory)
        cacheLock.lock()
        let cached = memoryCache[cKey]
        let removed = removedKeys.contains(cKey)
        cacheLock.unlock()
        if let cached { return cached }
        if removed { return nil }
        let url = fileURL(for: storageKey, in: directory)
        guard let data = try? Data(contentsOf: url),
              let stored = try? JSONDecoder().decode(Stored.self, from: data) else { return nil }
        cacheLock.lock()
        if !removedKeys.contains(cKey) {
            memoryCache[cKey] = stored
        }
        cacheLock.unlock()
        return stored
    }

    private static func clearKeyFromFileStore(_ storageKey: String, in directory: URL) {
        let cKey = cacheKey(storageKey, in: directory)
        let url = fileURL(for: storageKey, in: directory)
        cacheLock.lock()
        memoryCache.removeValue(forKey: cKey)
        removedKeys.insert(cKey)
        cacheLock.unlock()
        fileQueue.async {
            try? FileManager.default.removeItem(at: url)
        }
    }

    // MARK: Migration

    private struct LegacyBlock: Decodable {
        enum Content: Decodable {
            case text(String)
            case image(UploadedImage)
        }
        var content: Content
    }

    /// The old editor's text runs (one paragraph per line) and images, as editor nodes.
    private static func legacyHTML(_ blocks: [LegacyBlock]) -> String {
        var nodes: [AnswerNode] = []
        for block in blocks {
            switch block.content {
            case .text(let text):
                for line in text.components(separatedBy: .newlines) {
                    let trimmed = line.trimmingCharacters(in: .whitespaces)
                    if !trimmed.isEmpty { nodes.append(.paragraph([AnswerRun(text: trimmed)])) }
                }
            case .image(let image):
                nodes.append(.image(image))
            }
        }
        return AnswerHTML.serialize(nodes)
    }
}
