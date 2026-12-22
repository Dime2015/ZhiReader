import SwiftUI
import UIKit

/// Everything that decides how one code / equation block looks. Equatable so `updateUIView` can skip
/// re-assigning the attributed text (which would drop the user's selection) when nothing changed.
struct ReaderTextSpec: Equatable {
    var text: String
    var size: CGFloat
    var color: Color
    var lineSpacing: CGFloat
}

/// A non-editable, selectable `UITextView` for one code or equation block, laid out on one unbroken
/// line per source line (the block scrolls sideways). Article text uses `ReaderSelectableRun` instead.
struct ReaderSelectableText: UIViewRepresentable {
    var spec: ReaderTextSpec
    var typo: ReaderTypography
    var onOpenURL: (URL) -> Void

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
        context.coordinator.onOpenURL = onOpenURL
        guard context.coordinator.applied != spec else { return }
        context.coordinator.applied = spec

        view.tintColor = UIColor(typo.theme.accent)
        view.textContainer.lineBreakMode = .byClipping
        view.textContainer.widthTracksTextView = true

        let style = NSMutableParagraphStyle()
        style.lineSpacing = spec.lineSpacing
        style.alignment = .natural
        style.lineBreakMode = .byClipping
        view.attributedText = NSAttributedString(string: spec.text, attributes: [
            .font: UIFont.monospacedSystemFont(ofSize: spec.size, weight: .regular),
            .foregroundColor: UIColor(spec.color),
            .paragraphStyle: style,
        ])
    }

    /// The unwrapped size depends only on the text and its look (not on the proposal), so it is measured
    /// once per spec instead of on every layout pass.
    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UITextView, context: Context) -> CGSize? {
        let coordinator = context.coordinator
        if let cached = coordinator.cachedSize, cached.spec == spec { return cached.size }
        let fitted = uiView.sizeThatFits(CGSize(width: 100_000, height: CGFloat.greatestFiniteMagnitude))
        let size = CGSize(width: ceil(fitted.width), height: ceil(fitted.height))
        // Only cache a measurement of the text this spec describes.
        if coordinator.applied == spec { coordinator.cachedSize = (spec, size) }
        return size
    }

    final class Coordinator: ReaderTextViewDelegate {
        var applied: ReaderTextSpec?
        var cachedSize: (spec: ReaderTextSpec, size: CGSize)?
    }
}

/// Shared delegate of the reader's selectable text views.
class ReaderTextViewDelegate: NSObject, UITextViewDelegate {
    var onOpenURL: (URL) -> Void = { _ in }

    /// Taps on links go through the reader's own link handling (in-app routes / Safari sheet).
    func textView(_ textView: UITextView, primaryActionFor textItem: UITextItem, defaultAction: UIAction) -> UIAction? {
        guard case .link(let url) = textItem.content else { return defaultAction }
        return UIAction { [weak self] _ in self?.onOpenURL(url) }
    }

    /// The long-press menu on a link: its default "Open" / "Open in Safari" items would bypass the
    /// reader's routing (and open any scheme), so the menu offers opening through `onOpenURL` and copying.
    func textView(_ textView: UITextView, menuConfigurationFor textItem: UITextItem, defaultMenu: UIMenu) -> UITextItem.MenuConfiguration? {
        guard case .link(let url) = textItem.content else { return UITextItem.MenuConfiguration(menu: defaultMenu) }
        var actions: [UIMenuElement] = []
        if LinkOpener.isWebURL(url) {
            actions.append(UIAction(title: "打开链接", image: UIImage(systemName: "arrow.up.right.square")) { [weak self] _ in
                self?.onOpenURL(url)
            })
        }
        actions.append(UIAction(title: "复制链接", image: UIImage(systemName: "doc.on.doc")) { _ in
            Task { @MainActor in LinkCopy.copy(url) }
        })
        return UITextItem.MenuConfiguration(menu: UIMenu(title: url.absoluteString, children: actions))
    }

    func textViewDidChangeSelection(_ textView: UITextView) {
        SwipeBackController.noteSelection(in: textView)
        ReaderSelectionDismisser.shared.selectionChanged(in: textView)
    }
}

extension ReaderTypography {
    /// UIKit twin of `attributed(_:size:bold:color:)`: same runs, fonts, colours and run styles.
    func nsAttributed(_ runs: [ReaderInline], size: CGFloat, bold: Bool = false, color: Color) -> NSMutableAttributedString {
        let result = NSMutableAttributedString()
        let code = UIColor(codeBackground)
        let regularFont = FontManager.shared.uiFont(family, size: size, bold: bold)
        let boldFont = bold ? regularFont : FontManager.shared.uiFont(family, size: size, bold: true)
        let monoFont = UIFont.monospacedSystemFont(ofSize: size * 0.88, weight: .regular)
        let baseColor = UIColor(color)
        let secondaryColor = UIColor(theme.secondary)
        let accentColor = UIColor(theme.accent)
        let highlightColor = UIColor(theme.highlight)

        for run in runs {
            switch run {
            case .lineBreak:
                result.append(NSAttributedString(string: "\n", attributes: [.font: regularFont]))
            case .equation(let tex):
                result.append(NSAttributedString(string: tex, attributes: [
                    .font: monoFont,
                    .foregroundColor: secondaryColor,
                    .backgroundColor: code,
                ]))
            case .text(let text, let style):
                var attributes: [NSAttributedString.Key: Any] = [.foregroundColor: baseColor]
                if style.code {
                    attributes[.font] = monoFont
                    attributes[.backgroundColor] = code
                } else {
                    attributes[.font] = (bold || style.bold) ? boldFont : regularFont
                }
                if style.italic { attributes[.obliqueness] = 0.2 }
                if style.strike { attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
                if style.highlight { attributes[.backgroundColor] = highlightColor }
                if let link = style.link {
                    attributes[.link] = link
                    attributes[.foregroundColor] = accentColor
                }
                result.append(NSAttributedString(string: text, attributes: attributes))
            }
        }
        return result
    }
}


/// A selection in one text view is not cleared by tapping elsewhere (only the selected view itself reacts
/// to taps), so a window-level tap recogniser — non-cancelling, so links, images and buttons keep
/// working — drops it, like tapping away does in other iOS text.
@MainActor
final class ReaderSelectionDismisser: NSObject, UIGestureRecognizerDelegate {
    static let shared = ReaderSelectionDismisser()

    private weak var textView: UITextView?
    private weak var window: UIWindow?
    private lazy var tap: UITapGestureRecognizer = {
        let tap = UITapGestureRecognizer(target: self, action: #selector(tapped))
        tap.cancelsTouchesInView = false
        tap.delegate = self
        return tap
    }()

    func selectionChanged(in textView: UITextView) {
        if textView.selectedRange.length > 0 {
            self.textView = textView
            guard let window = textView.window, window !== self.window else { return }
            self.window?.removeGestureRecognizer(tap)
            window.addGestureRecognizer(tap)
            self.window = window
        } else if self.textView === textView {
            self.textView = nil
        }
    }

    @objc private func tapped() {
        guard let textView, textView.selectedRange.length > 0 else { return }
        textView.selectedTextRange = nil
        textView.resignFirstResponder()
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard let textView, let hit = touch.view else { return false }
        // The selected view handles its own taps and handles.
        return !hit.isDescendant(of: textView)
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        true
    }
}
