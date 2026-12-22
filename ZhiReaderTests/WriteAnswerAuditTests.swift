import XCTest
@testable import ZhiReader

/// Regression tests for the 写回答 fixes: character counting, per-account drafts, escaping, emptiness,
/// stale selections and failed uploads.
final class WriteAnswerAuditTests: XCTestCase {
    private let image = UploadedImage(url: "https://picx.zhimg.com/v2-abc.jpg", rawWidth: 1200, rawHeight: 800)

    // MARK: 字数

    func testCharacterCountCountsGraphemes() {
        XCTAssertEqual(AnswerHTML.characterCount("👨‍👩‍👧"), 1)
        XCTAssertEqual(AnswerHTML.characterCount("你好 👍🏽 e\u{301}\n"), 4)
        XCTAssertEqual(AnswerHTML.characterCount(" \u{FFFC}\n\t"), 0)
        let nodes: [AnswerNode] = [.paragraph([AnswerRun(text: "家人 👨‍👩‍👧")]), .image(image)]
        XCTAssertEqual(AnswerHTML.characterCount(nodes), 3)
        let text = AnswerAttributedText.make(nodes, style: AnswerTextStyle())
        XCTAssertEqual(AnswerAttributedText.characterCount(text), 3)
    }

    // MARK: Escaping

    func testEscapeMatchesCommentEscaping() {
        let samples = ["", "plain", "a & b < c > d \"e\" 'f'", "中文 👨‍👩‍👧 &amp;", "<a href=\"x\">'</a>"]
        for sample in samples {
            XCTAssertEqual(AnswerHTML.escape(sample), LiveZhihuService.escapeCommentHTML(sample), sample)
        }
        XCTAssertEqual(AnswerHTML.escape("<'&\">"), "&lt;&#39;&amp;&quot;&gt;")
    }

    // MARK: Drafts

    func testDraftsArePerAccountMigrateAndRemoveAll() throws {
        let suite = "WriteAnswerAuditTests.drafts"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
        defer { defaults.removePersistentDomain(forName: suite) }

        let a = AnswerDraft.Stored(html: "<p>账号甲</p>", settings: AnswerSettings())
        AnswerDraft.save(a, questionID: "q1", account: "alice", defaults: defaults)
        XCTAssertEqual(AnswerDraft.load(questionID: "q1", account: "alice", defaults: defaults), a)
        XCTAssertNil(AnswerDraft.load(questionID: "q1", account: "bob", defaults: defaults))
        XCTAssertNil(AnswerDraft.load(questionID: "q1", defaults: defaults))

        // A draft under the shared key of earlier versions moves to the first account that opens it.
        let old = AnswerDraft.Stored(html: "<p>旧草稿</p>", settings: AnswerSettings())
        AnswerDraft.save(old, questionID: "q2", defaults: defaults)
        XCTAssertNotNil(defaults.data(forKey: "answerDraft.v2.q2"))
        XCTAssertEqual(AnswerDraft.load(questionID: "q2", account: "alice", defaults: defaults), old)
        XCTAssertNil(defaults.data(forKey: "answerDraft.v2.q2"))
        XCTAssertNil(AnswerDraft.load(questionID: "q2", account: "bob", defaults: defaults))
        XCTAssertEqual(AnswerDraft.load(questionID: "q2", account: "alice", defaults: defaults), old)

        // Known emptiness skips parsing; an empty draft is removed.
        AnswerDraft.save(a, questionID: "q1", account: "alice", isEmpty: true, defaults: defaults)
        XCTAssertNil(AnswerDraft.load(questionID: "q1", account: "alice", defaults: defaults))

        AnswerDraft.save(a, questionID: "q3", account: "bob", defaults: defaults)
        AnswerDraft.save(a, questionID: "q4", defaults: defaults)
        defaults.set(Data("[]".utf8), forKey: "answerDraft.q5")
        defaults.set("keep", forKey: "otherSetting")
        AnswerDraft.removeAll(defaults: defaults)
        XCTAssertNil(AnswerDraft.load(questionID: "q3", account: "bob", defaults: defaults))
        XCTAssertNil(AnswerDraft.load(questionID: "q4", defaults: defaults))
        XCTAssertNil(defaults.data(forKey: "answerDraft.q5"))
        XCTAssertEqual(defaults.string(forKey: "otherSetting"), "keep")
    }

    func testClearRemovesAccountAndSharedDraft() throws {
        let suite = "WriteAnswerAuditTests.clear"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
        defer { defaults.removePersistentDomain(forName: suite) }
        let draft = AnswerDraft.Stored(html: "<p>x</p>", settings: AnswerSettings())
        AnswerDraft.save(draft, questionID: "q", account: "alice", defaults: defaults)
        AnswerDraft.save(draft, questionID: "q", defaults: defaults)
        AnswerDraft.clear(questionID: "q", account: "alice", defaults: defaults)
        XCTAssertNil(AnswerDraft.load(questionID: "q", account: "alice", defaults: defaults))
        XCTAssertNil(AnswerDraft.load(questionID: "q", defaults: defaults))
    }

    // MARK: Emptiness

    func testEmptiness() {
        XCTAssertTrue(AnswerEditorController.isContentEmpty(characterCount: 0, imageCount: 0))
        XCTAssertFalse(AnswerEditorController.isContentEmpty(characterCount: 1, imageCount: 0))
        XCTAssertFalse(AnswerEditorController.isContentEmpty(characterCount: 0, imageCount: 1))

        let style = AnswerTextStyle()
        let blank = NSMutableAttributedString(string: "  \n\t", attributes: style.attributes(.paragraph, bold: false))
        XCTAssertTrue(AnswerAttributedText.isDraftEmpty(blank))
        // A divider alone is nothing to keep.
        blank.append(AnswerAttributedText.attachment(AnswerRuleAttachment(), style: style))
        XCTAssertTrue(AnswerAttributedText.isDraftEmpty(blank))
        // A picture still uploading isn't in the draft's HTML yet.
        let uploading = AnswerImageAttachment(uploading: UIImage(), jpeg: Data([1]), width: 10, height: 10)
        blank.append(AnswerAttributedText.attachment(uploading, style: style))
        XCTAssertTrue(AnswerAttributedText.isDraftEmpty(blank))
        XCTAssertEqual(AnswerAttributedText.isDraftEmpty(blank), AnswerHTML.isEmpty(AnswerAttributedText.nodes(blank)))
        uploading.finishUpload(image)
        XCTAssertFalse(AnswerAttributedText.isDraftEmpty(blank))
        XCTAssertEqual(AnswerAttributedText.isDraftEmpty(blank), AnswerHTML.isEmpty(AnswerAttributedText.nodes(blank)))
    }

    // MARK: Failed uploads

    func testFailedUploadState() {
        let style = AnswerTextStyle()
        let attachment = AnswerImageAttachment(uploading: UIImage(), jpeg: Data([1, 2]), width: 10, height: 10)
        let text = NSMutableAttributedString(attributedString: AnswerAttributedText.attachment(attachment, style: style))
        XCTAssertTrue(attachment.isUploading)
        attachment.markFailed()
        XCTAssertFalse(attachment.isUploading)
        XCTAssertTrue(attachment.isFailed)
        XCTAssertEqual(AnswerAttributedText.uploadingImages(text).count, 0)
        XCTAssertEqual(AnswerAttributedText.failedImages(text).count, 1)
        XCTAssertNotNil(attachment.jpeg, "kept for a retry")
        attachment.retry()
        XCTAssertTrue(attachment.isUploading)
        attachment.finishUpload(image)
        XCTAssertFalse(attachment.isFailed)
        XCTAssertNil(attachment.jpeg, "released once uploaded")
        attachment.markFailed()
        XCTAssertFalse(attachment.isFailed, "an uploaded picture can't fail")
    }

    // MARK: Selection

    func testClamping() {
        XCTAssertEqual(AnswerEditorController.clamped(NSRange(location: 2, length: 3), to: 10), NSRange(location: 2, length: 3))
        XCTAssertEqual(AnswerEditorController.clamped(NSRange(location: 8, length: 5), to: 10), NSRange(location: 8, length: 2))
        XCTAssertEqual(AnswerEditorController.clamped(NSRange(location: 12, length: 5), to: 10), NSRange(location: 10, length: 0))
        XCTAssertEqual(AnswerEditorController.clamped(NSRange(location: 3, length: 4), to: 0), NSRange(location: 0, length: 0))
    }

    @MainActor
    func testCancelledExternalInputDoesNotReplaceText() {
        let editor = AnswerEditorController()
        let view = editor.makeTextView(style: AnswerTextStyle())
        editor.load(html: "<p>你好世界</p>")
        view.selectedRange = NSRange(location: 0, length: 4)
        XCTAssertEqual(editor.beginExternalInput(), "你好世界")
        // The link alert / mention sheet was closed without inserting anything.
        editor.cancelExternalInput()
        view.selectedRange = NSRange(location: view.textStorage.length, length: 0)
        editor.insertRule()
        XCTAssertTrue(view.textStorage.string.contains("你好世界"))
        XCTAssertTrue(view.textStorage.string.contains("\u{FFFC}"))
    }

    @MainActor
    func testStaleSelectionPastTheEndDoesNotCrash() {
        let editor = AnswerEditorController()
        let view = editor.makeTextView(style: AnswerTextStyle())
        editor.load(html: "<p>一段比较长的文字</p>")
        view.selectedRange = NSRange(location: 2, length: 6)
        _ = editor.beginExternalInput()
        // The text became shorter behind the controller's back.
        view.textStorage.setAttributedString(NSAttributedString(string: "短"))
        view.selectedRange = NSRange(location: 1, length: 0)
        editor.insertRule()
        XCTAssertTrue(view.textStorage.string.contains("\u{FFFC}"))
    }
}
