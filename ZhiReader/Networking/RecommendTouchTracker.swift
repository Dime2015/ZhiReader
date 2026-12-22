import Foundation

/// Remembers which recommend-feed items were shown but not yet reported via `/lastread/touch`.
actor RecommendTouchTracker {
    private static let maxBatch = 40
    private static let maxAttempts = 2

    private var shown: [ContentRef] = []
    private var shownSet: Set<ContentRef> = []
    private var reported: Set<ContentRef> = []
    private var attempts: [ContentRef: Int] = [:]

    func reset() {
        shown = []
        shownSet = []
        reported = []
        attempts = [:]
    }

    func add(_ refs: [ContentRef]) {
        for ref in refs where [.answer, .article, .pin].contains(ref.kind) && shownSet.insert(ref).inserted {
            shown.append(ref)
        }
    }

    /// Items restored from a previous run: remembered as shown (for dedupe) but already reported.
    func seed(_ refs: [ContentRef]) {
        add(refs)
        reported.formUnion(refs)
    }

    func pending() -> [ContentRef] {
        let items = shown.filter { !reported.contains($0) && (attempts[$0] ?? 0) < Self.maxAttempts }
        return items.count > Self.maxBatch ? Array(items.suffix(Self.maxBatch)) : items
    }

    func markReported(_ refs: [ContentRef]) {
        reported.formUnion(refs)
        for ref in refs { attempts[ref] = nil }
    }

    func markFailed(_ refs: [ContentRef]) {
        for ref in refs {
            let count = (attempts[ref] ?? 0) + 1
            attempts[ref] = count
            if count >= Self.maxAttempts { reported.insert(ref) }
        }
    }
}
