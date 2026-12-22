import SwiftUI
import UIKit

/// Zhihu's comment stickers ("[赞同]", "[捂脸]" …). The artwork and the code → image mapping come from
/// Zhihu++ (`misc/emojis`, `misc/emoji_mapping.json`); the images live in `Assets.xcassets/ZhihuEmoji`.
enum ZhihuEmoji {
    /// In the order the picker shows them.
    static let all: [(code: String, asset: String)] = [
        ("[感谢]", "emoji_1114211823741685761"),
        ("[哇]", "emoji_1114211823741685762"),
        ("[打招呼]", "emoji_1114211823741685763"),
        ("[握手]", "emoji_1114211823741685760"),
        ("[知乎益蜂]", "emoji_1114210829515607060"),
        ("[百分百赞]", "emoji_1114210829515607061"),
        ("[为爱发乎]", "emoji_1114210829515607062"),
        ("[脑爆]", "emoji_1114210829515607063"),
        ("[暗中学习]", "emoji_1114210829515607064"),
        ("[匿了]", "emoji_1114210829515607065"),
        ("[谢邀]", "emoji_1114210829515608064"),
        ("[赞同]", "emoji_1114210858015776768"),
        ("[蹲]", "emoji_1114210858015776769"),
        ("[爱]", "emoji_1114210882334343168"),
        ("[害羞]", "emoji_1114210935216230400"),
        ("[好奇]", "emoji_1114210960411426816"),
        ("[思考]", "emoji_1114210982725201920"),
        ("[酷]", "emoji_1114211010638270464"),
        ("[大笑]", "emoji_1114211037045587968"),
        ("[微笑]", "emoji_1114211070893678592"),
        ("[捂脸]", "emoji_1114211103915278336"),
        ("[捂嘴]", "emoji_1114211128653230080"),
        ("[飙泪笑]", "emoji_1114211186345885696"),
        ("[耶]", "emoji_1114211231329869824"),
        ("[可怜]", "emoji_1114211261969276928"),
        ("[惊喜]", "emoji_1114211280118018048"),
        ("[流泪]", "emoji_1114211302700273664"),
        ("[大哭]", "emoji_1114211322635726848"),
        ("[生气]", "emoji_1114211356022464512"),
        ("[惊讶]", "emoji_1114211381561458688"),
        ("[调皮]", "emoji_1114211405984907264"),
        ("[衰]", "emoji_1114211436292960256"),
        ("[发呆]", "emoji_1114211464109469696"),
        ("[机智]", "emoji_1114211498737704960"),
        ("[嘘]", "emoji_1114211517079498752"),
        ("[尴尬]", "emoji_1114211542618566656"),
        ("[小情绪]", "emoji_1114211564047147008"),
        ("[为难]", "emoji_1114211589208944640"),
        ("[吃瓜]", "emoji_1114211610281054208"),
        ("[语塞]", "emoji_1114211636726140928"),
        ("[看看你]", "emoji_1114211660885327872"),
        ("[撇嘴]", "emoji_1114211683261878272"),
        ("[魔性笑]", "emoji_1114211701112889344"),
        ("[潜水]", "emoji_1114211730712031232"),
        ("[口罩]", "emoji_1114211752270876672"),
        ("[开心]", "emoji_1114211774655778816"),
        ("[滑稽]", "emoji_1114211774655778817"),
        ("[笑哭]", "emoji_1114211774655778818"),
        ("[白眼]", "emoji_1114211774655778819"),
        ("[红心]", "emoji_1114211774655778820"),
        ("[柠檬]", "emoji_1114211774655778821"),
        ("[拜托]", "emoji_1114211794016788480"),
        ("[赞]", "emoji_1114211849712869376"),
        ("[发火]", "emoji_1114211873297432576"),
        ("[不抬杠]", "emoji_1114211893329457152"),
        ("[种草]", "emoji_1114211893329457153"),
    ]

    private static let assetByCode = Dictionary(all.map { ($0.code, $0.asset) }, uniquingKeysWith: { first, _ in first })
    private static var scaled: [String: UIImage] = [:]
    private final class SegmentBox {
        let segments: [Segment]
        init(_ segments: [Segment]) { self.segments = segments }
    }
    private static let segmentCache: NSCache<NSString, SegmentBox> = {
        let cache = NSCache<NSString, SegmentBox>()
        cache.countLimit = 512
        return cache
    }()

    static func isKnown(_ code: String) -> Bool { assetByCode[code] != nil }

    static func image(for code: String) -> UIImage? {
        assetByCode[code].flatMap { UIImage(named: $0) }
    }

    /// The sticker drawn at `size` points, for inline use in `Text` (which can't resize images).
    static func inlineImage(for code: String, size: CGFloat) -> UIImage? {
        let key = "\(code)@\(size)"
        if let cached = scaled[key] { return cached }
        guard let source = image(for: code) else { return nil }
        let format = UIGraphicsImageRendererFormat.default()
        format.preferredRange = .standard
        let image = UIGraphicsImageRenderer(size: CGSize(width: size, height: size), format: format).image { _ in
            source.draw(in: CGRect(x: 0, y: 0, width: size, height: size))
        }
        scaled[key] = image
        return image
    }

    /// Splits text into plain runs and known sticker codes (cached; fast-path when `[` is absent).
    static func segments(_ text: String) -> [Segment] {
        guard !text.isEmpty else { return [] }
        if !text.contains("[") { return [.text(text)] }
        let key = text as NSString
        if let hit = segmentCache.object(forKey: key) { return hit.segments }

        var result: [Segment] = []
        var plain = ""
        var rest = Substring(text)
        while let open = rest.firstIndex(of: "[") {
            plain += rest[..<open]
            guard let close = rest[open...].firstIndex(of: "]") else {
                rest = rest[open...]
                break
            }
            let code = String(rest[open...close])
            if assetByCode[code] != nil {
                if !plain.isEmpty { result.append(.text(plain)); plain = "" }
                result.append(.sticker(code))
                rest = rest[rest.index(after: close)...]
            } else {
                // Unknown span: only this "[" is plain text; a known code may start later inside the span ("[a[赞同]").
                plain += "["
                rest = rest[rest.index(after: open)...]
            }
        }
        plain += rest
        if !plain.isEmpty { result.append(.text(plain)) }
        segmentCache.setObject(SegmentBox(result), forKey: key)
        return result
    }

    enum Segment: Equatable {
        case text(String)
        case sticker(String)
    }

    /// Comment text with stickers drawn inline at roughly the font's size, and `links` (found in
    /// `string` in order) as tappable runs that go through the environment's `openURL`.
    static func text(_ string: String, size: CGFloat, links: [CommentLink] = []) -> Text {
        guard !links.isEmpty else { return plainText(string, size: size) }
        var result = Text(verbatim: "")
        var rest = Substring(string)
        for link in links where !link.text.isEmpty {
            guard let range = rest.range(of: link.text) else { continue }
            result = result + plainText(String(rest[..<range.lowerBound]), size: size)
            var run = AttributedString(link.text)
            run.link = link.url
            run.foregroundColor = Palette.blue
            result = result + Text(run)
            rest = rest[range.upperBound...]
        }
        return result + plainText(String(rest), size: size)
    }

    private static func plainText(_ string: String, size: CGFloat) -> Text {
        segments(string).reduce(Text(verbatim: "")) { partial, segment in
            switch segment {
            case .text(let s):
                return partial + Text(verbatim: s)
            case .sticker(let code):
                guard let image = inlineImage(for: code, size: size) else { return partial + Text(verbatim: code) }
                return partial + Text(Image(uiImage: image)).baselineOffset(-size * 0.18)
            }
        }
    }
}
