import Foundation

/// A topic carried by a feed item (id for matching, name for display).
struct FeedTopic: Codable, Hashable {
    var id: String
    var name: String
}

/// One user-created filtering rule, as added from a card's "…" menu. Undo removes exactly this rule.
enum FilterRule: Hashable {
    case author(token: String)
    case topic(id: String)
    case keyword(String)
}

extension ContentFilter {
    func contains(_ rule: FilterRule) -> Bool {
        switch rule {
        case .author(let token): return blockedUserTokens.contains(token)
        case .topic(let id): return blockedTopicIDs.contains(id)
        case .keyword(let word):
            let word = word.trimmingCharacters(in: .whitespacesAndNewlines)
            return keywords.contains { $0.caseInsensitiveCompare(word) == .orderedSame }
        }
    }

    /// Adds `rule`. Returns false (and changes nothing) when it is empty or already present.
    @discardableResult
    mutating func add(_ rule: FilterRule) -> Bool {
        guard !contains(rule) else { return false }
        switch rule {
        case .author(let token):
            guard !token.isEmpty else { return false }
            blockedUserTokens.append(token)
        case .topic(let id):
            guard !id.isEmpty else { return false }
            blockedTopicIDs.append(id)
        case .keyword(let word):
            let word = word.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !word.isEmpty else { return false }
            keywords.append(word)
        }
        return true
    }

    mutating func remove(_ rule: FilterRule) {
        switch rule {
        case .author(let token): blockedUserTokens.removeAll { $0 == token }
        case .topic(let id):
            blockedTopicIDs.removeAll { $0 == id }
            blockedTopicNames[id] = nil
        case .keyword(let word):
            let word = word.trimmingCharacters(in: .whitespacesAndNewlines)
            keywords.removeAll { $0.caseInsensitiveCompare(word) == .orderedSame }
        }
    }

    // MARK: Canonical helpers (use these instead of editing the arrays directly)

    /// The one way to add a keyword: trims whitespace and newlines, ignores empty input and
    /// case-insensitive duplicates. Returns whether it was added.
    @discardableResult
    mutating func addKeyword(_ word: String) -> Bool {
        add(.keyword(word))
    }

    /// Blocks a topic and remembers its display name when known (fills in the name even if the
    /// topic was already blocked). Returns whether the topic was newly blocked.
    @discardableResult
    mutating func blockTopic(id: String, name: String?) -> Bool {
        let added = add(.topic(id: id))
        if blockedTopicIDs.contains(id) { setTopicName(name, for: id) }
        return added
    }

    /// Records a blocked topic's display name (ignored when empty or nil).
    mutating func setTopicName(_ name: String?, for id: String) {
        guard let name = name?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else { return }
        blockedTopicNames[id] = name
    }

    /// The remembered name of a blocked topic, if any.
    func topicName(for id: String) -> String? {
        blockedTopicNames[id]
    }

    /// What the blocked-topics list shows: the name, or "话题 <id>" for topics blocked before names were kept.
    func topicDisplayName(for id: String) -> String {
        topicName(for: id) ?? "话题 \(id)"
    }
}
