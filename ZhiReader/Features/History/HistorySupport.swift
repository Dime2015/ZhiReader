import SwiftUI

// MARK: - Kind badge

/// The coloured rounded-square type marker in front of a history title.
enum HistoryBadge: Hashable {
    case answer, article, pin, question, person, video, daily, other

    init(_ item: HistoryItem) {
        if item.personToken != nil { self = .person; return }
        switch item.ref.kind {
        case .answer: self = .answer
        case .article: self = .article
        case .pin: self = .pin
        case .question: self = .question
        case .video: self = .video
        case .daily: self = .daily
        case .unknown: self = .other
        }
    }

    var label: String {
        switch self {
        case .answer: "回答"
        case .article: "文章"
        case .pin: "想法"
        case .question: "问题"
        case .person: "用户"
        case .video: "视频"
        case .daily: "日报"
        case .other: "内容"
        }
    }

    var symbol: String {
        switch self {
        case .answer: "doc.text"
        case .article: "leaf"
        case .pin: "infinity"
        case .question: "questionmark"
        case .person: "person.fill"
        case .video: "play.fill"
        case .daily: "newspaper"
        case .other: "doc"
        }
    }

    var color: Color {
        switch self {
        case .answer: Palette.blue
        case .article: Palette.badgeArticle
        case .pin: Palette.badgePin
        case .question: Palette.badgeQuestion
        case .person: Palette.badgePerson
        case .video: Palette.badgeVideo
        case .daily: Palette.badgeDaily
        case .other: Palette.badgeOther
        }
    }
}

// MARK: - Cloud matrix

/// The cloud history's `matrix` texts: "686 赞同 · 55 评论" (metrics) or "已读 5%" (progress).
enum HistoryMatrix {
    static func parse(_ texts: [String]) -> (metrics: String?, progress: Double?) {
        var metrics: [String] = []
        var progress: Double?
        for raw in texts {
            let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { continue }
            if text == "已读完" { progress = 1; continue }
            if text.hasPrefix("已读"),
               let digits = text.range(of: "\\d+(\\.\\d+)?", options: .regularExpression),
               let value = Double(text[digits]), text.contains("%") {
                progress = min(1, max(0, value / 100))
                continue
            }
            metrics.append(text)
        }
        return (metrics.isEmpty ? nil : metrics.joined(separator: " · "), progress)
    }
}

// MARK: - Display helpers

extension HistoryItem {
    /// "2,318 赞同 · 186 评论", from the ready-made text or the counts.
    var displayMetrics: String? {
        if let metricsText, !metricsText.isEmpty { return metricsText }
        var parts: [String] = []
        if let voteCount { parts.append("\(Self.grouped(voteCount)) 赞同") }
        if let commentCount { parts.append("\(Self.grouped(commentCount)) 评论") }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    var badge: HistoryBadge { HistoryBadge(self) }

    /// Where tapping the entry goes.
    var route: Route? {
        if let personToken { return .person(urlToken: personToken) }
        return Route.open(ref)
    }

    var shareLink: URL? {
        let id = ref.id
        if let personToken { return URL(string: "https://www.zhihu.com/people/\(personToken)") }
        switch ref.kind {
        case .answer: return URL(string: "https://www.zhihu.com/answer/\(id)")
        case .article: return URL(string: "https://zhuanlan.zhihu.com/p/\(id)")
        case .pin: return URL(string: "https://www.zhihu.com/pin/\(id)")
        case .question: return URL(string: "https://www.zhihu.com/question/\(id)")
        case .video: return URL(string: "https://www.zhihu.com/zvideo/\(id)")
        case .daily: return URL(string: "https://daily.zhihu.com/story/\(id)")
        case .unknown: return nil
        }
    }

    static func grouped(_ n: Int) -> String { CountFormat.string(n) }

    /// Reading progress to show: the cloud's value, or for local items the reader's saved anchor
    /// (index of the first visible block) over the block count recorded when it was opened.
    @MainActor
    func displayProgress(isLocal: Bool) -> Double? {
        if !isLocal { return progress }
        guard let blockCount, blockCount > 0,
              let saved = StateRestoration.shared.anchor(for: "doc.\(ref.kind.rawValue)-\(ref.id)"),
              let index = Int(saved) else { return nil }
        return HistoryProgress.fraction(firstVisibleIndex: index, blockCount: blockCount)
    }
}

// MARK: - Reading progress

/// Pure rules for "已读完" on a locally recorded piece. The reader only knows the index of the first visible
/// block, so (index + 1) / blocks reaches 100% only when the last block is the first one visible, which
/// short pieces never get to (the whole tail fits on one screen).
enum HistoryProgress {
    static let finishedThreshold = 0.95
    /// A piece of at most this many blocks counts as finished once its last 6 blocks are on screen.
    static let shortPieceBlocks = 12

    static func isFinished(progress: Double, blockCount: Int?, firstVisibleIndex: Int?) -> Bool {
        if progress >= finishedThreshold { return true }
        guard let blockCount, let firstVisibleIndex, blockCount > 0, blockCount <= shortPieceBlocks else { return false }
        return firstVisibleIndex >= blockCount - 6
    }

    /// 0...1; exactly 1 when `isFinished`.
    static func fraction(firstVisibleIndex: Int, blockCount: Int) -> Double {
        guard blockCount > 0 else { return 0 }
        let raw = min(1, max(0, Double(firstVisibleIndex + 1) / Double(blockCount)))
        return isFinished(progress: raw, blockCount: blockCount, firstVisibleIndex: firstVisibleIndex) ? 1 : raw
    }
}

// MARK: - Recording

extension LocalHistoryStore {
    func recordPin(_ pin: PinDetail) {
        let text = pin.text.strippingHTML.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
        record(HistoryItem(
            ref: ContentRef(kind: .pin, id: pin.id),
            title: "\(pin.author.name)的想法",
            authorName: pin.author.name,
            readAt: Date(),
            excerpt: text.isEmpty ? nil : String(text.prefix(140)),
            thumbnailURL: pin.imageURLs.first,
            voteCount: pin.likeCount,
            commentCount: pin.commentCount
        ))
    }

    func recordQuestion(_ question: QuestionDetail) {
        let detail = question.detailHTML.strippingHTML.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
        record(HistoryItem(
            ref: ContentRef(kind: .question, id: question.id),
            title: question.title,
            authorName: "",
            readAt: Date(),
            excerpt: detail.isEmpty ? nil : String(detail.prefix(140)),
            metricsText: "\(CountFormat.string(question.answerCount)) 回答 · \(CountFormat.string(question.followerCount)) 关注"
        ))
    }

    /// First paragraphs of a document, flattened for the history card.
    static func excerpt(of blocks: [ReaderBlock], limit: Int = 140) -> String? {
        var text = ""
        for block in blocks {
            switch block {
            case .code, .equation, .linkCard, .image, .rule: continue
            default: break
            }
            let piece = block.plainText.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
                .trimmingCharacters(in: .whitespaces)
            if piece.isEmpty { continue }
            text += (text.isEmpty ? "" : " ") + piece
            if text.count >= limit { break }
        }
        return text.isEmpty ? nil : String(text.prefix(limit))
    }
}
