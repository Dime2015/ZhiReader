import Foundation

extension LiveZhihuService {
    /// Answers: `{"type":"up"|"down"|"neutral"}`. Articles only know up / cancel (`down` is treated as `neutral`).
    /// Pins reuse the plain up / cancel endpoint.
    func setVote(_ ref: ContentRef, _ value: VoteValue) async throws {
        switch ref.kind {
        case .answer:
            let url = URL(string: "https://www.zhihu.com/api/v4/answers/\(segment(ref.id))/voters")!
            try await http.post(url, json: ["type": value.rawValue])
        case .article:
            let url = URL(string: "https://www.zhihu.com/api/v4/articles/\(segment(ref.id))/voters")!
            try await http.post(url, json: ["voting": value == .up ? 1 : 0])
        case .pin:
            let url = URL(string: "https://www.zhihu.com/api/v4/pins/\(segment(ref.id))/voters/up")!
            if value == .up { try await http.post(url) } else { try await http.delete(url) }
        default:
            throw ZhihuError.decoding("此类内容不能点赞")
        }
    }
}
