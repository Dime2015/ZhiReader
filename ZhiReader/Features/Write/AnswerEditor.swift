import SwiftUI
import UIKit

/// Panels that take the keyboard's place under the editor toolbar.
enum AnswerEditorPanel: Hashable {
    case format, insert, settings
}

/// The rich-text answer editor: owns the `UITextView`, applies formatting, keeps paragraphs and
/// attachments well-formed, and publishes the state the toolbar and panels show.
@MainActor
@Observable
final class AnswerEditorController: NSObject {
    // MARK: State shown by SwiftUI

    private(set) var activeBlock: AnswerBlockKind = .paragraph
    private(set) var isBoldActive = false
    private(set) var canUndo = false
    private(set) var canRedo = false
    private(set) var characterCount = 0
    /// No text and no picture (an uploading picture counts as content).
    private(set) var isEmpty = true
    private(set) var uploadingCount = 0
    /// Pictures in the text whose upload failed (they block publishing until retried or removed).
    private(set) var failedCount = 0
    /// Bumped on every content change (drives draft saving).
    private(set) var revision = 0
    private(set) var panel: AnswerEditorPanel?
    var settings = AnswerSettings()

    // MARK: Draft

    /// Where the draft is kept; set by the screen once the draft is loaded (nil: nothing is saved).
    @ObservationIgnored var draftQuestionID: String?
    /// Member id the draft belongs to (see `AnswerDraft.key`).
    @ObservationIgnored var draftAccount: String?
    /// Set when the answer has been published: nothing saves a draft any more (a late upload must not bring one back).
    @ObservationIgnored var isPublished = false

    // MARK: Hooks set by the screen

    /// 提到: the screen presents the people search, then calls `insertMention`.
    @ObservationIgnored var onRequestMention: (() -> Void)?
    /// 添加链接 with the selected text (for the title field); the screen then calls `insertLink`.
    @ObservationIgnored var onRequestLink: ((String) -> Void)?

    // MARK: Internals

    @ObservationIgnored private(set) weak var textView: AnswerTextView?
    @ObservationIgnored private var style = AnswerTextStyle()
    @ObservationIgnored private var initialText: NSAttributedString?
    /// Kind of the empty paragraph at the very end (it has no character to carry it).
    @ObservationIgnored private var trailingBlock: AnswerBlockKind = .paragraph
    /// 加粗 pressed with nothing selected: applies to what is typed next.
    @ObservationIgnored private var typingBold: Bool?
    @ObservationIgnored private var pendingHeadingReturn = false
    /// Selection when a sheet / alert took the focus (mention, link).
    @ObservationIgnored private var savedSelection: NSRange?
    @ObservationIgnored private var keyboardHeight: CGFloat = 0
    @ObservationIgnored private var panelHosting: UIHostingController<AnswerEditorPanelView>?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var spinners: [ObjectIdentifier: UIActivityIndicatorView] = [:]
    @ObservationIgnored private var pendingIncrementalEditLocation: Int?
    @ObservationIgnored private var needsFullNormalize = true

    deinit {
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
    }

    // MARK: Content

    /// Editor content as Zhihu HTML (pictures still uploading are left out).
    var html: String {
        currentText.map(AnswerAttributedText.html) ?? ""
    }

    /// The text view's text, or, once the text view is gone (screen closed), the text it last had.
    private var currentText: NSAttributedString? {
        if let textView { return textView.textStorage }
        return initialText
    }

    /// Saves the local draft (no-op before the draft is loaded and after publishing). Also called by uploads
    /// finishing after the screen was closed, so the draft gets the uploaded picture.
    func saveDraft() {
        guard let questionID = draftQuestionID, !isPublished else { return }
        guard let text = currentText else { return }
        if let textView {
            // Kept for uploads that finish after the text view is gone.
            initialText = NSAttributedString(attributedString: textView.textStorage)
        }
        AnswerDraft.save(.init(html: AnswerAttributedText.html(text), settings: settings), questionID: questionID,
                         account: draftAccount, isEmpty: AnswerAttributedText.isDraftEmpty(text))
    }

    func load(html: String) {
        let text = AnswerAttributedText.make(AnswerHTML.parse(html), style: style)
        savedSelection = nil
        if let textView {
            textView.textStorage.setAttributedString(text)
            textView.selectedRange = NSRange(location: text.length, length: 0)
            textView.undoManager?.removeAllActions()
            contentChanged()
        } else {
            initialText = text
            refreshCounts(text)
        }
    }

    // MARK: Text view

    func makeTextView(style: AnswerTextStyle) -> AnswerTextView {
        self.style = style
        let view = AnswerTextView(usingTextLayoutManager: true)
        view.delegate = self
        view.textLayoutManager?.delegate = self
        view.textContainer.lineFragmentPadding = 0
        view.textContainerInset = UIEdgeInsets(top: 12, left: Metrics.gutter + 2, bottom: 40, right: Metrics.gutter + 2)
        view.backgroundColor = .clear
        view.tintColor = UIColor(Palette.blue)
        view.linkTextAttributes = [.foregroundColor: AnswerTextStyle.linkColor]
        view.alwaysBounceVertical = true
        view.keyboardDismissMode = .interactive
        view.allowsEditingTextAttributes = false
        view.typingAttributes = style.attributes(.paragraph, bold: false)
        view.placeholderLabel.font = style.font(.paragraph, bold: false)
        if let initialText {
            let text = NSMutableAttributedString(attributedString: initialText)
            style.normalize(text)
            view.textStorage.setAttributedString(text)
            view.selectedRange = NSRange(location: text.length, length: 0)
        }
        initialText = nil
        view.onLayout = { [weak self] in self?.layoutSpinners() }
        view.onTap = { [weak self] in
            guard let self, self.panel != nil else { return }
            self.showKeyboard()
        }
        textView = view
        observe()
        contentChanged()
        return view
    }

    func update(style: AnswerTextStyle) {
        guard style != self.style, let textView else { return }
        self.style = style
        textView.placeholderLabel.font = style.font(.paragraph, bold: false)
        let storage = textView.textStorage
        storage.beginEditing()
        style.normalize(storage)
        storage.endEditing()
        updateTypingAttributes()
    }

    func focus() {
        textView?.becomeFirstResponder()
    }

    private func observe() {
        guard observers.isEmpty else { return }
        let center = NotificationCenter.default
        for name in [Notification.Name.NSUndoManagerDidCloseUndoGroup, .NSUndoManagerDidUndoChange, .NSUndoManagerDidRedoChange] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.refreshUndo() }
            })
        }
        observers.append(center.addObserver(forName: AnswerImageAttachment.didChange, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.redrawMarkers()
                self?.layoutSpinners()
            }
        })
        observers.append(center.addObserver(forName: UIResponder.keyboardWillChangeFrameNotification, object: nil, queue: .main) { [weak self] note in
            let frame = (note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? NSValue)?.cgRectValue ?? .zero
            MainActor.assumeIsolated {
                guard let self, self.textView?.inputView == nil, frame.height > 120 else { return }
                self.keyboardHeight = frame.height
            }
        })
    }

    // MARK: Panels

    func toggle(_ panel: AnswerEditorPanel) {
        if self.panel == panel { showKeyboard() } else { show(panel) }
    }

    func show(_ panel: AnswerEditorPanel) {
        guard let textView else { return }
        self.panel = panel
        textView.inputView = inputView(for: panel, width: textView.bounds.width)
        if textView.isFirstResponder { textView.reloadInputViews() } else { textView.becomeFirstResponder() }
    }

    func showKeyboard() {
        guard let textView else { return }
        panel = nil
        textView.inputView = nil
        panelHosting = nil
        if textView.isFirstResponder { textView.reloadInputViews() } else { textView.becomeFirstResponder() }
    }

    private func inputView(for panel: AnswerEditorPanel, width: CGFloat) -> UIView {
        let height = keyboardHeight > 120 ? keyboardHeight : 300
        let hosting = UIHostingController(rootView: AnswerEditorPanelView(panel: panel, controller: self))
        hosting.view.backgroundColor = UIColor(Palette.groupedBackground)
        let container = UIInputView(frame: CGRect(x: 0, y: 0, width: width, height: height), inputViewStyle: .default)
        container.allowsSelfSizing = false
        container.backgroundColor = UIColor(Palette.groupedBackground)
        hosting.view.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(hosting.view)
        NSLayoutConstraint.activate([
            hosting.view.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            hosting.view.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            hosting.view.topAnchor.constraint(equalTo: container.topAnchor),
            hosting.view.bottomAnchor.constraint(equalTo: container.bottomAnchor),
        ])
        panelHosting = hosting
        return container
    }

    // MARK: Formatting

    /// 标题 / 引用 / 有序列表 / 无序列表: applies to every paragraph in the selection; again turns it back into text.
    func toggleBlock(_ kind: AnswerBlockKind) {
        guard let textView else { return }
        let target: AnswerBlockKind = activeBlock == kind ? .paragraph : kind
        let selection = textView.selectedRange
        let ns = textView.textStorage.string as NSString
        let covered = ns.paragraphRange(for: selection)
        if covered.length == 0 { trailingBlock = target }
        if covered.length > 0 {
            edit { storage, _ in
                self.setBlockAttribute(target, in: covered, of: storage)
                return nil
            }
        }
        updateTypingAttributes()
        refreshFormatting()
        redrawMarkers()
    }

    /// 加粗: the selection, or what is typed next.
    func toggleBold() {
        guard let textView else { return }
        let range = textView.selectedRange
        if range.length == 0 {
            typingBold = !isBoldActive
            updateTypingAttributes()
            refreshFormatting()
            return
        }
        let makeBold = !isAllBold(range)
        edit { storage, selection in
            if makeBold {
                storage.addAttribute(.answerBold, value: true, range: selection)
            } else {
                storage.removeAttribute(.answerBold, range: selection)
            }
            return selection
        }
    }

    func insertRule() {
        insertBlock(AnswerRuleAttachment())
    }

    @discardableResult
    func insertImage(preview: UIImage, jpeg: Data, width: Int, height: Int, at location: Int? = nil) -> AnswerImageAttachment {
        let attachment = AnswerImageAttachment(uploading: preview, jpeg: jpeg, width: width, height: height)
        insertBlock(attachment, at: location)
        return attachment
    }

    func finishUpload(_ attachment: AnswerImageAttachment, with image: UploadedImage) {
        attachment.finishUpload(image)
        contentChanged()
        // Directly too: after the screen closed, nothing else saves the draft.
        saveDraft()
    }

    /// Marks a picture whose upload failed, whether or not it is still in the text (an undone picture can come
    /// back with redo); it then shows 「上传失败」 and counts in `failedCount`.
    func failUpload(_ attachment: AnswerImageAttachment) {
        attachment.markFailed()
        contentChanged()
    }

    /// Pictures in the text whose upload failed, set back to uploading; the caller uploads them again.
    func prepareFailedImagesForRetry() -> [AnswerImageAttachment] {
        guard let textView else { return [] }
        let failed = AnswerAttributedText.failedImages(textView.textStorage)
        for image in failed { image.retry() }
        contentChanged()
        return failed
    }

    /// Removes every picture whose upload failed (one undoable step).
    func removeFailedImages() {
        guard let textView, !AnswerAttributedText.failedImages(textView.textStorage).isEmpty else { return }
        edit { storage, selection in
            var removals: [NSRange] = []
            storage.enumerateAttribute(.attachment, in: NSRange(location: 0, length: storage.length)) { value, range, _ in
                guard (value as? AnswerImageAttachment)?.isFailed == true else { return }
                var removal = range
                let ns = storage.string as NSString
                if NSMaxRange(range) < ns.length, ns.character(at: NSMaxRange(range)) == 10 { removal.length += 1 }
                removals.append(removal)
            }
            var cursor = selection.location
            for removal in removals.reversed() {
                storage.deleteCharacters(in: removal)
                if cursor >= NSMaxRange(removal) { cursor -= removal.length } else if cursor > removal.location { cursor = removal.location }
            }
            return NSRange(location: cursor, length: 0)
        }
    }

    /// Remembers the selection before a sheet or alert takes the focus; returns the selected text.
    /// Finish with an insert (`insertLink`, `insertMention`) or `cancelExternalInput`.
    func beginExternalInput() -> String {
        guard let textView else { return "" }
        savedSelection = textView.selectedRange
        return (textView.textStorage.string as NSString).substring(with: textView.selectedRange)
    }

    /// The sheet or alert was closed without inserting anything: forget the remembered selection, so a later
    /// edit doesn't replace whatever is now in that range.
    func cancelExternalInput() {
        savedSelection = nil
    }

    func insertLink(title: String, url: URL) {
        let text = title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? url.absoluteString : title
        insertInline(text, extra: [.link: url])
    }

    func insertMention(_ person: Person) {
        guard let url = URL(string: AnswerHTML.mentionURL(urlToken: person.urlToken)) else { return }
        insertInline("@" + person.name, extra: [.link: url, .answerMention: person.id], trailingSpace: true)
    }

    func undo() {
        guard let manager = textView?.undoManager, manager.canUndo else { return }
        manager.undo()
        contentChanged()
    }

    func redo() {
        guard let manager = textView?.undoManager, manager.canRedo else { return }
        manager.redo()
        contentChanged()
    }

    // MARK: Editing helpers

    /// Applies a programmatic change as one undoable step (the whole text is snapshotted, so it interleaves
    /// safely with the text view's own typing undo).
    private func edit(_ body: (NSTextStorage, NSRange) -> NSRange?) {
        guard let textView else { return }
        let storage = textView.textStorage
        let before = NSAttributedString(attributedString: storage)
        let selection = textView.selectedRange
        // A remembered selection may be out of date by now: never let it reach past the end of the text.
        let target = Self.clamped(savedSelection ?? selection, to: storage.length)
        savedSelection = nil
        storage.beginEditing()
        let newSelection = body(storage, target)
        style.normalize(storage)
        storage.endEditing()
        if let newSelection { textView.selectedRange = clamped(newSelection, storage.length) }
        if !before.isEqual(to: storage) { registerUndo(restoring: before, selection: selection) }
        contentChanged(normalized: true)
    }

    private func registerUndo(restoring snapshot: NSAttributedString, selection: NSRange) {
        textView?.undoManager?.registerUndo(withTarget: self) { controller in
            MainActor.assumeIsolated { controller.restore(snapshot, selection: selection) }
        }
    }

    private func restore(_ snapshot: NSAttributedString, selection: NSRange) {
        guard let textView else { return }
        savedSelection = nil
        let storage = textView.textStorage
        let current = NSAttributedString(attributedString: storage)
        let currentSelection = textView.selectedRange
        storage.setAttributedString(snapshot)
        textView.selectedRange = clamped(selection, storage.length)
        registerUndo(restoring: current, selection: currentSelection)
        contentChanged()
        redrawMarkers()
    }

    private func clamped(_ range: NSRange, _ length: Int) -> NSRange {
        Self.clamped(range, to: length)
    }

    /// `range` limited to a text of `length` UTF-16 units.
    nonisolated static func clamped(_ range: NSRange, to length: Int) -> NSRange {
        let length = max(0, length)
        let location = min(max(0, range.location), length)
        return NSRange(location: location, length: min(max(0, range.length), length - location))
    }

    /// A picture or divider in a paragraph of its own at the cursor; the cursor ends up just below it.
    private func insertBlock(_ attachment: NSTextAttachment, at location: Int? = nil) {
        edit { storage, selection in
            var location = location.map { min(max(0, $0), storage.length) } ?? selection.location
            if location == selection.location, selection.length > 0 {
                // Inserting at the cursor replaces the selected text.
                storage.deleteCharacters(in: selection)
            }
            let ns = storage.string as NSString
            location = min(location, ns.length)
            let paragraph = ns.paragraphRange(for: NSRange(location: location, length: 0))
            let piece = NSMutableAttributedString()
            let plain = style.attributes(.paragraph, bold: false)
            if location > paragraph.location {
                piece.append(NSAttributedString(string: "\n", attributes: storage.attributes(at: location - 1, effectiveRange: nil)))
            }
            piece.append(AnswerAttributedText.attachment(attachment, style: style))
            piece.append(NSAttributedString(string: "\n", attributes: plain))
            storage.insert(piece, at: location)
            return NSRange(location: location + piece.length, length: 0)
        }
        trailingBlock = .paragraph
        updateTypingAttributes()
    }

    private func insertInline(_ text: String, extra: [NSAttributedString.Key: Any], trailingSpace: Bool = false) {
        edit { storage, selection in
            let ns = storage.string as NSString
            let paragraph = ns.paragraphRange(for: NSRange(location: selection.location, length: 0))
            let block = paragraph.length == 0 ? trailingBlock : AnswerTextStyle.block(of: storage, at: paragraph.location)
            let attributes = style.attributes(block, bold: false)
            let piece = NSMutableAttributedString(string: text, attributes: attributes.merging(extra) { $1 })
            if trailingSpace { piece.append(NSAttributedString(string: " ", attributes: attributes)) }
            storage.replaceCharacters(in: selection, with: piece)
            return NSRange(location: selection.location + piece.length, length: 0)
        }
        focus()
    }

    private func setBlockAttribute(_ kind: AnswerBlockKind, in range: NSRange, of storage: NSMutableAttributedString) {
        if kind == .paragraph {
            storage.removeAttribute(.answerBlock, range: range)
        } else {
            storage.addAttribute(.answerBlock, value: kind.rawValue, range: range)
        }
    }

    /// Turns the paragraph at `location` back into plain text (Return on an empty list item, Backspace at the
    /// start of a heading / quote / list item).
    private func resetBlock(at location: Int) {
        guard let textView else { return }
        let ns = textView.textStorage.string as NSString
        let paragraph = ns.paragraphRange(for: NSRange(location: location, length: 0))
        if paragraph.length == 0 {
            trailingBlock = .paragraph
        } else {
            edit { storage, _ in
                self.setBlockAttribute(.paragraph, in: paragraph, of: storage)
                return nil
            }
        }
        updateTypingAttributes()
        refreshFormatting()
        redrawMarkers()
    }

    private func range(of attachment: NSTextAttachment) -> NSRange? {
        guard let storage = textView?.textStorage else { return nil }
        var found: NSRange?
        storage.enumerateAttribute(.attachment, in: NSRange(location: 0, length: storage.length)) { value, range, stop in
            if (value as? NSTextAttachment) === attachment { found = range; stop.pointee = true }
        }
        return found
    }

    private func isAllBold(_ range: NSRange) -> Bool {
        guard let storage = textView?.textStorage else { return false }
        let ns = storage.string as NSString
        var all = true
        var any = false
        storage.enumerateAttribute(.answerBold, in: range) { value, run, stop in
            let text = ns.substring(with: run).replacingOccurrences(of: "\u{FFFC}", with: "")
            guard !text.trimmingCharacters(in: .newlines).isEmpty else { return }
            any = true
            if (value as? Bool) != true { all = false; stop.pointee = true }
        }
        return any && all
    }

    private func isTrailingEmpty(_ location: Int) -> Bool {
        guard let storage = textView?.textStorage else { return true }
        let ns = storage.string as NSString
        return location == ns.length && (ns.length == 0 || ns.character(at: ns.length - 1) == 10)
    }

    private func blockOfParagraph(at location: Int) -> AnswerBlockKind {
        guard let storage = textView?.textStorage else { return .paragraph }
        let paragraph = (storage.string as NSString).paragraphRange(for: NSRange(location: location, length: 0))
        return paragraph.length == 0 ? trailingBlock : AnswerTextStyle.block(of: storage, at: paragraph.location)
    }

    // MARK: State

    private func contentChanged(normalized: Bool = false) {
        guard let textView else { return }
        let storage = textView.textStorage
        if !normalized, textView.markedTextRange == nil {
            storage.beginEditing()
            if !needsFullNormalize, let loc = pendingIncrementalEditLocation, loc <= storage.length {
                style.normalizeParagraph(in: storage, at: loc)
            } else {
                style.normalize(storage)
            }
            storage.endEditing()
        }
        needsFullNormalize = true
        pendingIncrementalEditLocation = nil
        refreshCounts(storage)
        layoutSpinners()
        textView.placeholderLabel.isHidden = storage.length > 0
        revision &+= 1
        refreshUndo()
        refreshFormatting()
    }

    private func refreshCounts(_ text: NSAttributedString) {
        let count = AnswerAttributedText.characterCount(text)
        let images = AnswerAttributedText.images(text)
        let uploading = images.reduce(0) { $0 + ($1.isUploading ? 1 : 0) }
        let failed = images.reduce(0) { $0 + ($1.isFailed ? 1 : 0) }
        let empty = Self.isContentEmpty(characterCount: count, imageCount: images.count)
        if characterCount != count { characterCount = count }
        if uploadingCount != uploading { uploadingCount = uploading }
        if failedCount != failed { failedCount = failed }
        if isEmpty != empty { isEmpty = empty }
    }

    /// No text and no picture (uploading, failed or uploaded): whitespace-only text has a count of 0.
    nonisolated static func isContentEmpty(characterCount: Int, imageCount: Int) -> Bool {
        characterCount == 0 && imageCount == 0
    }

    private func refreshUndo() {
        let manager = textView?.undoManager
        let undo = manager?.canUndo ?? false
        let redo = manager?.canRedo ?? false
        if canUndo != undo { canUndo = undo }
        if canRedo != redo { canRedo = redo }
    }

    private func refreshFormatting() {
        guard let textView else { return }
        let selection = textView.selectedRange
        let block = blockOfParagraph(at: selection.location)
        let bold = selection.length > 0 ? isAllBold(selection) : (textView.typingAttributes[.answerBold] as? Bool) == true
        if activeBlock != block { activeBlock = block }
        if isBoldActive != bold { isBoldActive = bold }
    }

    private func updateTypingAttributes() {
        guard let textView, textView.markedTextRange == nil else { return }
        let storage = textView.textStorage
        let ns = storage.string as NSString
        let location = min(textView.selectedRange.location, ns.length)
        let paragraph = ns.paragraphRange(for: NSRange(location: location, length: 0))
        let block = blockOfParagraph(at: location)
        let bold: Bool
        if let typingBold {
            bold = typingBold
        } else if location > paragraph.location {
            bold = (storage.attribute(.answerBold, at: location - 1, effectiveRange: nil) as? Bool) == true
        } else if location < ns.length, ns.character(at: location) != 10 {
            bold = (storage.attribute(.answerBold, at: location, effectiveRange: nil) as? Bool) == true
        } else {
            bold = false
        }
        textView.typingAttributes = style.attributes(block, bold: bold)
    }

    /// List markers, quote bars and attachment images are drawn by the layout fragments; refresh them after a
    /// paragraph kind or a picture changed.
    private func redrawMarkers() {
        guard let manager = textView?.textLayoutManager else { return }
        manager.invalidateLayout(for: manager.documentRange)
        manager.textViewportLayoutController.layoutViewport()
    }

    /// A spinner over every picture that is still uploading (in the text view's content coordinates).
    private func layoutSpinners() {
        guard uploadingCount > 0 || !spinners.isEmpty else { return }
        guard let textView, let layout = textView.textLayoutManager, let content = layout.textContentManager else { return }
        let storage = textView.textStorage
        var live = Set<ObjectIdentifier>()
        storage.enumerateAttribute(.attachment, in: NSRange(location: 0, length: storage.length)) { value, range, _ in
            guard let image = value as? AnswerImageAttachment, image.isUploading,
                  let location = content.location(content.documentRange.location, offsetBy: range.location),
                  let fragment = layout.textLayoutFragment(for: location),
                  let line = fragment.textLineFragments.first
            else { return }
            let key = ObjectIdentifier(image)
            live.insert(key)
            let spinner = spinners[key] ?? {
                let spinner = UIActivityIndicatorView(style: .medium)
                spinner.color = .white
                spinner.isUserInteractionEnabled = false
                spinner.startAnimating()
                textView.addSubview(spinner)
                spinners[key] = spinner
                return spinner
            }()
            let width = image.displaySize(width: textView.textContainer.size.width).width
            spinner.center = CGPoint(x: textView.textContainerInset.left + width / 2,
                                     y: textView.textContainerInset.top + fragment.layoutFragmentFrame.minY + line.typographicBounds.midY)
        }
        for (key, spinner) in spinners where !live.contains(key) {
            spinner.removeFromSuperview()
            spinners[key] = nil
        }
    }

    /// For the layout fragment of the last paragraph: the marker of the empty line below it.
    fileprivate func trailingMarker(after paragraph: NSAttributedString) -> (AnswerBlockKind, Int)? {
        guard trailingBlock.isList || trailingBlock == .quote else { return nil }
        var number = 1
        if trailingBlock == .ordered, paragraph.length > 0, AnswerTextStyle.block(of: paragraph, at: 0) == .ordered {
            number = ((paragraph.attribute(.answerListNumber, at: 0, effectiveRange: nil) as? Int) ?? 0) + 1
        }
        return (trailingBlock, number)
    }
}

// MARK: - UITextViewDelegate

extension AnswerEditorController: UITextViewDelegate {
    func textView(_ textView: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool {
        guard textView.markedTextRange == nil else { return true }
        let storage = textView.textStorage
        let ns = storage.string as NSString
        let selection = textView.selectedRange

        if text == "\n" {
            let paragraph = ns.paragraphRange(for: NSRange(location: range.location, length: 0))
            let block = blockOfParagraph(at: range.location)
            let content = ns.substring(with: paragraph).trimmingCharacters(in: .newlines)
            if range.length == 0, content.isEmpty, block.isList || block == .quote {
                // Return on an empty item ends the list / quote.
                resetBlock(at: range.location)
                return false
            }
            let isLast = NSMaxRange(paragraph) == ns.length && !(paragraph.length > 0 && ns.character(at: NSMaxRange(paragraph) - 1) == 10)
            if isLast { trailingBlock = block == .heading ? .paragraph : block }
            pendingHeadingReturn = block == .heading
            return true
        }

        if text.isEmpty, range.length == 1, selection.length == 0, selection.location == range.location + 1,
           ns.character(at: range.location) == 10 {
            // Backspace at the start of a paragraph.
            let start = range.location + 1
            let paragraph = ns.paragraphRange(for: NSRange(location: start, length: 0))
            let block = blockOfParagraph(at: start)
            if block != .paragraph, !AnswerTextStyle.containsAttachment(storage, in: paragraph) {
                resetBlock(at: start)
                return false
            }
            if range.location > 0, ns.character(at: range.location - 1) == 0xFFFC {
                // …just below a picture or divider: delete it.
                edit { storage, _ in
                    storage.deleteCharacters(in: NSRange(location: range.location - 1, length: 2))
                    return NSRange(location: range.location - 1, length: 0)
                }
                return false
            }
        }

        if !text.isEmpty, text != "\n", range.length == 0 {
            // Text never shares a paragraph with a picture: start a new paragraph next to it.
            let location = range.location
            if location > 0, ns.character(at: location - 1) == 0xFFFC {
                DispatchQueue.main.async {
                    textView.insertText("\n")
                    textView.insertText(text)
                }
                return false
            }
            if location < ns.length, ns.character(at: location) == 0xFFFC {
                DispatchQueue.main.async {
                    textView.insertText("\n")
                    textView.selectedRange = NSRange(location: location, length: 0)
                    textView.insertText(text)
                }
                return false
            }
        }
        let isSimpleSingleParagraphEdit = !text.contains("\n") && range.length <= 1
            && (range.length == 0 || ns.character(at: range.location) != 10)
        if isSimpleSingleParagraphEdit, blockOfParagraph(at: range.location) != .ordered {
            needsFullNormalize = false
            pendingIncrementalEditLocation = range.location
        } else {
            needsFullNormalize = true
            pendingIncrementalEditLocation = nil
        }
        return true
    }

    func textViewDidChange(_ textView: UITextView) {
        if pendingHeadingReturn {
            pendingHeadingReturn = false
            // Return at the end of a heading continues with plain text.
            let ns = textView.textStorage.string as NSString
            let location = textView.selectedRange.location
            let paragraph = ns.paragraphRange(for: NSRange(location: location, length: 0))
            if paragraph.length == 1, AnswerTextStyle.block(of: textView.textStorage, at: paragraph.location) == .heading {
                textView.textStorage.removeAttribute(.answerBlock, range: paragraph)
            }
        }
        // The user is typing in the text again: a sheet / alert that remembered a selection was abandoned.
        savedSelection = nil
        contentChanged()
        updateTypingAttributes()
        redrawIfStructural()
    }

    func textViewDidChangeSelection(_ textView: UITextView) {
        guard textView.markedTextRange == nil else { return }
        typingBold = nil
        if !isTrailingEmpty(textView.selectedRange.location) { trailingBlock = .paragraph }
        updateTypingAttributes()
        refreshFormatting()
    }

    func textViewDidEndEditing(_ textView: UITextView) {
        if panel != nil {
            panel = nil
            textView.inputView = nil
            panelHosting = nil
        }
    }

    /// Numbers of the following list items change when an item is added or removed.
    private func redrawIfStructural() {
        guard let textView else { return }
        var count = 1
        for unit in textView.textStorage.string.utf16 where unit == 10 { count += 1 }
        if count != textView.paragraphCount {
            textView.paragraphCount = count
            redrawMarkers()
        }
    }
}

// MARK: - Layout (list markers, quote bars)

extension AnswerEditorController: NSTextLayoutManagerDelegate {
    nonisolated func textLayoutManager(_ textLayoutManager: NSTextLayoutManager, textLayoutFragmentFor location: any NSTextLocation,
                                       in textElement: NSTextElement) -> NSTextLayoutFragment {
        // Attachment paragraphs have no markers.
        if let paragraph = textElement as? NSTextParagraph,
           AnswerTextStyle.containsAttachment(paragraph.attributedString, in: NSRange(location: 0, length: paragraph.attributedString.length)) {
            return NSTextLayoutFragment(textElement: textElement, range: textElement.elementRange)
        }
        let fragment = AnswerLayoutFragment(textElement: textElement, range: textElement.elementRange)
        fragment.trailingMarker = { [weak self] paragraph in
            guard Thread.isMainThread else { return nil }
            return MainActor.assumeIsolated { self?.trailingMarker(after: paragraph) }
        }
        return fragment
    }
}

final class AnswerLayoutFragment: NSTextLayoutFragment {
    var trailingMarker: ((NSAttributedString) -> (AnswerBlockKind, Int)?)?

    /// The fragment's surface starts where its text starts; markers and bars sit in the indent to the left.
    override var renderingSurfaceBounds: CGRect {
        let bounds = super.renderingSurfaceBounds
        return bounds.union(CGRect(x: bounds.minX - AnswerTextStyle.listIndent - 4, y: bounds.minY,
                                   width: AnswerTextStyle.listIndent + 4, height: max(bounds.height, layoutFragmentFrame.height)))
    }

    override func draw(at point: CGPoint, in context: CGContext) {
        super.draw(at: point, in: context)
        guard let paragraph = textElement as? NSTextParagraph else { return }
        let text = paragraph.attributedString
        let lines = textLineFragments
        guard text.length > 0, let first = lines.first else { return }
        let textLines = lines.filter { $0.characterRange.length > 0 }
        let block = AnswerTextStyle.block(of: text, at: 0)
        let font = (text.attribute(.font, at: 0, effectiveRange: nil) as? UIFont) ?? .systemFont(ofSize: 17)
        switch block {
        case .quote:
            let top = first.typographicBounds.minY
            let bottom = (textLines.last ?? first).typographicBounds.maxY
            context.setFillColor(UIColor(Palette.outline).resolvedColor(with: .current).cgColor)
            let x = point.x + first.typographicBounds.minX - AnswerTextStyle.quoteIndent + 1
            context.fill(CGRect(x: x, y: point.y + top, width: 2, height: max(0, bottom - top)))
        case .ordered, .unordered:
            let number = (text.attribute(.answerListNumber, at: 0, effectiveRange: nil) as? Int) ?? 1
            drawMarker(block == .ordered ? "\(number)." : "•", line: first, font: font, at: point, in: context)
        default:
            break
        }
        // The empty last line of the document (after a Return at the very end).
        if lines.count > 1, let last = lines.last, last.characterRange.length == 0, text.string.hasSuffix("\n"),
           let (kind, number) = trailingMarker?(text) {
            if kind == .quote {
                context.setFillColor(UIColor(Palette.outline).resolvedColor(with: .current).cgColor)
                let bounds = last.typographicBounds
                context.fill(CGRect(x: point.x + bounds.minX - AnswerTextStyle.quoteIndent + 1, y: point.y + bounds.minY,
                                    width: 2, height: bounds.height))
            } else {
                drawMarker(kind == .ordered ? "\(number)." : "•", line: last, font: font, at: point, in: context)
            }
        }
    }

    private func drawMarker(_ marker: String, line: NSTextLineFragment, font: UIFont, at point: CGPoint, in context: CGContext) {
        let regular = UIFont(descriptor: font.fontDescriptor.withSymbolicTraits([]) ?? font.fontDescriptor, size: font.pointSize)
        let attributed = NSAttributedString(string: marker, attributes: [.font: regular, .foregroundColor: AnswerTextStyle.markerColor])
        let width = attributed.size().width
        let baseline = point.y + line.typographicBounds.minY + line.glyphOrigin.y
        // Right-aligned in the indent, just before where the line's text starts.
        let x = point.x + line.typographicBounds.minX - AnswerTextStyle.markerGap - width
        UIGraphicsPushContext(context)
        attributed.draw(at: CGPoint(x: x, y: baseline - regular.ascender))
        UIGraphicsPopContext()
    }
}

// MARK: - Text view

final class AnswerTextView: UITextView, UIGestureRecognizerDelegate {
    let placeholderLabel = UILabel()
    var onTap: (() -> Void)?
    var onLayout: (() -> Void)?
    fileprivate var paragraphCount = 1

    override init(frame: CGRect, textContainer: NSTextContainer?) {
        super.init(frame: frame, textContainer: textContainer)
        setUp()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    private func setUp() {
        placeholderLabel.text = "输入图文回答内容"
        placeholderLabel.textColor = UIColor(Palette.secondary).withAlphaComponent(0.7)
        placeholderLabel.isUserInteractionEnabled = false
        addSubview(placeholderLabel)
        let tap = UITapGestureRecognizer(target: self, action: #selector(tapped))
        tap.cancelsTouchesInView = false
        tap.delegate = self
        addGestureRecognizer(tap)
    }

    @objc private func tapped() { onTap?() }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        true
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let inset = textContainerInset
        let size = placeholderLabel.sizeThatFits(CGSize(width: bounds.width - inset.left - inset.right, height: .greatestFiniteMagnitude))
        placeholderLabel.frame = CGRect(x: inset.left, y: inset.top, width: size.width, height: size.height)
        onLayout?()
    }
}

/// SwiftUI host of the editor's text view.
struct AnswerTextEditor: UIViewRepresentable {
    var controller: AnswerEditorController
    var style: AnswerTextStyle

    func makeUIView(context: Context) -> AnswerTextView {
        controller.makeTextView(style: style)
    }

    func updateUIView(_ view: AnswerTextView, context: Context) {
        controller.update(style: style)
    }
}
