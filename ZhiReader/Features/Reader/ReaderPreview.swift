import SwiftUI

#if DEBUG
/// Preview-only service serving one canned answer so the reader can be tuned in Xcode.
private final class ReaderPreviewService: PreviewZhihuService {
    override func answer(id: String) async throws -> AnswerDetail {
        AnswerDetail(
            id: id, questionID: "1", questionTitle: "为什么纸质书读起来更容易记住内容？",
            author: Author(id: "1", urlToken: "linchuan", name: "临川"),
            contentHTML: """
            <p>我自己做过一个很粗糙的对比：同一本书，前半本在电子阅读器上看，后半本换成纸质版。<b>过了两个月</b>再回想，后半本的细节明显记得更多。</p>
            <figure><img src="data:image/svg+xml;utf8,<svg/>" data-original="https://picsum.photos/1280/720" data-rawwidth="1280" data-rawheight="720"><figcaption>横图自动通栏显示</figcaption></figure>
            <p>我的理解是，纸质书给了记忆很多<a href="https://www.zhihu.com/question/2">“锚点”</a>。</p>
            <blockquote><p>读得慢一点，并不是效率低，而是在给记忆留出位置。</p></blockquote>
            <figure><img data-original="https://picsum.photos/600/900" data-rawwidth="600" data-rawheight="900"></figure>
            <ul><li>第一点</li><li>第二点</li></ul>
            <pre><code>let answer = 42</code></pre>
            <p>公式 <img eeimg="1" src="//www.zhihu.com/equation?tex=a%5E2" alt="a^2"> 与结论。</p>
            """,
            voteCount: 2300, commentCount: 186,
            createdAt: Date(timeIntervalSinceNow: -86400 * 5), updatedAt: Date(timeIntervalSinceNow: -86400)
        )
    }
}

#Preview("Reader") {
    NavigationStack {
        ReaderView(source: .answer("1"))
    }
    .environment(AppSettings.shared)
    .environment(\.zhihu, ReaderPreviewService())
}
#endif
