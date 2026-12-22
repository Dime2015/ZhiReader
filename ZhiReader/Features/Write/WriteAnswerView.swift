import ImageIO
import PhotosUI
import SwiftUI

/// 写回答: a WYSIWYG editor (headings, bold, quotes, lists, dividers, links, @mentions, pictures). Drafts are
/// kept on this device per question; pictures are uploaded to Zhihu as soon as they're inserted; 发布 saves the
/// draft on Zhihu and publishes it with the 设置 panel's options.
struct WriteAnswerView: View {
    var questionID: String
    var questionTitle: String

    @Environment(\.zhihu) private var zhihu
    @Environment(\.dismiss) private var dismiss
    @Environment(\.pushRoute) private var pushRoute
    @Environment(ZhihuSession.self) private var session
    @Environment(AppSettings.self) private var settings

    @State private var editor = AnswerEditorController()
    @State private var loaded = false
    @State private var questionDescription = ""
    @State private var descriptionExpanded = false
    @State private var existingAnswerID: String?
    @State private var isPublishing = false
    @State private var published = false
    @State private var alertTitle = "没能发布"
    @State private var alertMessage: String?
    @State private var confirmPublish = false
    @State private var showPreview = false
    @State private var showPhotoPicker = false
    @State private var picks: [PhotosPickerItem] = []
    @State private var showMentions = false
    @State private var showLinkAlert = false
    @State private var linkTitle = ""
    @State private var linkURL = ""
    @State private var showUploadFailure = false
    @State private var draftSaved = true
    @State private var saveTask: Task<Void, Never>?

    private var canPublish: Bool {
        !isPublishing && editor.uploadingCount == 0 && editor.failedCount == 0 && existingAnswerID == nil && !editor.isEmpty
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            questionHeader
            Rectangle().fill(Palette.hairline).frame(height: 0.5)
            AnswerTextEditor(controller: editor, style: AnswerTextStyle(settings))
                .overlay(alignment: .bottomTrailing) { status }
            AnswerEditorToolbar(controller: editor, imagesDisabled: isPublishing) { showPhotoPicker = true }
        }
        .centeredColumn(maxWidth: UIDevice.current.userInterfaceIdiom == .pad ? LayoutMetrics.writeSheetSize.width : nil)
        .background(Palette.background)
        .toolbar(.hidden, for: .navigationBar)
        .swipeRightToDismissSheet(enabled: !isPublishing && !showPreview && !showMentions)
        .onAppear(perform: loadDraft)
        .onDisappear(perform: saveNow)
        .onChange(of: editor.revision) { _, _ in scheduleSave() }
        .onChange(of: editor.settings) { _, _ in scheduleSave() }
        .onChange(of: editor.failedCount) { old, new in
            if new > old { showUploadFailure = true }
        }
        .photosPicker(isPresented: $showPhotoPicker, selection: $picks, maxSelectionCount: 9, matching: .images)
        .onChange(of: picks) { _, new in
            guard !new.isEmpty else { return }
            let selection = new
            picks = []
            Task { await insert(selection) }
        }
        .task { existingAnswerID = try? await zhihu.myAnswerID(questionID: questionID) }
        .task {
            guard let detail = try? await zhihu.question(id: questionID) else { return }
            questionDescription = ZhihuMapper.formattedPlain(detail.detailHTML)
        }
        .sheet(isPresented: $showPreview) {
            AnswerPreviewView(title: questionTitle, html: editor.html)
                .environment(settings)
        }
        .sheet(isPresented: $showMentions, onDismiss: {
            // After a pick the mention is already inserted; otherwise the remembered selection is dropped.
            editor.cancelExternalInput()
            editor.focus()
        }) {
            MentionPickerView { person in editor.insertMention(person) }
                .environment(settings)
        }
        .alert("添加链接", isPresented: $showLinkAlert) {
            TextField("链接标题", text: $linkTitle)
            TextField("https://", text: $linkURL)
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Button("取消", role: .cancel) {
                editor.cancelExternalInput()
                editor.focus()
            }
            Button("添加") { addLink() }
        }
        .confirmationDialog("发布这个回答？", isPresented: $confirmPublish, titleVisibility: .visible) {
            Button("发布") { Task { await publish() } }
            Button("取消", role: .cancel) {}
        }
        .alert(alertTitle, isPresented: Binding(get: { alertMessage != nil }, set: { if !$0 { alertMessage = nil } })) {
            Button("好", role: .cancel) {}
        } message: {
            Text(alertMessage ?? "")
        }
        // The buttons act on the pictures marked failed in the text when tapped, so dismissing the alert
        // can't lose them.
        .alert("图片上传失败", isPresented: $showUploadFailure) {
            Button("重试") { retryUploads() }
            Button("移除图片", role: .destructive) { editor.removeFailedImages() }
            Button("取消", role: .cancel) {}
        } message: {
            Text(editor.failedCount > 1 ? "有 \(editor.failedCount) 张图片没能上传。" : "这张图片没能上传。")
        }
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 8) {
            Button("取消") { dismiss() }
                .font(Typo.sans(15))
                .foregroundStyle(Palette.ink)
                .frame(minWidth: 44, minHeight: 44)
                .buttonStyle(.plain)
                .accessibilityHint("草稿会保留")
            Spacer()
            HStack(spacing: 8) {
                Button { showPreview = true } label: {
                    Text("预览")
                        .font(Typo.sans(14, weight: .medium))
                        .foregroundStyle(editor.isEmpty ? Palette.secondary : Palette.ink)
                        .frame(width: 56, height: 30)
                        .background(Palette.chip, in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(editor.isEmpty)
                Button { confirmPublish = true } label: {
                    Group {
                        if isPublishing {
                            ProgressView().controlSize(.small).tint(Palette.onBlue)
                        } else {
                            Text("发布")
                        }
                    }
                    .font(Typo.sans(14, weight: .semibold))
                    .foregroundStyle(Palette.onBlue)
                    .frame(width: 56, height: 30)
                    .background(Palette.blue.opacity(canPublish || isPublishing ? 1 : 0.35), in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(!canPublish)
            }
        }
        .overlay {
            Text("写回答")
                .font(Typo.title(1, weight: .bold))
                .foregroundStyle(Palette.ink)
                .allowsHitTesting(false)
        }
        .padding(.leading, 8)
        .padding(.trailing, Metrics.gutter)
        .frame(height: 50)
    }

    private var questionHeader: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(questionTitle)
                .font(Typo.title(1, weight: .bold))
                .foregroundStyle(Palette.ink)
                .lineLimit(3)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            if !questionDescription.isEmpty {
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) { descriptionExpanded.toggle() }
                } label: {
                    HStack(spacing: 3) {
                        Text("问题描述")
                        Image(systemName: "chevron.down")
                            .font(.system(size: 10, weight: .semibold))
                            .rotationEffect(.degrees(descriptionExpanded ? 180 : 0))
                    }
                    .font(Typo.sans(13))
                    .foregroundStyle(Palette.secondary)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityValue(descriptionExpanded ? "已展开" : "已收起")
                if descriptionExpanded {
                    ScrollView {
                        Text(questionDescription)
                            .font(Typo.body(-0.5))
                            .foregroundStyle(Palette.body)
                            .lineSpacing(3)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)
                    }
                    .frame(maxHeight: 180)
                    .fixedSize(horizontal: false, vertical: true)
                }
            }
            if let existingAnswerID { existingBanner(existingAnswerID) }
        }
        .padding(.horizontal, Metrics.gutter + 2)
        .padding(.top, 4)
        .padding(.bottom, 12)
    }

    private func existingBanner(_ answerID: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "info.circle").foregroundStyle(Palette.blueText)
            Text("你已经回答过这个问题，知乎不允许再发一个新回答。")
                .font(Typo.sans(13))
                .foregroundStyle(Palette.body)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button("查看") { pushRoute?(.answer(id: answerID)) }
                .font(Typo.sans(13, weight: .semibold))
                .foregroundStyle(Palette.blueText)
        }
        .padding(12)
        .background(Palette.blueTint, in: RoundedRectangle(cornerRadius: 10))
    }

    /// 「12 字 · 草稿 ✓」, plus why publishing isn't possible yet.
    private var status: some View {
        HStack(spacing: 4) {
            if editor.failedCount > 0 {
                Text("有图片上传失败，请删除或重试")
                Text("·")
            } else if editor.uploadingCount > 0 {
                Text("图片上传中…")
                Text("·")
            } else if !session.isLoggedIn {
                Text("登录后才能发布")
                Text("·")
            }
            Text("\(editor.characterCount) 字")
            if !editor.isEmpty {
                Text("·")
                Text("草稿")
                if draftSaved && editor.uploadingCount == 0 {
                    Image(systemName: "checkmark").font(.system(size: 9, weight: .bold))
                }
            }
        }
        .font(Typo.sans(11.5).monospacedDigit())
        .foregroundStyle(Palette.secondary)
        .padding(.horizontal, 8)
        .frame(height: 22)
        .background(Palette.background.opacity(0.92), in: Capsule())
        .padding(.trailing, Metrics.gutter - 4)
        .padding(.bottom, 8)
        .contentShape(Rectangle())
        // With failed pictures, tapping the status offers 重试 / 移除 again.
        .onTapGesture { if editor.failedCount > 0 { showUploadFailure = true } }
        .allowsHitTesting(editor.failedCount > 0)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(editor.failedCount > 0 ? .isButton : [])
    }

    // MARK: Draft

    private func loadDraft() {
        guard !loaded else { return }
        loaded = true
        editor.onRequestMention = { showMentions = true }
        editor.onRequestLink = { selected in
            linkTitle = selected
            linkURL = ""
            showLinkAlert = true
        }
        // The editor saves the draft itself, so an upload finishing after the screen closed still reaches it.
        editor.draftQuestionID = questionID
        editor.draftAccount = session.me?.id
        if let draft = AnswerDraft.load(questionID: questionID, account: editor.draftAccount) {
            editor.settings = draft.settings
            editor.load(html: draft.html)
        } else {
            DispatchQueue.main.async { editor.focus() }
        }
        draftSaved = true
    }

    private func scheduleSave() {
        guard loaded, !published else { return }
        draftSaved = false
        saveTask?.cancel()
        saveTask = Task {
            try? await Task.sleep(for: .milliseconds(1500))
            guard !Task.isCancelled else { return }
            saveNow()
        }
    }

    private func saveNow() {
        guard loaded, !published else { return }
        saveTask?.cancel()
        editor.saveDraft()
        draftSaved = true
    }

    // MARK: Links

    private func addLink() {
        var text = linkURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.isEmpty, !text.contains("://") { text = "https://" + text }
        guard let url = URL(string: text), let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme), url.host != nil else {
            editor.cancelExternalInput()
            alertTitle = "链接地址无效"
            alertMessage = "请输入以 http:// 或 https:// 开头的网址。"
            editor.focus()
            return
        }
        editor.insertLink(title: linkTitle, url: url)
    }

    // MARK: Images

    private func insert(_ selection: [PhotosPickerItem]) async {
        for pick in selection {
            guard let data = try? await pick.loadTransferable(type: Data.self) else { continue }
            // Decoding and re-encoding a large photo takes long and much memory: keep it off the main thread.
            guard let prepared = await Task.detached(priority: .userInitiated, operation: { EditorImage.prepare(data) }).value
            else { continue }
            let attachment = editor.insertImage(preview: prepared.preview, jpeg: prepared.jpeg,
                                                width: prepared.width, height: prepared.height)
            upload(attachment)
        }
        editor.focus()
    }

    /// Captures the editor and the service rather than the view, so an upload that finishes after the screen
    /// closed still lands in the draft (`finishUpload` saves it).
    private func upload(_ attachment: AnswerImageAttachment) {
        guard let jpeg = attachment.jpeg else {
            editor.failUpload(attachment)
            return
        }
        let width = Int(attachment.pixelSize.width)
        let height = Int(attachment.pixelSize.height)
        let editor = editor
        let zhihu = zhihu
        Task {
            do {
                let uploaded = try await zhihu.uploadImage(jpeg: jpeg, width: width, height: height)
                editor.finishUpload(attachment, with: uploaded)
            } catch {
                editor.failUpload(attachment)
            }
        }
    }

    private func retryUploads() {
        for attachment in editor.prepareFailedImagesForRetry() {
            upload(attachment)
        }
    }

    // MARK: Publish

    private func publish() async {
        guard canPublish else { return }
        guard session.isLoggedIn else { showPublishError("登录知乎账号后才能发布回答。"); return }
        saveNow()
        isPublishing = true
        defer { isPublishing = false }
        do {
            let id = try await zhihu.publishAnswer(questionID: questionID, html: editor.html, settings: editor.settings)
            // Any answer that comes back was published, even when its id couldn't be read ("").
            published = true
            editor.isPublished = true
            saveTask?.cancel()
            AnswerDraft.clear(questionID: questionID, account: editor.draftAccount)
            Haptics.success()
            dismiss()
            guard !id.isEmpty else { return }
            let push = pushRoute
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { push?(.answer(id: id)) }
        } catch ZhihuError.notLoggedIn {
            showPublishError("登录知乎账号后才能发布回答。")
        } catch {
            showPublishError(error.userMessage)
        }
    }

    private func showPublishError(_ message: String) {
        Haptics.error()
        alertTitle = "没能发布"
        alertMessage = message
    }
}

/// 预览: the HTML that would be published, rendered by the reader itself.
struct AnswerPreviewView: View {
    var title: String
    var html: String

    @Environment(\.dismiss) private var dismiss
    @Environment(AppSettings.self) private var settings
    @State private var blocks: [ReaderBlock] = []
    @State private var layoutItems: [ReaderLayoutItem] = []
    @State private var revision = 0

    var body: some View {
        let typo = ReaderTypography(settings)
        VStack(spacing: 0) {
            HStack {
                Text("预览")
                    .font(Typo.title(1, weight: .bold))
                    .foregroundStyle(typo.theme.text)
                Spacer()
                Button("完成") { dismiss() }
                    .font(Typo.sans(15, weight: .semibold))
                    .foregroundStyle(typo.theme.accent)
                    .buttonStyle(.plain)
            }
            .padding(.horizontal, Metrics.gutter + 2)
            .frame(height: 50)
            Rectangle().fill(typo.theme.hairline).frame(height: 0.5)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Text(title)
                        .font(typo.font(typo.size + 5, bold: true))
                        .foregroundStyle(typo.theme.text)
                        .lineSpacing(3)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 18)
                        .padding(.top, 16)
                        .padding(.bottom, 14)
                    ReaderBodyView(
                        documentID: "answer-preview-\(html.hashValue)",
                        blocks: blocks,
                        revision: revision,
                        layoutItems: layoutItems,
                        onOpenImage: { _ in }
                    )
                    .equatable()
                }
                .padding(.bottom, 40)
            }
        }
        .background(typo.theme.background)
        .swipeRightToDismissSheet()
        .task(id: html) {
            let parsed = await Task.detached(priority: .userInitiated) {
                let b = ReaderHTMLParser.parse(html)
                return (b, ReaderLayoutItem.items(for: b))
            }.value
            guard !Task.isCancelled else { return }
            blocks = parsed.0
            layoutItems = parsed.1
            revision &+= 1
        }
    }
}

/// Photos are re-encoded as JPEG (≤ 2560px on the long side), which also strips location metadata. ImageIO
/// decodes straight to the target size, so a large photo is never decoded at full resolution; call off the
/// main thread.
enum EditorImage {
    /// Long side of the uploaded JPEG.
    static let uploadPixelSize = 2560
    /// Long side of the bitmap the editor draws (about the screen's width in pixels).
    static let previewPixelSize = 1200

    struct Prepared: @unchecked Sendable {
        var preview: UIImage
        var jpeg: Data
        var width: Int
        var height: Int
    }

    static func prepare(_ data: Data) -> Prepared? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let full = thumbnail(source, maxPixelSize: uploadPixelSize),
              let jpeg = UIImage(cgImage: full).jpegData(compressionQuality: 0.86)
        else { return nil }
        let preview = thumbnail(source, maxPixelSize: previewPixelSize).map { UIImage(cgImage: $0) } ?? UIImage(cgImage: full)
        return Prepared(preview: preview, jpeg: jpeg, width: full.width, height: full.height)
    }

    /// `data` decoded to at most `maxPixelSize` on the long side (orientation applied).
    static func downsample(_ data: Data, maxPixelSize: Int) -> UIImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = thumbnail(source, maxPixelSize: maxPixelSize)
        else { return nil }
        return UIImage(cgImage: image)
    }

    private static func thumbnail(_ source: CGImageSource, maxPixelSize: Int) -> CGImage? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }
}
