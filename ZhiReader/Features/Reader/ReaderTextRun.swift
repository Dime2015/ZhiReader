import SwiftUI
import UIKit

// MARK: - Model

/// One paragraph-like piece of a text run: a paragraph, heading or list item, possibly inside blockquotes.
struct ReaderRunSegment: Equatable {
    /// Index of the top-level document block it came from (the reading-position anchor).
    var blockIndex: Int
    /// The leaf block (`.paragraph`, `.heading` or `.listItem`).
    var block: ReaderBlock
    /// Ids of the enclosing blockquotes, outermost first.
    var quotePath: [Int]
}

/// Consecutive text blocks that are rendered by one selectable text view, so a selection can cross paragraphs.
struct ReaderTextRun: Equatable {
    var firstIndex: Int
    var segments: [ReaderRunSegment]
}

/// What the block list lays out: a text run or one non-text block (image, code, rule, link card, …).
enum ReaderLayoutItem {
    case run(ReaderTextRun)
    case block(index: Int, ReaderBlock)

    /// First top-level block index; also the item's scroll-target id.
    var start: Int {
        switch self {
        case .run(let run): run.firstIndex
        case .block(let index, _): index
        }
    }

    /// Stand-in block for the gap above this item (see `ReaderBlockList.spacing`).
    var leadingBlock: ReaderBlock {
        switch self {
        case .run(let run): run.segments[0].boundaryBlock(towards: nil)
        case .block(_, let block): block
        }
    }

    /// Stand-in block for the gap below this item.
    var trailingBlock: ReaderBlock {
        switch self {
        case .run(let run): run.segments[run.segments.count - 1].boundaryBlock(towards: nil)
        case .block(_, let block): block
        }
    }

    /// A run ends before it would pass this many characters or top-level blocks, so a long text-only
    /// answer is several text views (laid out lazily, re-laid out piecewise) instead of one huge one.
    /// Runs are split only between top-level blocks: every run keeps a distinct first block index.
    static let runCharacterLimit = 3_000
    static let runBlockLimit = 12

    /// Groups blocks into runs. Non-text blocks, and blockquotes that contain any, end a run; so does
    /// reaching `runCharacterLimit` / `runBlockLimit`.
    static func items(for blocks: [ReaderBlock]) -> [ReaderLayoutItem] {
        var result: [ReaderLayoutItem] = []
        var segments: [ReaderRunSegment] = []
        var firstIndex = 0
        var nextQuoteID = 0
        var runCharacters = 0
        var runBlocks = 0
        func flush() {
            if !segments.isEmpty { result.append(.run(ReaderTextRun(firstIndex: firstIndex, segments: segments))) }
            segments = []
            runCharacters = 0
            runBlocks = 0
        }
        for (index, block) in blocks.enumerated() {
            if let flat = flatten(block, index: index, path: [], nextQuoteID: &nextQuoteID) {
                let characters = flat.reduce(0) { $0 + $1.block.plainText.count }
                if !segments.isEmpty, runBlocks >= runBlockLimit || runCharacters + characters > runCharacterLimit {
                    flush()
                }
                if segments.isEmpty { firstIndex = index }
                segments += flat
                runCharacters += characters
                runBlocks += 1
            } else {
                flush()
                result.append(.block(index: index, block))
            }
        }
        flush()
        return result
    }

    /// The top-level index of the item that contains block `target` (clamped into range).
    static func start(containing target: Int, in items: [ReaderLayoutItem]) -> Int? {
        var found: Int?
        for item in items where item.start <= target { found = item.start }
        return found
    }

    private static func flatten(_ block: ReaderBlock, index: Int, path: [Int], nextQuoteID: inout Int) -> [ReaderRunSegment]? {
        switch block {
        case .paragraph, .heading, .listItem:
            return [ReaderRunSegment(blockIndex: index, block: block, quotePath: path)]
        case .quote(let inner):
            let id = nextQuoteID
            nextQuoteID += 1
            var segments: [ReaderRunSegment] = []
            for child in inner {
                guard let flat = flatten(child, index: index, path: path + [id], nextQuoteID: &nextQuoteID) else { return nil }
                segments += flat
            }
            return segments.isEmpty ? nil : segments
        default:
            return nil
        }
    }
}

extension ReaderRunSegment {
    /// The block this segment stands for when looking at the gap towards `other` (nil: the surrounding
    /// list): a segment that is the edge of a blockquote counts as that blockquote.
    func boundaryBlock(towards other: ReaderRunSegment?) -> ReaderBlock {
        let common = other.map { zip(quotePath, $0.quotePath).prefix { $0 == $1 }.count } ?? 0
        return quotePath.count > common ? .quote([]) : block
    }

    func isHeading() -> Bool {
        if case .heading = block { return true }
        return false
    }

    /// Font size, as the block-by-block renderer chooses it.
    func size(_ typo: ReaderTypography, inQuote: Bool) -> CGFloat {
        let base = (inQuote || !quotePath.isEmpty) ? typo.size - 1 : typo.size
        if case .heading(let level, _) = block {
            return base + CGFloat([0, 6, 4, 2, 1][Swift.max(0, Swift.min(level, 4))])
        }
        return base
    }

    /// Padding above and below the block (half a leading, less for headings).
    func padding(_ typo: ReaderTypography, inQuote: Bool) -> CGFloat {
        let size = size(typo, inQuote: inQuote)
        return typo.leading(for: size) * (isHeading() ? 0.3 : 0.5)
    }

    func lineSpacing(_ typo: ReaderTypography, inQuote: Bool) -> CGFloat {
        let size = size(typo, inQuote: inQuote)
        return typo.leading(for: size) * (isHeading() ? 0.6 : 1)
    }
}

// MARK: - Attributed string

struct ReaderQuoteSpan {
    var level: Int
    var range: NSRange
    var topPadding: CGFloat
    var bottomPadding: CGFloat
}

struct ReaderRunBuild {
    var text: NSAttributedString
    /// Start of every segment in `text`, parallel to `segmentBlocks`.
    var segmentLocations: [Int]
    var segmentBlocks: [Int]
    var quotes: [ReaderQuoteSpan]
}

enum ReaderRunBuilder {
    static let quoteIndent: CGFloat = 14
    static let listIndent: CGFloat = 18
    static let markerColumn: CGFloat = 22
    static let markerGap: CGFloat = 4

    /// Joins the segments with "\n" and reproduces the block-by-block look with paragraph styles:
    /// the gap between two paragraphs is the sum of both half-leadings plus the block gap, exactly as the
    /// SwiftUI padding added up.
    static func build(_ run: ReaderTextRun, typo: ReaderTypography, inQuote: Bool) -> ReaderRunBuild {
        let theme = typo.theme
        let segments = run.segments
        let result = NSMutableAttributedString()
        var locations: [Int] = []
        var blocks: [Int] = []
        var quoteStarts: [Int: (level: Int, start: Int, end: Int, first: Int, last: Int)] = [:]
        var quoteOrder: [Int] = []
        let textColor = UIColor(theme.text)
        let secondaryColor = UIColor(theme.secondary)
        let baseFont = FontManager.shared.uiFont(typo.family, size: typo.size)
        let quoteFont = FontManager.shared.uiFont(typo.family, size: typo.size - 1)

        for (i, segment) in segments.enumerated() {
            let quoted = inQuote || !segment.quotePath.isEmpty
            let size = segment.size(typo, inQuote: inQuote)
            let color = quoted ? theme.secondary : theme.text
            let uiColor = quoted ? secondaryColor : textColor
            let segmentFont = abs(size - typo.size) < 0.01 ? baseFont
                : (abs(size - (typo.size - 1)) < 0.01 ? quoteFont : FontManager.shared.uiFont(typo.family, size: size))
            let quoteOffset = CGFloat(segment.quotePath.count) * quoteIndent
            var firstIndent = quoteOffset
            var headIndent = quoteOffset
            var tabs: [NSTextTab] = []
            let content = NSMutableAttributedString()

            switch segment.block {
            case .paragraph(let runs):
                content.append(typo.nsAttributed(runs, size: size, color: color))
            case .heading(_, let runs):
                content.append(typo.nsAttributed(runs, size: size, bold: true, color: color))
            case .listItem(let ordered, let number, let depth, let runs):
                let base = quoteOffset + CGFloat(depth) * listIndent
                let marker = ordered ? "\(number)." : (depth == 0 ? "•" : "◦")
                let markerAttributes: [NSAttributedString.Key: Any] = [
                    .font: segmentFont,
                    .foregroundColor: secondaryColor,
                ]
                // The marker is right-aligned in a fixed column, the text starts after a small gap.
                let markerWidth = (marker as NSString).size(withAttributes: markerAttributes).width
                firstIndent = base + Swift.max(0, markerColumn - markerWidth)
                headIndent = base + markerColumn + markerGap
                tabs = [NSTextTab(textAlignment: .left, location: headIndent)]
                content.append(NSAttributedString(string: marker + "\t", attributes: markerAttributes))
                content.append(typo.nsAttributed(runs, size: size, color: color))
            default:
                break
            }

            let location = result.length
            locations.append(location)
            blocks.append(segment.blockIndex)
            let end = location + content.length
            for (level, id) in segment.quotePath.enumerated() {
                if var info = quoteStarts[id] {
                    info.end = end
                    info.last = i
                    quoteStarts[id] = info
                } else {
                    quoteStarts[id] = (level, location, end, i, i)
                    quoteOrder.append(id)
                }
            }

            let isLast = i == segments.count - 1
            if !isLast {
                content.append(NSAttributedString(string: "\n", attributes: [
                    .font: segmentFont,
                    .foregroundColor: uiColor,
                ]))
            }
            let gap = isLast ? 0 : self.gap(from: segment, to: segments[i + 1], typo: typo, inQuote: inQuote)
            applyParagraphStyles(
                to: content, lineSpacing: segment.lineSpacing(typo, inQuote: inQuote), gap: gap,
                firstIndent: firstIndent, headIndent: headIndent, tabs: tabs
            )
            result.append(content)
        }

        let quotes = quoteOrder.compactMap { id -> ReaderQuoteSpan? in
            guard let info = quoteStarts[id] else { return nil }
            return ReaderQuoteSpan(
                level: info.level,
                range: NSRange(location: info.start, length: Swift.max(1, info.end - info.start)),
                topPadding: segments[info.first].padding(typo, inQuote: inQuote),
                bottomPadding: segments[info.last].padding(typo, inQuote: inQuote)
            )
        }
        return ReaderRunBuild(text: result, segmentLocations: locations, segmentBlocks: blocks, quotes: quotes)
    }

    /// Distance between the last line of `segment` and the first line of `next`.
    static func gap(from segment: ReaderRunSegment, to next: ReaderRunSegment, typo: ReaderTypography, inQuote: Bool) -> CGFloat {
        let block = ReaderBlockList.spacing(
            after: segment.boundaryBlock(towards: next), next: next.boundaryBlock(towards: segment), size: typo.size
        )
        return segment.padding(typo, inQuote: inQuote) + block + next.padding(typo, inQuote: inQuote)
    }

    /// One style per "\n"-terminated line group, so an inline line break does not open a paragraph gap.
    private static func applyParagraphStyles(
        to text: NSMutableAttributedString, lineSpacing: CGFloat, gap: CGFloat,
        firstIndent: CGFloat, headIndent: CGFloat, tabs: [NSTextTab]
    ) {
        let string = text.string as NSString
        let totalLength = string.length
        guard totalLength > 0 else { return }

        // Fast path for single-line / no-newline paragraphs: one style instance, no loop.
        let firstNewline = string.range(of: "\n")
        if firstNewline.location == NSNotFound || firstNewline.location + 1 == totalLength {
            let style = NSMutableParagraphStyle()
            style.lineSpacing = lineSpacing
            style.alignment = .natural
            style.lineBreakMode = .byWordWrapping
            style.paragraphSpacing = Swift.max(0, gap - lineSpacing)
            style.firstLineHeadIndent = firstIndent
            style.headIndent = headIndent
            style.tabStops = tabs
            text.addAttribute(.paragraphStyle, value: style, range: NSRange(location: 0, length: totalLength))
            return
        }

        var start = 0
        while start < totalLength {
            let newline = start == 0
                ? firstNewline
                : string.range(of: "\n", range: NSRange(location: start, length: totalLength - start))
            let end = newline.location == NSNotFound ? totalLength : newline.location + 1
            let style = NSMutableParagraphStyle()
            style.lineSpacing = lineSpacing
            style.alignment = .natural
            style.lineBreakMode = .byWordWrapping
            // TextKit already adds the line spacing under a paragraph's last line (but not under the text's last).
            style.paragraphSpacing = end >= totalLength ? Swift.max(0, gap - lineSpacing) : 0
            style.firstLineHeadIndent = start == 0 ? firstIndent : headIndent
            style.headIndent = headIndent
            style.tabStops = tabs
            text.addAttribute(.paragraphStyle, value: style, range: NSRange(location: start, length: end - start))
            start = end
        }
    }
}

// MARK: - Text view

/// Non-editable selectable text view for a whole run. Draws the blockquote rules as thin subviews
/// below the text, positioned from the laid-out line rects of each quote's range.
final class ReaderRunTextView: UITextView {
    var runFirstIndex = 0
    var segmentLocations: [Int] = []
    var segmentBlocks: [Int] = []

    private var quotes: [ReaderQuoteSpan] = []
    private var ruleViews: [UIView] = []
    private var ruleColor = UIColor.separator
    private var laidOutWidth: CGFloat = -1

    func setQuotes(_ quotes: [ReaderQuoteSpan], color: UIColor) {
        self.quotes = quotes
        ruleColor = color
        laidOutWidth = -1
        while ruleViews.count > quotes.count { ruleViews.removeLast().removeFromSuperview() }
        while ruleViews.count < quotes.count {
            let rule = UIView()
            rule.isUserInteractionEnabled = false
            insertSubview(rule, at: 0)
            ruleViews.append(rule)
        }
        for rule in ruleViews { rule.backgroundColor = color }
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard !quotes.isEmpty, bounds.width != laidOutWidth else { return }
        laidOutWidth = bounds.width
        for (span, rule) in zip(quotes, ruleViews) {
            guard let range = textRange(span.range) else { continue }
            let rects = selectionRects(for: range).map(\.rect).filter { !$0.isEmpty && $0.height > 0 }
            guard let top = rects.map(\.minY).min(), let bottom = rects.map(\.maxY).max() else {
                rule.isHidden = true
                continue
            }
            rule.isHidden = false
            let y = top - span.topPadding
            rule.frame = CGRect(
                x: CGFloat(span.level) * ReaderRunBuilder.quoteIndent, y: y,
                width: 2, height: bottom + span.bottomPadding - y
            )
        }
    }

    // MARK: Positions

    func textRange(_ range: NSRange) -> UITextRange? {
        guard let start = position(from: beginningOfDocument, offset: range.location),
              let end = position(from: start, offset: range.length) else { return nil }
        return textRange(from: start, to: end)
    }

    var enclosingScrollView: UIScrollView? {
        var view = superview
        while let current = view {
            if let scroll = current as? UIScrollView { return scroll }
            view = current.superview
        }
        return nil
    }

    /// The segment index at `point` (text view coordinates): the first one whose text has not scrolled
    /// past it, i.e. the first partially visible paragraph when `point` is the visible top edge.
    func segmentIndex(atY y: CGFloat) -> Int {
        guard !segmentLocations.isEmpty else { return 0 }
        guard y > 0 else { return 0 }
        let clamped = Swift.min(y, Swift.max(0, bounds.height - 1))
        guard let position = closestPosition(to: CGPoint(x: bounds.midX, y: clamped)) else { return 0 }
        let location = offset(from: beginningOfDocument, to: position)
        var index = 0
        for (i, start) in segmentLocations.enumerated() where start <= location { index = i }
        // Already scrolled past the whole paragraph: the next one is the first visible.
        if index + 1 < segmentLocations.count {
            let end = Swift.max(segmentLocations[index], segmentLocations[index + 1] - 2)
            if let range = textRange(NSRange(location: end, length: 1)),
               let rect = selectionRects(for: range).map(\.rect).first(where: { !$0.isEmpty }),
               rect.maxY <= y {
                index += 1
            }
        }
        return index
    }

    /// The document block at the top edge of the scroll view's visible area, if that edge lies inside this view.
    func blockAtVisibleTop() -> Int? {
        guard let scroll = enclosingScrollView, !segmentBlocks.isEmpty else { return nil }
        let top = scroll.contentOffset.y + scroll.adjustedContentInset.top
        let y = convert(CGPoint(x: 0, y: top + 1), from: scroll).y
        return segmentBlocks[segmentIndex(atY: y)]
    }

    /// Scrolls so that the paragraph of document block `block` starts at the visible top edge.
    func scrollToBlock(_ block: Int) -> Bool {
        guard let scroll = enclosingScrollView,
              let index = segmentBlocks.firstIndex(of: block),
              let range = textRange(NSRange(location: segmentLocations[index], length: 1)),
              let rect = selectionRects(for: range).map(\.rect).first(where: { !$0.isEmpty }) else { return false }
        let inScroll = convert(CGPoint(x: 0, y: rect.minY), to: scroll)
        let minOffset = -scroll.adjustedContentInset.top
        let maxOffset = Swift.max(minOffset, scroll.contentSize.height - scroll.bounds.height + scroll.adjustedContentInset.bottom)
        let target = Swift.min(maxOffset, Swift.max(minOffset, inScroll.y - scroll.adjustedContentInset.top))
        scroll.setContentOffset(CGPoint(x: scroll.contentOffset.x, y: target), animated: false)
        return true
    }
}

/// Lets the reader's position memory look inside the run views of its article.
@MainActor
final class ReaderRunRegistry {
    private let views = NSHashTable<ReaderRunTextView>.weakObjects()

    func register(_ view: ReaderRunTextView) { views.add(view) }

    private func view(runStart: Int) -> ReaderRunTextView? {
        views.allObjects.first { $0.runFirstIndex == runStart && $0.window != nil }
    }

    /// Whether the scroll target starting at block `start` is a text run (as opposed to an image, code block, …).
    func isRun(startingAt start: Int) -> Bool {
        views.allObjects.contains { $0.runFirstIndex == start }
    }

    /// The first visible block when the first visible scroll target is the run starting at `start`;
    /// nil while the run's view is not on screen (e.g. during a transition).
    func firstVisibleBlock(inRunStarting start: Int) -> Int? {
        view(runStart: start)?.blockAtVisibleTop()
    }

    func scroll(toBlock block: Int, inRunStarting start: Int) {
        _ = view(runStart: start)?.scrollToBlock(block)
    }
}

private struct ReaderRunRegistryKey: EnvironmentKey {
    static let defaultValue: ReaderRunRegistry? = nil
}

extension EnvironmentValues {
    var readerRunRegistry: ReaderRunRegistry? {
        get { self[ReaderRunRegistryKey.self] }
        set { self[ReaderRunRegistryKey.self] = newValue }
    }
}

// MARK: - SwiftUI wrapper

/// One selectable `UITextView` for a whole run of text blocks: standard iOS selection handles and
/// edit menu, and a selection that can cross paragraphs.
struct ReaderSelectableRun: UIViewRepresentable {
    var run: ReaderTextRun
    var typo: ReaderTypography
    var inQuote: Bool
    /// Only the article's top-level list registers its runs for reading-position tracking.
    var tracksPosition: Bool
    var onOpenURL: (URL) -> Void
    @Environment(\.readerRunRegistry) private var registry

    struct Spec: Equatable {
        var run: ReaderTextRun
        var family: FontManager.Family
        var fontName: String
        var size: CGFloat
        var lineHeight: Double
        var theme: ReaderTheme
        var inQuote: Bool
    }

    private var spec: Spec {
        Spec(
            run: run, family: typo.family,
            // Changes when a downloaded serif font becomes available.
            fontName: FontManager.shared.uiFont(typo.family, size: typo.size).fontName,
            size: typo.size, lineHeight: typo.lineHeight, theme: typo.theme, inQuote: inQuote
        )
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> ReaderRunTextView {
        let view = ReaderRunTextView()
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

    func updateUIView(_ view: ReaderRunTextView, context: Context) {
        apply(to: view, context: context)
    }

    private func apply(to view: ReaderRunTextView, context: Context) {
        let coordinator = context.coordinator
        coordinator.onOpenURL = onOpenURL
        view.runFirstIndex = run.firstIndex
        if tracksPosition { registry?.register(view) }

        let spec = spec
        guard coordinator.applied != spec else { return }
        coordinator.applied = spec
        coordinator.generation += 1

        let build = ReaderRunBuilder.build(run, typo: typo, inQuote: inQuote)
        let accent = UIColor(typo.theme.accent)
        view.tintColor = accent
        view.linkTextAttributes = [.foregroundColor: accent, .underlineStyle: 0]

        // Re-styling (font size, theme, …) keeps the user's selection when the text itself is unchanged.
        let selection = view.selectedRange
        let keepSelection = selection.length > 0 && view.text == build.text.string
        view.attributedText = build.text
        if keepSelection { view.selectedRange = selection }

        view.segmentLocations = build.segmentLocations
        view.segmentBlocks = build.segmentBlocks
        view.setQuotes(build.quotes, color: UIColor(typo.theme.hairline))
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: ReaderRunTextView, context: Context) -> CGSize? {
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
}
