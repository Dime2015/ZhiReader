import SwiftUI

/// Reader typography derived from `AppSettings`.
struct ReaderTypography {
    var family: FontManager.Family
    var size: CGFloat
    var lineHeight: Double
    var theme: ReaderTheme

    init(_ settings: AppSettings) {
        family = settings.readerFont
        size = CGFloat(settings.readerFontSize)
        lineHeight = settings.readerLineSpacing
        theme = settings.readerTheme
    }

    func font(_ size: CGFloat, bold: Bool = false) -> Font {
        FontManager.shared.font(family, size: size, weight: bold ? .bold : .regular)
    }

    /// Extra leading so that line height ≈ `size × lineHeight`.
    func leading(for size: CGFloat) -> CGFloat {
        let natural = FontManager.shared.uiFont(family, size: size).lineHeight
        return Swift.max(0, size * lineHeight - natural)
    }

    var codeBackground: Color { theme.isDark ? Color.white.opacity(0.08) : Color.black.opacity(0.045) }

    func attributed(_ runs: [ReaderInline], size: CGFloat, bold: Bool = false, color: Color) -> AttributedString {
        var result = AttributedString()
        for run in runs {
            switch run {
            case .lineBreak:
                result.append(AttributedString("\n"))
            case .equation(let tex):
                var piece = AttributedString(tex)
                piece.font = .system(size: size * 0.88, design: .monospaced)
                piece.foregroundColor = theme.secondary
                piece.backgroundColor = codeBackground
                result.append(piece)
            case .text(let text, let style):
                var piece = AttributedString(text)
                piece.foregroundColor = color
                if style.code {
                    piece.font = .system(size: size * 0.88, design: .monospaced)
                    piece.backgroundColor = codeBackground
                } else {
                    piece.font = font(size, bold: bold || style.bold)
                }
                if style.italic { piece.obliqueness = 0.2 }
                if style.strike { piece.strikethroughStyle = .single }
                if style.highlight { piece.backgroundColor = theme.highlight }
                if let link = style.link {
                    piece.link = link
                    piece.foregroundColor = theme.accent
                }
                result.append(piece)
            }
        }
        return result
    }
}

/// Renders parsed blocks. Equatable on identity (document id + content revision) so toolbar / vote
/// updates don't re-lay-out the article, while a refresh that brings new blocks does.
struct ReaderBodyView: View, Equatable {
    var documentID: String
    var blocks: [ReaderBlock]
    /// Bumped by the owner whenever `blocks` change for the same `documentID` (refresh, paywall unlock).
    var revision: Int = 0
    var layoutItems: [ReaderLayoutItem]? = nil
    var onOpenImage: (ReaderImage) -> Void

    init(
        documentID: String,
        blocks: [ReaderBlock],
        revision: Int = 0,
        layoutItems: [ReaderLayoutItem]? = nil,
        onOpenImage: @escaping (ReaderImage) -> Void
    ) {
        self.documentID = documentID
        self.blocks = blocks
        self.revision = revision
        self.layoutItems = layoutItems
        self.onOpenImage = onOpenImage
    }

    static func == (lhs: ReaderBodyView, rhs: ReaderBodyView) -> Bool {
        lhs.documentID == rhs.documentID && lhs.revision == rhs.revision
    }

    var body: some View {
        ReaderBlockList(blocks: blocks, layoutItems: layoutItems, inset: 18, lazy: true, inQuote: false, onOpenImage: onOpenImage)
    }
}

struct ReaderBlockList: View {
    var blocks: [ReaderBlock]
    var layoutItems: [ReaderLayoutItem]? = nil
    var inset: CGFloat
    var lazy: Bool
    var inQuote: Bool
    var onOpenImage: (ReaderImage) -> Void
    @Environment(AppSettings.self) private var settings
    @Environment(\.readerExport) private var export
    @Environment(\.openURL) private var openURL

    var body: some View {
        let typo = ReaderTypography(settings)
        if lazy {
            // Item ids (the index of an item's first block) are the scroll-target ids the reader uses to
            // remember its reading position.
            LazyVStack(alignment: .leading, spacing: 0) { rows(typo) }
                .scrollTargetLayout()
        } else {
            VStack(alignment: .leading, spacing: 0) { rows(typo) }
        }
    }

    @ViewBuilder
    private func rows(_ typo: ReaderTypography) -> some View {
        // Consecutive text blocks form one selectable run; the long-image export keeps one view per
        // block because `ImageRenderer` cannot snapshot a `UITextView`.
        let items = export == nil
            ? (layoutItems ?? ReaderLayoutItem.items(for: blocks))
            : blocks.enumerated().map { ReaderLayoutItem.block(index: $0.offset, $0.element) }
        ForEach(Array(items.enumerated()), id: \.element.start) { offset, item in
            row(item, typo: typo)
                .padding(.bottom, Self.spacing(
                    after: item.trailingBlock,
                    next: offset + 1 < items.count ? items[offset + 1].leadingBlock : nil,
                    size: typo.size
                ))
        }
    }

    @ViewBuilder
    private func row(_ item: ReaderLayoutItem, typo: ReaderTypography) -> some View {        switch item {
        case .block(_, let block):
            ReaderBlockView(block: block, inset: inset, inQuote: inQuote, onOpenImage: onOpenImage)
        case .run(let run):
            ReaderSelectableRun(run: run, typo: typo, inQuote: inQuote, tracksPosition: lazy, onOpenURL: { openURL($0) })
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                // CSS-like line height: the first and last line get the same half-leading as the rest.
                .padding(.top, run.segments[0].padding(typo, inQuote: inQuote))
                .padding(.bottom, run.segments[run.segments.count - 1].padding(typo, inQuote: inQuote))
                .padding(.horizontal, inset)
        }
    }

    /// Gap below `block`. Text blocks already carry half a leading above and below them (the
    /// line-height setting), so that share is taken off: at the standard line spacing the total
    /// gap equals the original 0.8 × font size.
    static func spacing(after block: ReaderBlock, next: ReaderBlock?, size: CGFloat) -> CGFloat {
        guard let next else { return 0 }
        let base: CGFloat
        switch (block, next) {
        case (.listItem, .listItem): base = size * 0.35
        case (.heading, _): base = size * 0.45
        case (_, .heading): base = size * 1.2
        case (.image(let image), _): base = image.caption == nil ? size * 0.8 : size * 1.0
        default: base = size * 0.8
        }
        let textNeighbours = (block.hasLeading ? 1 : 0) + (next.hasLeading ? 1 : 0)
        return Swift.max(0, base - size * 0.225 * CGFloat(textNeighbours))
    }
}

private extension ReaderBlock {
    /// Blocks that add half a leading above and below themselves.
    var hasLeading: Bool {
        switch self {
        case .paragraph, .heading, .listItem, .quote: true
        default: false
        }
    }
}

struct ReaderBlockView: View {
    var block: ReaderBlock
    var inset: CGFloat
    var inQuote: Bool
    var onOpenImage: (ReaderImage) -> Void
    @Environment(AppSettings.self) private var settings
    @Environment(\.openURL) private var openURL
    @Environment(\.readerExport) private var export

    private func selectableCode(_ text: String, typo: ReaderTypography, size: CGFloat, color: Color, lineSpacing: CGFloat) -> some View {
        ReaderSelectableText(
            spec: ReaderTextSpec(text: text, size: size, color: color, lineSpacing: lineSpacing),
            typo: typo,
            onOpenURL: { openURL($0) }
        )
    }

    /// Text blocks reach this view only in the long-image export (on screen they are grouped into
    /// selectable runs by `ReaderBlockList`); SwiftUI `Text` is what `ImageRenderer` can snapshot.
    private func textBlock(_ runs: [ReaderInline], typo: ReaderTypography, size: CGFloat, bold: Bool = false,
                           color: Color, lineSpacing: CGFloat) -> some View {
        Text(typo.attributed(runs, size: size, bold: bold, color: color))
            .lineSpacing(lineSpacing)
    }

    var body: some View {
        let typo = ReaderTypography(settings)
        let theme = typo.theme
        let size = inQuote ? typo.size - 1 : typo.size
        let color = inQuote ? theme.secondary : theme.text

        switch block {
        case .paragraph(let runs):
            textBlock(runs, typo: typo, size: size, color: color, lineSpacing: typo.leading(for: size))
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                // CSS-like line height: the first and last line get the same half-leading as the rest.
                .padding(.vertical, typo.leading(for: size) / 2)
                .padding(.horizontal, inset)

        case .heading(let level, let runs):
            let headingSize = size + CGFloat([0, 6, 4, 2, 1][Swift.min(level, 4)])
            textBlock(runs, typo: typo, size: headingSize, bold: true, color: inQuote ? color : theme.text,
                      lineSpacing: typo.leading(for: headingSize) * 0.6)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, typo.leading(for: headingSize) * 0.3)
                .padding(.horizontal, inset)
                .accessibilityAddTraits(.isHeader)

        case .quote(let inner):
            HStack(alignment: .top, spacing: 12) {
                Rectangle().fill(theme.hairline).frame(width: 2)
                ReaderBlockList(blocks: inner, inset: 0, lazy: false, inQuote: true, onOpenImage: onOpenImage)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, inset)

        case .listItem(let ordered, let number, let depth, let runs):
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(ordered ? "\(number)." : (depth == 0 ? "•" : "◦"))
                    .font(typo.font(size))
                    .foregroundStyle(theme.secondary)
                    .frame(width: 22, alignment: .trailing)
                textBlock(runs, typo: typo, size: size, color: color, lineSpacing: typo.leading(for: size))
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.vertical, typo.leading(for: size) / 2)
            .padding(.leading, inset + CGFloat(depth) * 18)
            .padding(.trailing, inset)

        case .image(let image):
            ReaderImageBlock(image: image, bleed: image.isLandscape && !inQuote, inset: inset, typo: typo, onTap: { onOpenImage(image) })

        case .code(let code):
            if export != nil {
                // Exported images can't scroll sideways: wrap long lines instead of cutting them off.
                Text(code)
                    .font(.system(size: size * 0.86, design: .monospaced))
                    .foregroundStyle(theme.text)
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(typo.codeBackground, in: RoundedRectangle(cornerRadius: 6))
                    .padding(.horizontal, inset)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    selectableCode(code, typo: typo, size: size * 0.86, color: theme.text, lineSpacing: 3)
                        .fixedSize()
                        .padding(12)
                }
                .background(typo.codeBackground, in: RoundedRectangle(cornerRadius: 6))
                .padding(.horizontal, inset)
            }

        case .rule:
            // Authors' <hr> section breaks: a quiet centred "· · ·" instead of a full-width line,
            // so the answer keeps flowing.
            HStack(spacing: 9) {
                ForEach(0..<3, id: \.self) { _ in
                    Circle().fill(theme.secondary.opacity(0.45)).frame(width: 3.5, height: 3.5)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
            .accessibilityHidden(true)

        case .equation(let tex):
            if export != nil {
                Text(tex)
                    .font(.system(size: size * 0.92, design: .monospaced))
                    .foregroundStyle(theme.text)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(typo.codeBackground, in: RoundedRectangle(cornerRadius: 6))
                    .padding(.horizontal, inset)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    selectableCode(tex, typo: typo, size: size * 0.92, color: theme.text, lineSpacing: 0)
                        .fixedSize()
                        .padding(.horizontal, 12).padding(.vertical, 8)
                        .frame(minWidth: 0)
                }
                .background(typo.codeBackground, in: RoundedRectangle(cornerRadius: 6))
                .padding(.horizontal, inset)
                .accessibilityLabel("公式 \(tex)")
            }

        case .linkCard(let title, let url, let imageURL):
            ReaderLinkCardView(title: title, url: url, initialImageURL: imageURL, theme: theme) {
                openURL(url)
            }
            .padding(.horizontal, inset)

        case .video(let id, let title, let poster):
            ReaderVideoView(videoID: id, title: title, poster: poster, theme: theme)
                .padding(.horizontal, inset)
        }
    }
}

// MARK: - Images

struct ReaderImageBlock: View {
    var image: ReaderImage
    private var bleedHint: Bool
    var inset: CGFloat
    var typo: ReaderTypography
    var onTap: () -> Void
    @State private var loadedRatio: Double?
    @State private var loadedPixelWidth: Double = 0
    @Environment(\.readerExport) private var export

    /// In an exported image the bitmap is already in hand, so layout never waits for a load callback.
    private var exportBitmap: UIImage? { export?.images[image.url] }
    private var exportRatio: Double? {
        guard let bitmap = exportBitmap, bitmap.size.height > 0 else { return nil }
        return bitmap.size.width / bitmap.size.height
    }

    private var ratio: Double { image.aspectRatio ?? loadedRatio ?? exportRatio ?? 4.0 / 3.0 }

    /// Images without data-rawwidth (e.g. daily stories) decide on bleed once the bitmap is known.
    private var bleed: Bool {
        if bleedHint { return true }
        guard let ratio = image.aspectRatio ?? loadedRatio ?? exportRatio else { return false }
        let width = image.width ?? (exportBitmap.map { Double($0.size.width * $0.scale) } ?? loadedPixelWidth)
        return ratio >= 1.2 && width >= 400
    }

    init(image: ReaderImage, bleed: Bool, inset: CGFloat, typo: ReaderTypography, onTap: @escaping () -> Void) {
        self.image = image
        self.bleedHint = bleed
        self.inset = inset
        self.typo = typo
        self.onTap = onTap
    }

    var body: some View {
        VStack(spacing: 6) {
            Color.clear
                .aspectRatio(ratio, contentMode: .fit)
                .overlay {
                    ReaderRemoteImage(url: image.url, placeholder: typo.theme.hairline.opacity(0.45), animatedHint: image.isAnimated) { loaded in
                        if image.aspectRatio == nil, loaded.size.height > 0 {
                            loadedPixelWidth = loaded.size.width * loaded.scale
                            loadedRatio = loaded.size.width / loaded.size.height
                        }
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: bleed ? 0 : 3))
                .frame(maxWidth: bleed ? .infinity : naturalWidth)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, bleed ? 0 : inset)
                .contentShape(Rectangle())
                .onTapGesture(perform: onTap)
                .accessibilityElement()
                .accessibilityLabel(image.caption ?? "图片")
                .accessibilityAddTraits(.isButton)
                .accessibilityAction(.default, onTap)
            if let caption = image.caption {
                Text(caption)
                    .font(.system(size: 11))
                    .foregroundStyle(typo.theme.secondary)
                    .multilineTextAlignment(bleed ? .leading : .center)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: bleed ? .leading : .center)
                    .padding(.horizontal, inset)
            }
        }
    }

    /// Never upscale beyond the picture's natural (2x) point size.
    private var naturalWidth: CGFloat {
        guard let width = image.width, width > 0 else { return .infinity }
        return Swift.max(60, CGFloat(width) / 2)
    }
}
