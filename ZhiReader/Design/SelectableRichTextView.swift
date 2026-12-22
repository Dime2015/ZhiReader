import SwiftUI
import UIKit

/// Non-editable, natively selectable `UITextView` for multi-paragraph rich plain text (pins, question
/// descriptions). Supports tappable links, long-press selection/copy across paragraphs, optional inline
/// Zhihu emojis, and explicit paragraph spacing distinct from intra-paragraph line breaks.
struct SelectableRichTextView: UIViewRepresentable {
    var text: String
    var links: [CommentLink] = []
    var font: UIFont
    var textColor: UIColor = UIColor(Palette.body)
    var accentColor: UIColor = UIColor(Palette.blue)
    var lineSpacing: CGFloat
    var paragraphSpacing: CGFloat
    /// Spacing applied to single `\n` breaks when no `\n\n` paragraph separator exists in `text`.
    var singleBreakParagraphSpacing: CGFloat? = nil
    var lineLimit: Int = 0
    var rendersEmojis: Bool = false
    var onOpenURL: (URL) -> Void = { _ in }

    @Environment(\.colorScheme) private var colorScheme

    struct Spec: Equatable {
        var text: String
        var links: [CommentLink]
        var fontName: String
        var pointSize: CGFloat
        var lineSpacing: CGFloat
        var paragraphSpacing: CGFloat
        var singleBreakParagraphSpacing: CGFloat?
        var lineLimit: Int
        var rendersEmojis: Bool
        var colorScheme: ColorScheme
    }

    private var spec: Spec {
        Spec(
            text: text,
            links: links,
            fontName: font.fontName,
            pointSize: font.pointSize,
            lineSpacing: lineSpacing,
            paragraphSpacing: paragraphSpacing,
            singleBreakParagraphSpacing: singleBreakParagraphSpacing,
            lineLimit: lineLimit,
            rendersEmojis: rendersEmojis,
            colorScheme: colorScheme
        )
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> UITextView {
        let view = UITextView()
        view.isEditable = false
        view.isSelectable = true
        view.isScrollEnabled = false
        view.backgroundColor = .clear
        view.textContainerInset = .zero
        view.textContainer.lineFragmentPadding = 0
        view.adjustsFontForContentSizeCategory = false
        view.dataDetectorTypes = []
        view.delegate = context.coordinator
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        view.setContentHuggingPriority(.defaultLow, for: .horizontal)
        apply(to: view, context: context)
        return view
    }

    func updateUIView(_ view: UITextView, context: Context) {
        apply(to: view, context: context)
    }

    private func apply(to view: UITextView, context: Context) {
        let coordinator = context.coordinator
        coordinator.onOpenURL = onOpenURL

        let spec = spec
        guard coordinator.applied != spec else { return }
        coordinator.applied = spec
        coordinator.generation += 1
        coordinator.cachedHeights.removeAll(keepingCapacity: true)

        view.textContainer.maximumNumberOfLines = spec.lineLimit
        view.textContainer.lineBreakMode = spec.lineLimit > 0 ? .byTruncatingTail : .byWordWrapping
        view.tintColor = accentColor
        view.linkTextAttributes = [.foregroundColor: accentColor, .underlineStyle: 0]

        let built = Self.buildAttributedString(
            text: text,
            links: links,
            font: font,
            textColor: textColor,
            accentColor: accentColor,
            lineSpacing: lineSpacing,
            paragraphSpacing: paragraphSpacing,
            singleBreakParagraphSpacing: singleBreakParagraphSpacing,
            rendersEmojis: rendersEmojis
        )
        let selection = view.selectedRange
        let keepSelection = selection.length > 0 && view.text == built.string
        view.attributedText = built
        if keepSelection { view.selectedRange = selection }
        view.invalidateIntrinsicContentSize()
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UITextView, context: Context) -> CGSize? {
        let coordinator = context.coordinator
        let width = proposal.width.flatMap { $0.isFinite && $0 > 1 ? $0 : nil } ?? 320
        if coordinator.cachedGeneration != coordinator.generation {
            coordinator.cachedGeneration = coordinator.generation
            coordinator.cachedHeights.removeAll(keepingCapacity: true)
        }
        let widthKey = Int((width * 2).rounded())
        if let height = coordinator.cachedHeights[widthKey] {
            return CGSize(width: width, height: height)
        }
        let fitted = uiView.sizeThatFits(CGSize(width: width, height: CGFloat.greatestFiniteMagnitude))
        let height = ceil(fitted.height)
        coordinator.cachedHeights[widthKey] = height
        return CGSize(width: width, height: height)
    }

    final class Coordinator: ReaderTextViewDelegate {
        var applied: Spec?
        var generation = 0
        var cachedGeneration = -1
        var cachedHeights: [Int: CGFloat] = [:]
    }

    // MARK: - Attributed string builder

    static func buildAttributedString(
        text: String,
        links: [CommentLink] = [],
        font: UIFont,
        textColor: UIColor,
        accentColor: UIColor,
        lineSpacing: CGFloat,
        paragraphSpacing: CGFloat,
        singleBreakParagraphSpacing: CGFloat? = nil,
        rendersEmojis: Bool = false
    ) -> NSAttributedString {
        guard !text.isEmpty else { return NSAttributedString() }

        let result = NSMutableAttributedString()
        let hasDoubleNewline = text.contains("\n\n")
        var linkIndex = 0

        if hasDoubleNewline {
            let paragraphs = text.components(separatedBy: "\n\n").filter { !$0.isEmpty }
            for (index, paragraph) in paragraphs.enumerated() {
                let startLocation = result.length
                appendRichText(
                    paragraph,
                    links: links,
                    linkIndex: &linkIndex,
                    to: result,
                    font: font,
                    textColor: textColor,
                    accentColor: accentColor,
                    rendersEmojis: rendersEmojis
                )
                let isLastParagraph = index == paragraphs.count - 1
                if !isLastParagraph {
                    result.append(NSAttributedString(string: "\n", attributes: [.font: font, .foregroundColor: textColor]))
                }
                let range = NSRange(location: startLocation, length: result.length - startLocation)
                applyParagraphStyles(
                    to: result,
                    in: range,
                    lineSpacing: lineSpacing,
                    trailingGap: isLastParagraph ? 0 : paragraphSpacing,
                    innerBreakGap: 0
                )
            }
        } else {
            appendRichText(
                text,
                links: links,
                linkIndex: &linkIndex,
                to: result,
                font: font,
                textColor: textColor,
                accentColor: accentColor,
                rendersEmojis: rendersEmojis
            )
            applyParagraphStyles(
                to: result,
                in: NSRange(location: 0, length: result.length),
                lineSpacing: lineSpacing,
                trailingGap: 0,
                innerBreakGap: singleBreakParagraphSpacing ?? 0
            )
        }

        return result
    }

    private static func appendRichText(
        _ string: String,
        links: [CommentLink],
        linkIndex: inout Int,
        to result: NSMutableAttributedString,
        font: UIFont,
        textColor: UIColor,
        accentColor: UIColor,
        rendersEmojis: Bool
    ) {
        let baseAttrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: textColor]
        var rest = Substring(string)
        while linkIndex < links.count {
            let link = links[linkIndex]
            guard !link.text.isEmpty else {
                linkIndex += 1
                continue
            }
            guard let range = rest.range(of: link.text) else { break }
            appendPlainSegment(String(rest[..<range.lowerBound]), to: result, baseAttrs: baseAttrs, font: font, rendersEmojis: rendersEmojis)
            var linkAttrs = baseAttrs
            linkAttrs[.link] = link.url
            linkAttrs[.foregroundColor] = accentColor
            result.append(NSAttributedString(string: link.text, attributes: linkAttrs))
            rest = rest[range.upperBound...]
            linkIndex += 1
        }
        appendPlainSegment(String(rest), to: result, baseAttrs: baseAttrs, font: font, rendersEmojis: rendersEmojis)
    }

    private static func appendPlainSegment(
        _ segment: String,
        to result: NSMutableAttributedString,
        baseAttrs: [NSAttributedString.Key: Any],
        font: UIFont,
        rendersEmojis: Bool
    ) {
        guard !segment.isEmpty else { return }
        guard rendersEmojis else {
            result.append(NSAttributedString(string: segment, attributes: baseAttrs))
            return
        }
        let emojiSize = font.pointSize + 2
        for part in ZhihuEmoji.segments(segment) {
            switch part {
            case .text(let s):
                result.append(NSAttributedString(string: s, attributes: baseAttrs))
            case .sticker(let code):
                guard let image = ZhihuEmoji.inlineImage(for: code, size: emojiSize) else {
                    result.append(NSAttributedString(string: code, attributes: baseAttrs))
                    continue
                }
                let attachment = NSTextAttachment()
                attachment.image = image
                attachment.bounds = CGRect(x: 0, y: round((font.capHeight - emojiSize) / 2), width: emojiSize, height: emojiSize)
                let attachString = NSMutableAttributedString(attachment: attachment)
                attachString.addAttributes(baseAttrs, range: NSRange(location: 0, length: attachString.length))
                result.append(attachString)
            }
        }
    }

    private static func applyParagraphStyles(
        to text: NSMutableAttributedString,
        in fullRange: NSRange,
        lineSpacing: CGFloat,
        trailingGap: CGFloat,
        innerBreakGap: CGFloat
    ) {
        guard fullRange.length > 0 else { return }
        let nsString = text.string as NSString
        let limit = fullRange.location + fullRange.length
        var start = fullRange.location
        while start < limit {
            let newline = nsString.range(of: "\n", range: NSRange(location: start, length: limit - start))
            let end = newline.location == NSNotFound ? limit : newline.location + 1
            let isLast = end >= limit
            let style = NSMutableParagraphStyle()
            style.lineSpacing = lineSpacing
            style.alignment = .natural
            style.lineBreakMode = .byWordWrapping
            style.paragraphSpacing = isLast ? trailingGap : innerBreakGap
            text.addAttribute(.paragraphStyle, value: style, range: NSRange(location: start, length: end - start))
            start = end
        }
    }
}
