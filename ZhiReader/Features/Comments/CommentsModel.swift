import SwiftUI

/// What is left of a draft after `sent` was posted successfully while the user may have kept typing.
enum CommentDraftRule {
    /// Equal text: nothing is left. The draft still starts with the sent text: only that prefix goes.
    /// Anything else (the user edited what was sent): leave it alone.
    static func remainder(current: String, sent: String) -> String {
        if current == sent { return "" }
        if !sent.isEmpty, current.hasPrefix(sent) { return String(current.dropFirst(sent.count)) }
        return current
    }
}

/// Draft + in-flight send of one content's comment composer. One instance per content for the lifetime of
/// the app (`shared(for:)`), so closing and reopening the composer (or the sheet) shows the same draft,
/// the same "sending" state and the outcome of a send that finished in between.
@MainActor
@Observable
final class CommentComposerModel {
    private static var registry: [ContentRef: CommentComposerModel] = [:]

    /// Drops every draft (logout: drafts must not carry over to the next account).
    static func clearAll() { registry.removeAll() }

    static func shared(for ref: ContentRef) -> CommentComposerModel {
        if let existing = registry[ref] { return existing }
        let model = CommentComposerModel(ref: ref)
        registry[ref] = model
        return model
    }

    let ref: ContentRef
    var draft = ""
    private(set) var isSending = false
    private(set) var errorText: String?
    private var sendTask: Task<Void, Never>?

    private init(ref: ContentRef) { self.ref = ref }

    var canSend: Bool {
        !isSending && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    func clearError() { errorText = nil }

    /// Posts the current draft. `onPosted` runs when it succeeds, even if the composer was closed meanwhile.
    func send(using zhihu: any ZhihuService, onPosted: @escaping (Comment) -> Void) {
        guard canSend else { return }
        isSending = true
        errorText = nil
        let text = draft
        let ref = ref
        sendTask = Task { [self] in
            defer { isSending = false; sendTask = nil }
            do {
                let comment = try await zhihu.postComment(on: ref, text: text)
                draft = CommentDraftRule.remainder(current: draft, sent: text)
                onPosted(comment)
            } catch ZhihuError.notLoggedIn {
                errorText = "登录后才能评论"
            } catch {
                errorText = "发送失败：\(error.userMessage)"
            }
        }
    }
}

/// Optimistic like state of the comments on one screen, shared by the list and the reply page so a like
/// survives lazy rows being recreated. A failed request rolls back and says so in the app-wide toast.
@MainActor
final class CommentLikeStore {
    struct LikeState: Equatable {
        var liked: Bool
        var count: Int
    }

    @MainActor
    @Observable
    fileprivate final class LikeCell {
        var state: LikeState?
    }

    private var cells: [String: LikeCell] = [:]
    private var inFlight: Set<String> = []

    private func cell(for id: String) -> LikeCell {
        if let existing = cells[id] { return existing }
        let created = LikeCell()
        cells[id] = created
        return created
    }

    func state(for comment: Comment) -> LikeState {
        cell(for: comment.id).state ?? LikeState(liked: comment.isLiked, count: comment.likeCount)
    }

    func toggle(_ comment: Comment, using zhihu: any ZhihuService) {
        let id = comment.id
        guard !inFlight.contains(id) else { return }
        let cell = cell(for: id)
        let before = cell.state ?? LikeState(liked: comment.isLiked, count: comment.likeCount)
        let target = !before.liked
        cell.state = LikeState(liked: target, count: Swift.max(0, before.count + (target ? 1 : -1)))
        inFlight.insert(id)
        Task { [self] in
            defer { inFlight.remove(id) }
            do {
                try await zhihu.setCommentLiked(id, liked: target)
            } catch {
                cell.state = before
                if Task.isCancelled || (error as? URLError)?.code == .cancelled { return }
                flash(target ? "点赞失败，请稍后重试" : "取消点赞失败，请稍后重试")
            }
        }
    }

    private func flash(_ message: String) {
        ToastCenter.shared.show(message, style: .error)
    }
}

private struct CommentLikeStoreKey: EnvironmentKey {
    static let defaultValue: CommentLikeStore? = nil
}

extension EnvironmentValues {
    /// Set by the comments screen; rows fall back to a store of their own when it is absent.
    var commentLikes: CommentLikeStore? {
        get { self[CommentLikeStoreKey.self] }
        set { self[CommentLikeStoreKey.self] = newValue }
    }
}

extension View {
    /// Failed likes now go to the app-wide toast (`ToastCenter`, shown by `.toastHost()`); kept so
    /// existing call sites compile.
    func commentLikeToast(_ store: CommentLikeStore?) -> some View {
        self
    }
}
