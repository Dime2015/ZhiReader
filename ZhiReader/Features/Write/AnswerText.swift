import SwiftUI
import UIKit

/// Paragraph kinds of the answer editor.
enum AnswerBlockKind: String, CaseIterable {
    case paragraph, heading, quote, ordered, unordered

    var isList: Bool { self == .ordered || self == .unordered }
}

extension NSAttributedString.Key {
    /// `AnswerBlockKind` raw value of the paragraph (absent: plain paragraph). Uniform over a paragraph.
    static let answerBlock = NSAttributedString.Key("zhi.answer.block")
    /// Inline bold (`<b>`), independent of the font so it survives font changes.
    static let answerBold = NSAttributedString.Key("zhi.answer.bold")
    /// Member id of an @mention (the `.link` holds the profile URL).
    static let answerMention = NSAttributedString.Key("zhi.answer.mention")
    /// Number of an ordered-list item, derived by `AnswerTextStyle.normalize`.
    static let answerListNumber = NSAttributedString.Key("zhi.answer.listNumber")
}

/// Fonts, colours and paragraph styles of the editor, matching the reader's typography (font family,
/// size and line height follow the user's 排版 settings).
struct AnswerTextStyle: Equatable {
    var family: FontManager.Family
    var size: CGFloat
    var lineHeight: CGFloat

    static let quoteIndent: CGFloat = 14
    static let listIndent: CGFloat = 26
    static let markerGap: CGFloat = 4

    // Shared instances, so `normalize` sees unchanged colours as equal.
    static let textColor = UIColor(Palette.body)
    static let quoteColor = UIColor(Palette.secondary)
    static let markerColor = UIColor(Palette.secondary)
    static let linkColor = UIColor(Palette.blueText)

    /// Paragraph styles built for these settings, so `normalize` doesn't allocate one per paragraph on every
    /// keystroke. Not part of equality; checked against the settings (and font availability) before use.
    private let cache = Cache()

    private final class Cache {
        var family: FontManager.Family?
        var size: CGFloat = -1
        var lineHeight: CGFloat = -1
        var familyAvailable = false
        var paragraphStyles: [String: NSParagraphStyle] = [:]
    }

    static func == (lhs: AnswerTextStyle, rhs: AnswerTextStyle) -> Bool {
        lhs.family == rhs.family && lhs.size == rhs.size && lhs.lineHeight == rhs.lineHeight
    }

    init(_ settings: AppSettings) {
        family = settings.readerFont
        size = CGFloat(settings.readerFontSize)
        lineHeight = CGFloat(settings.readerLineSpacing)
    }

    init(family: FontManager.Family = .sans, size: CGFloat = 17, lineHeight: CGFloat = 1.75) {
        self.family = family
        self.size = size
        self.lineHeight = lineHeight
    }

    func fontSize(_ block: AnswerBlockKind) -> CGFloat {
        switch block {
        case .heading: size + 4
        case .quote: size - 1
        default: size
        }
    }

    func font(_ block: AnswerBlockKind, bold: Bool) -> UIFont {
        FontManager.shared.uiFont(family, size: fontSize(block), bold: bold || block == .heading)
    }

    func color(_ block: AnswerBlockKind) -> UIColor { block == .quote ? Self.quoteColor : Self.textColor }

    private func leading(_ block: AnswerBlockKind) -> CGFloat {
        let size = fontSize(block)
        return max(0, size * lineHeight - font(block, bold: false).lineHeight)
    }

    func paragraphStyle(_ block: AnswerBlockKind, attachment: Bool = false) -> NSParagraphStyle {
        let available = FontManager.shared.available.contains(family)
        if cache.family != family || cache.size != size || cache.lineHeight != lineHeight || cache.familyAvailable != available {
            cache.family = family
            cache.size = size
            cache.lineHeight = lineHeight
            cache.familyAvailable = available
            cache.paragraphStyles = [:]
        }
        let key = attachment ? "attachment" : block.rawValue
        if let cached = cache.paragraphStyles[key] { return cached }
        let style = makeParagraphStyle(block, attachment: attachment)
        cache.paragraphStyles[key] = style
        return style
    }

    private func makeParagraphStyle(_ block: AnswerBlockKind, attachment: Bool) -> NSParagraphStyle {
        let style = NSMutableParagraphStyle()
        if attachment {
            style.paragraphSpacing = size * 0.6
            style.paragraphSpacingBefore = size * 0.2
            return style
        }
        switch block {
        case .heading:
            style.lineSpacing = leading(block) * 0.6
            style.paragraphSpacingBefore = size * 0.5
            style.paragraphSpacing = size * 0.35
        case .quote:
            style.lineSpacing = leading(block)
            style.firstLineHeadIndent = Self.quoteIndent
            style.headIndent = Self.quoteIndent
            style.paragraphSpacing = size * 0.35
        case .ordered, .unordered:
            style.lineSpacing = leading(block)
            style.firstLineHeadIndent = Self.listIndent
            style.headIndent = Self.listIndent
            style.paragraphSpacing = size * 0.25
        case .paragraph:
            style.lineSpacing = leading(block)
            style.paragraphSpacing = size * 0.55
        }
        return style
    }

    /// Typing attributes for a new character in a `block` paragraph.
    func attributes(_ block: AnswerBlockKind, bold: Bool) -> [NSAttributedString.Key: Any] {
        var attributes: [NSAttributedString.Key: Any] = [
            .font: font(block, bold: bold),
            .foregroundColor: color(block),
            .paragraphStyle: paragraphStyle(block),
        ]
        if block != .paragraph { attributes[.answerBlock] = block.rawValue }
        if bold { attributes[.answerBold] = true }
        return attributes
    }

    // MARK: Normalising

    /// Makes every paragraph uniform (its kind is that of its first character), recomputes fonts, colours,
    /// paragraph styles and list numbers from the semantic attributes, and keeps attachments in paragraphs of
    /// their own kind. Only attributes that differ are written, so it is cheap to run after every edit.
    func normalize(_ text: NSMutableAttributedString) {
        let string = text.string as NSString
        guard string.length > 0 else { return }
        var previous: (block: AnswerBlockKind, number: Int)?
        var location = 0
        repeat {
            let range = string.paragraphRange(for: NSRange(location: location, length: 0))
            let hasAttachment = Self.containsAttachment(text, in: range)
            var block: AnswerBlockKind = hasAttachment ? .paragraph : Self.block(of: text, at: range.location)
            if range.length == 0 { block = .paragraph }
            let number = block == .ordered ? (previous?.block == .ordered ? previous!.number + 1 : 1) : 0
            normalizeParagraph(range, block: block, number: number, hasAttachment: hasAttachment, in: text)
            previous = (block, number)
            location = NSMaxRange(range)
        } while location < string.length
    }

    /// Normalizes a single paragraph around `location`; falls back to full `normalize` for ordered lists.
    func normalizeParagraph(in text: NSMutableAttributedString, at location: Int) {
        let string = text.string as NSString
        guard string.length > 0 else { return }
        let safeLocation = min(max(0, location), string.length)
        let range = string.paragraphRange(for: NSRange(location: safeLocation, length: 0))
        let hasAttachment = Self.containsAttachment(text, in: range)
        let block: AnswerBlockKind = hasAttachment || range.length == 0 ? .paragraph : Self.block(of: text, at: range.location)
        if block == .ordered {
            normalize(text)
            return
        }
        normalizeParagraph(range, block: block, number: 0, hasAttachment: hasAttachment, in: text)
    }

    private func normalizeParagraph(_ range: NSRange, block: AnswerBlockKind, number: Int, hasAttachment: Bool,
                                    in text: NSMutableAttributedString) {
        guard range.length > 0 else { return }
        set(.answerBlock, block == .paragraph ? nil : block.rawValue as NSString, in: text, range)
        set(.answerListNumber, block == .ordered ? number as NSNumber : nil, in: text, range)
        set(.paragraphStyle, paragraphStyle(block, attachment: hasAttachment), in: text, range)
        set(.foregroundColor, color(block), in: text, range)
        var fonts: [(NSRange, UIFont)] = []
        text.enumerateAttribute(.answerBold, in: range) { value, run, _ in
            fonts.append((run, font(block, bold: (value as? Bool) == true)))
        }
        for (run, font) in fonts { set(.font, font, in: text, run) }
    }

    private func set(_ key: NSAttributedString.Key, _ value: NSObject?, in text: NSMutableAttributedString, _ range: NSRange) {
        guard range.length > 0 else { return }
        var differs = false
        text.enumerateAttribute(key, in: range) { existing, _, stop in
            if (existing as? NSObject) != value { differs = true; stop.pointee = true }
        }
        guard differs else { return }
        if let value { text.addAttribute(key, value: value, range: range) } else { text.removeAttribute(key, range: range) }
    }

    static func block(of text: NSAttributedString, at location: Int) -> AnswerBlockKind {
        guard location < text.length else { return .paragraph }
        return (text.attribute(.answerBlock, at: location, effectiveRange: nil) as? String).flatMap(AnswerBlockKind.init) ?? .paragraph
    }

    static func containsAttachment(_ text: NSAttributedString, in range: NSRange) -> Bool {
        var found = false
        text.enumerateAttribute(.attachment, in: range) { value, _, stop in
            if value != nil { found = true; stop.pointee = true }
        }
        return found
    }
}

// MARK: - Nodes ⇄ attributed text

enum AnswerAttributedText {
    static let attachmentCharacter = "\u{FFFC}"

    static func make(_ nodes: [AnswerNode], style: AnswerTextStyle) -> NSMutableAttributedString {
        let text = NSMutableAttributedString()
        for (index, node) in nodes.enumerated() {
            if index > 0 { text.append(NSAttributedString(string: "\n", attributes: style.attributes(block(of: nodes[index - 1]), bold: false))) }
            switch node {
            case .paragraph(let runs), .heading(let runs), .quote(let runs), .listItem(_, let runs):
                let kind = block(of: node)
                for run in runs {
                    var attributes = style.attributes(kind, bold: run.bold)
                    if let link = run.link, let url = URL(string: link) { attributes[.link] = url }
                    if let mention = run.mentionID { attributes[.answerMention] = mention }
                    text.append(NSAttributedString(string: run.text, attributes: attributes))
                }
            case .rule:
                text.append(attachment(AnswerRuleAttachment(), style: style))
            case .image(let image):
                text.append(attachment(AnswerImageAttachment(uploaded: image), style: style))
            }
        }
        // An attachment always ends its paragraph, so writing can continue below it.
        if case .rule? = nodes.last { text.append(NSAttributedString(string: "\n", attributes: style.attributes(.paragraph, bold: false))) }
        if case .image? = nodes.last { text.append(NSAttributedString(string: "\n", attributes: style.attributes(.paragraph, bold: false))) }
        style.normalize(text)
        return text
    }

    static func attachment(_ attachment: NSTextAttachment, style: AnswerTextStyle) -> NSAttributedString {
        let text = NSMutableAttributedString(attachment: attachment)
        text.addAttributes(style.attributes(.paragraph, bold: false), range: NSRange(location: 0, length: text.length))
        return text
    }

    private static func block(of node: AnswerNode) -> AnswerBlockKind {
        switch node {
        case .heading: .heading
        case .quote: .quote
        case .listItem(let ordered, _): ordered ? .ordered : .unordered
        default: .paragraph
        }
    }

    /// The editor's text as nodes. Images still uploading are left out; so are empty paragraphs.
    static func nodes(_ text: NSAttributedString) -> [AnswerNode] {
        var nodes: [AnswerNode] = []
        let string = text.string as NSString
        string.enumerateSubstrings(in: NSRange(location: 0, length: string.length), options: [.byParagraphs, .substringNotRequired]) { _, range, _, _ in
            let kind = AnswerTextStyle.block(of: text, at: range.location)
            var runs: [AnswerRun] = []
            func flushRuns() {
                guard AnswerHTML.hasText(runs) else { runs = []; return }
                let merged = AnswerHTML.merged(runs)
                switch kind {
                case .paragraph: nodes.append(.paragraph(merged))
                case .heading: nodes.append(.heading(merged))
                case .quote: nodes.append(.quote(merged))
                case .ordered: nodes.append(.listItem(ordered: true, merged))
                case .unordered: nodes.append(.listItem(ordered: false, merged))
                }
                runs = []
            }
            text.enumerateAttributes(in: range) { attributes, run, _ in
                if let attachment = attributes[.attachment] {
                    flushRuns()
                    if attachment is AnswerRuleAttachment { nodes.append(.rule) }
                    if let image = attachment as? AnswerImageAttachment, let uploaded = image.uploaded { nodes.append(.image(uploaded)) }
                    return
                }
                let piece = string.substring(with: run).replacingOccurrences(of: attachmentCharacter, with: "")
                let link = (attributes[.link] as? URL)?.absoluteString ?? attributes[.link] as? String
                runs.append(AnswerRun(
                    text: piece,
                    bold: kind != .heading && (attributes[.answerBold] as? Bool) == true,
                    link: link,
                    mentionID: link == nil ? nil : attributes[.answerMention] as? String
                ))
            }
            flushRuns()
        }
        return nodes
    }

    static func html(_ text: NSAttributedString) -> String { AnswerHTML.serialize(nodes(text)) }

    /// Pictures still uploading (not failed ones).
    static func uploadingImages(_ text: NSAttributedString) -> [AnswerImageAttachment] {
        images(text).filter(\.isUploading)
    }

    /// Pictures whose upload failed.
    static func failedImages(_ text: NSAttributedString) -> [AnswerImageAttachment] {
        images(text).filter(\.isFailed)
    }

    static func images(_ text: NSAttributedString) -> [AnswerImageAttachment] {
        var found: [AnswerImageAttachment] = []
        text.enumerateAttribute(.attachment, in: NSRange(location: 0, length: text.length)) { value, _, _ in
            if let image = value as? AnswerImageAttachment { found.append(image) }
        }
        return found
    }

    /// 字数: non-whitespace characters, attachments excluded.
    static func characterCount(_ text: NSAttributedString) -> Int {
        AnswerHTML.characterCount(text.string)
    }

    /// Same as `AnswerHTML.isEmpty(nodes(text))` without building the nodes: no text and no uploaded picture.
    static func isDraftEmpty(_ text: NSAttributedString) -> Bool {
        characterCount(text) == 0 && !images(text).contains { $0.uploaded != nil }
    }
}

// MARK: - Attachments

/// A picture in the answer: drawn full width (aspect fit, rounded), dimmed while it uploads (the editor puts a
/// spinner over it). Drawn as the attachment's image: UIKit ignores view providers once an attachment supplies
/// its own image, and the image path is what renders reliably.
final class AnswerImageAttachment: NSTextAttachment {
    private(set) var uploaded: UploadedImage?
    /// Local bitmap (the picked photo, or the downloaded remote image).
    var preview: UIImage? { didSet { changed() } }
    /// JPEG to upload (kept for retries; released once uploaded).
    private(set) var jpeg: Data?
    let pixelSize: CGSize
    /// The upload failed (drawn with a 「上传失败」 badge until it is retried or removed).
    private(set) var isFailed = false
    private var isLoading = false
    private var rendered: (key: RenderKey, image: UIImage)?

    private struct RenderKey: Equatable {
        var size: CGSize
        var uploading: Bool
        var failed: Bool
        var hasPreview: Bool
        var style: UIUserInterfaceStyle
    }
    /// Posted when the picture's look changes (preview loaded, upload finished), so the editor redraws it.
    static let didChange = Notification.Name("AnswerImageAttachment.didChange")

    init(uploaded: UploadedImage) {
        self.uploaded = uploaded
        jpeg = nil
        pixelSize = CGSize(width: max(1, uploaded.rawWidth), height: max(1, uploaded.rawHeight))
        super.init(data: nil, ofType: nil)
    }

    init(uploading preview: UIImage, jpeg: Data, width: Int, height: Int) {
        self.preview = preview
        self.jpeg = jpeg
        pixelSize = CGSize(width: max(1, width), height: max(1, height))
        super.init(data: nil, ofType: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    var isUploading: Bool { uploaded == nil && !isFailed }

    func finishUpload(_ image: UploadedImage) {
        uploaded = image
        isFailed = false
        jpeg = nil
        changed()
    }

    func markFailed() {
        guard uploaded == nil, !isFailed else { return }
        isFailed = true
        changed()
    }

    /// Back to uploading, before the upload is tried again.
    func retry() {
        guard isFailed else { return }
        isFailed = false
        changed()
    }

    private func changed() {
        rendered = nil
        NotificationCenter.default.post(name: Self.didChange, object: self)
    }

    /// A picture from a reopened draft has only its URL: fetch it once via `ReaderImageLoader`.
    func loadPreviewIfNeeded() {
        guard preview == nil, !isLoading, let source = uploaded?.url, let url = URL(string: source) else { return }
        if let hit = ReaderImageLoader.cached(url, maxPixel: EditorImage.previewPixelSize, allowAnimated: false, preserveTallAspect: false) {
            preview = hit.stillFrame
            return
        }
        isLoading = true
        Task { @MainActor [weak self] in
            let loaded = await ReaderImageLoader.load(
                url,
                maxPixel: EditorImage.previewPixelSize,
                allowAnimated: false,
                preserveTallAspect: false
            )
            guard let self else { return }
            self.isLoading = false
            if let loaded { self.preview = loaded.stillFrame }
        }
    }

    /// Full container width; tall pictures are capped and fitted inside that box.
    func displaySize(width: CGFloat) -> CGSize {
        let width = max(40, width)
        return CGSize(width: width, height: min(width * pixelSize.height / pixelSize.width, width * 1.25, 560).rounded())
    }

    override func attachmentBounds(for attributes: [NSAttributedString.Key: Any], location: any NSTextLocation,
                                   textContainer: NSTextContainer?, proposedLineFragment: CGRect, position: CGPoint) -> CGRect {
        CGRect(origin: .zero, size: displaySize(width: Self.availableWidth(textContainer, proposedLineFragment)))
    }

    override func attachmentBounds(for textContainer: NSTextContainer?, proposedLineFragment lineFrag: CGRect,
                                   glyphPosition position: CGPoint, characterIndex charIndex: Int) -> CGRect {
        CGRect(origin: .zero, size: displaySize(width: Self.availableWidth(textContainer, lineFrag)))
    }

    override func image(for bounds: CGRect, attributes: [NSAttributedString.Key: Any], location: any NSTextLocation,
                        textContainer: NSTextContainer?) -> UIImage? {
        render(size: bounds.size)
    }

    override func image(forBounds imageBounds: CGRect, textContainer: NSTextContainer?, characterIndex charIndex: Int) -> UIImage? {
        render(size: imageBounds.size)
    }

    private func render(size: CGSize) -> UIImage? {
        guard size.width > 0, size.height > 0 else { return nil }
        loadPreviewIfNeeded()
        let traits = UITraitCollection.current
        let key = RenderKey(size: size, uploading: isUploading, failed: isFailed, hasPreview: preview != nil,
                            style: traits.userInterfaceStyle)
        if let rendered, rendered.key == key { return rendered.image }
        let failed = isFailed
        let image = UIGraphicsImageRenderer(size: size).image { context in
            let rect = CGRect(origin: .zero, size: size)
            UIBezierPath(roundedRect: rect, cornerRadius: 8).addClip()
            UIColor(Palette.chip).resolvedColor(with: traits).setFill()
            context.fill(rect, blendMode: .normal)
            if let preview {
                let scale = min(size.width / preview.size.width, size.height / preview.size.height)
                let fitted = CGSize(width: preview.size.width * scale, height: preview.size.height * scale)
                preview.draw(in: CGRect(x: (size.width - fitted.width) / 2, y: (size.height - fitted.height) / 2,
                                        width: fitted.width, height: fitted.height))
            }
            if isUploading || failed {
                UIColor.black.withAlphaComponent(0.35).setFill()
                context.fill(rect, blendMode: .normal)
            }
            if failed { Self.drawFailedBadge(in: rect) }
        }
        rendered = (key, image)
        return image
    }

    /// 「上传失败」 in a capsule at the centre of the picture.
    private static func drawFailedBadge(in rect: CGRect) {
        let text = NSAttributedString(string: "上传失败", attributes: [
            .font: UIFont.systemFont(ofSize: 14, weight: .semibold),
            .foregroundColor: UIColor.white,
        ])
        let textSize = text.size()
        let badge = CGRect(x: rect.midX - textSize.width / 2 - 12, y: rect.midY - textSize.height / 2 - 6,
                           width: textSize.width + 24, height: textSize.height + 12)
        UIColor.black.withAlphaComponent(0.55).setFill()
        UIBezierPath(roundedRect: badge, cornerRadius: badge.height / 2).fill()
        text.draw(at: CGPoint(x: badge.minX + 12, y: badge.minY + 6))
    }

    static func availableWidth(_ container: NSTextContainer?, _ fragment: CGRect) -> CGFloat {
        guard let container, container.size.width > 0, container.size.width < 10_000 else { return fragment.width }
        return container.size.width - container.lineFragmentPadding * 2
    }
}

/// `<hr>`: the reader's quiet centred "· · ·".
final class AnswerRuleAttachment: NSTextAttachment {
    init() { super.init(data: nil, ofType: nil) }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func attachmentBounds(for attributes: [NSAttributedString.Key: Any], location: any NSTextLocation,
                                   textContainer: NSTextContainer?, proposedLineFragment: CGRect, position: CGPoint) -> CGRect {
        CGRect(x: 0, y: 0, width: AnswerImageAttachment.availableWidth(textContainer, proposedLineFragment), height: 22)
    }

    override func attachmentBounds(for textContainer: NSTextContainer?, proposedLineFragment lineFrag: CGRect,
                                   glyphPosition position: CGPoint, characterIndex charIndex: Int) -> CGRect {
        CGRect(x: 0, y: 0, width: AnswerImageAttachment.availableWidth(textContainer, lineFrag), height: 22)
    }

    override func image(for bounds: CGRect, attributes: [NSAttributedString.Key: Any], location: any NSTextLocation,
                        textContainer: NSTextContainer?) -> UIImage? {
        Self.dots(size: bounds.size)
    }

    override func image(forBounds imageBounds: CGRect, textContainer: NSTextContainer?, characterIndex charIndex: Int) -> UIImage? {
        Self.dots(size: imageBounds.size)
    }

    static func dots(size: CGSize) -> UIImage? {
        guard size.width > 0, size.height > 0 else { return nil }
        let color = UIColor(Palette.secondary).resolvedColor(with: .current).withAlphaComponent(0.45)
        return UIGraphicsImageRenderer(size: size).image { _ in
            color.setFill()
            for index in -1...1 {
                UIBezierPath(ovalIn: CGRect(x: size.width / 2 - 1.75 + CGFloat(index) * 12.5, y: size.height / 2 - 1.75,
                                            width: 3.5, height: 3.5)).fill()
            }
        }
    }
}
