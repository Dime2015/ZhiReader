import SwiftUI

/// Everything the reader needs about one answer / article / daily story.
struct ReaderDocument {
    var ref: ContentRef
    var title: String
    var questionID: String?
    var author: Author?
    var createdAt: Date?
    var updatedAt: Date?
    var blocks: [ReaderBlock]
    var images: [ReaderImage]
    var minutes: Int
    var voteCount: Int
    var commentCount: Int
    var isVoted: Bool
    var isDownvoted: Bool = false
    var isFavorited: Bool
    /// Set for 盐选 / paid content.
    var paywall: ReaderPaywall?
    var shareURL: URL?
    var heroURL: URL?
    var columnTitle: String?
    /// The (free) 专栏 an article belongs to.
    var columnID: String?
    var ipInfo: String?
    var favoriteCount: Int = 0
    var layoutItems: [ReaderLayoutItem] = []

    var supportsActions: Bool { ref.kind != .daily }
    /// Paid content the account can't read in full yet: `blocks` hold only the free part.
    var isLocked: Bool { paywall?.isLocked == true }
}

struct ReaderPaywall: Equatable {
    var kind: PaidAccess.Kind
    var isLocked: Bool
    /// Column and prices for the unlock card, when Zhihu has a paywall card for it.
    var card: PaidCard?
}

/// Scroll-driven UI state lives in its own object so scrolling only invalidates the
/// tiny views that read it (author chip, bottom bar), never the article body.
@Observable
final class ReaderScrollModel {
    var progress: CGFloat = 0
    /// How far the bar's dock (its slot at the end of the article) still is below where the bar floats,
    /// clamped to `-1...morphDistance + 1` so scrolling far from the end doesn't re-render anything.
    /// `<= 0` means docked: the bar is drawn in the page and scrolls with it.
    private(set) var dockDistance: CGFloat = ReaderScrollModel.morphDistance + 1
    /// False until both the slot and the floating bar have been measured: the floating bar stays hidden
    /// so a short answer (docked from the start) never flashes it for a frame.
    private(set) var isDockMeasured = false
    /// True once the in-article author byline has scrolled under the top bar.
    var authorChipVisible = false

    /// Bottom edge of the byline in content coordinates (set by the header).
    @ObservationIgnored private var bylineBottom: CGFloat = .infinity
    @ObservationIgnored private var lastOffset: CGFloat = 0
    /// Top edges, in screen points, of the dock slot and of the floating bar.
    @ObservationIgnored private var slotMinY: CGFloat = .infinity
    @ObservationIgnored private var floatingMinY: CGFloat = .infinity
    /// Over the last stretch before docking the floating glass bar turns into the inline row.
    static let morphDistance: CGFloat = 28

    var isDocked: Bool = false
    /// 0 while the bar floats away from the dock, 1 once it is docked.
    var dockProgress: CGFloat { Swift.min(1, Swift.max(0, 1 - dockDistance / Self.morphDistance)) }

    func setBylineBottom(_ value: CGFloat) {
        bylineBottom = value
        refreshChip(offset: lastOffset)
    }

    func setDockSlot(minY: CGFloat) {
        slotMinY = minY
        refreshDock()
    }

    func setFloatingBar(minY: CGFloat) {
        floatingMinY = minY
        refreshDock()
    }

    /// One number decides both where the bar is and how it looks, so the floating and the docked
    /// bar can never be on screen together.
    private func refreshDock() {
        let raw = slotMinY.isFinite && floatingMinY.isFinite ? slotMinY - floatingMinY : .infinity
        let clamped = Swift.min(Self.morphDistance + 1, Swift.max(-1, raw))
        if abs(clamped - dockDistance) > 0.25 { dockDistance = clamped }
        let docked = clamped <= 0
        if docked != isDocked { isDocked = docked }
        if raw.isFinite, !isDockMeasured { isDockMeasured = true }
    }

    private func refreshChip(offset: CGFloat) {
        let gone = offset > bylineBottom - 8
        if gone != authorChipVisible { authorChipVisible = gone }
    }

    func update(from old: ReaderScrollMetrics, to new: ReaderScrollMetrics) {
        lastOffset = new.offset
        refreshChip(offset: new.offset)

        let raw = Swift.min(1, Swift.max(0, new.offset / Swift.max(1, new.maxOffset)))
        let quantized = (raw == 0 || raw == 1) ? raw : (raw * 100).rounded() / 100
        if quantized != progress { progress = quantized }
    }

    func reset() {
        progress = 0
        slotMinY = .infinity
        dockDistance = Self.morphDistance + 1
        isDocked = false
        isDockMeasured = false
        authorChipVisible = false
        lastOffset = 0
    }
}

struct ReaderScrollMetrics: Equatable {
    var offset: CGFloat = 0
    var maxOffset: CGFloat = 1
    /// Bottom edge of the visible area in content coordinates.
    var visibleBottom: CGFloat = 0
    var contentBottom: CGFloat = 0
    var viewportHeight: CGFloat = 0
}

/// Who may read paid content in full. Pure, so the rules are unit-tested: the full text only once Zhihu says
/// the account may read it (`has_purchased`, the paywall card's `has_ownership`, or 盐选会员 for `.paid`
/// content — a 付费专栏 needs the column itself).
enum ReaderPaywallGate {
    static func isUnlocked(_ paid: PaidAccess, cardOwnership: Bool?, isVip: Bool) -> Bool {
        if paid.hasPurchased || cardOwnership == true { return true }
        return paid.kind == .paid && isVip
    }

    /// Whether 盐选会员 status could still change the answer (so `/me` is worth asking).
    static func needsVipCheck(_ paid: PaidAccess, cardOwnership: Bool?) -> Bool {
        !isUnlocked(paid, cardOwnership: cardOwnership, isVip: false) && paid.kind == .paid
    }

    /// The HTML the reader shows: `paid_info.content` only when unlocked (and longer than the free part).
    /// Locked content never gets the full text, which Zhihu sends even without access.
    static func readableHTML(content: String, paid: PaidAccess, unlocked: Bool) -> String {
        guard unlocked else { return content }
        return paid.fullHTML.flatMap { $0.count > content.count ? $0 : nil } ?? content
    }
}

/// Result of looking for the answer after the current one.
enum ReaderNextLookup: Equatable {
    case found(AnswerSummary)
    /// The current answer is the last one.
    case last
    /// The current answer wasn't found in the pages scanned (folded, or far down the list).
    case notFound
}

@MainActor
@Observable
final class ReaderViewModel {
    enum Phase { case loading, loaded, failed(String) }

    private(set) var source: ReaderSource
    private(set) var phase: Phase = .loading
    private(set) var document: ReaderDocument?
    /// Bumped whenever a load brings blocks that differ from the ones shown, so the (equatable) body
    /// re-renders after a refresh or a paywall unlock even though the document id is the same.
    private(set) var contentRevision = 0
    private(set) var isLoadingNext = false
    /// Folders this session added the item to. Zhihu has no "folders containing this item" API, so
    /// folders it was already in before opening are unknown (see `wasFavoritedAtLoad`).
    private(set) var collectedFolderIDs: Set<String> = []
    /// Zhihu's `is_favorited` when the document was loaded: already in some folder (not known which).
    private(set) var wasFavoritedAtLoad = false
    private(set) var followBusy = false
    var toast: String? {
        // The toast is drawn by ReaderView; VoiceOver users hear it too.
        didSet {
            if let toast, toast != oldValue, !toast.isEmpty {
                AccessibilityNotification.Announcement(toast).post()
            }
        }
    }

    /// The answer after the current one, once known (`.unknown` while it is being looked up).
    enum NextAnswerState: Equatable {
        case unknown
        case none
        case failed
        case available(AnswerSummary)
    }
    enum TopCommentsState: Equatable {
        case idle
        case loading
        case loaded([Comment])
        case failed
    }
    private(set) var nextState: NextAnswerState = .unknown
    private(set) var topCommentsState: TopCommentsState = .idle
    /// Number of answers to the current answer's question, when the lookup succeeded.
    private(set) var answerTotal: Int?
    /// The answer's question: "248 个回答 · 405 个关注" under the title (nil until loaded).
    private(set) var questionStats: (answers: Int, followers: Int)?
    /// Profiles of authors seen so far, by url token (follower / 获赞 counts in the header).
    private(set) var authorProfiles: [String: Person] = [:]
    /// Whether the signed-in user follows each author seen so far, by url token. Absent = unknown.
    private(set) var followed: [String: Bool] = [:]
    private var auxiliaryTask: Task<Void, Never>?

    /// Picks up to `limit` top-voted root comments, preserving server order on ties.
    nonisolated static func selectTopComments(_ items: [Comment], limit: Int = 3) -> [Comment] {
        guard limit > 0 else { return [] }
        return Array(
            items.enumerated()
                .sorted { lhs, rhs in
                    if lhs.element.likeCount != rhs.element.likeCount {
                        return lhs.element.likeCount > rhs.element.likeCount
                    }
                    return lhs.offset < rhs.offset
                }
                .prefix(limit)
                .map(\.element)
        )
    }

    private var isVoting = false
    /// Incremented when a load starts or a next answer is committed: a reload result that arrives
    /// after that is stale and dropped.
    private var loadGeneration = 0
    /// Incremented whenever `document` is replaced by a load (so a failed vote knows whether its
    /// optimistic change is still what is shown).
    private var documentStamp = 0
    /// The document whose open was recorded (history + cloud report): only once per document.
    private var openedRef: ContentRef?
    // Answer paging for "下一个回答".
    private var answerQuestionID: String?
    private var answerList: [AnswerSummary] = []
    private var answerNext: URL?
    private var answerEnd = false
    /// One lookup at a time per answer: the prefetch and a tap share it instead of both paging.
    private var nextLookup: (key: String, maxPages: Int, task: Task<ReaderNextLookup, Error>)?

    init(source: ReaderSource) {
        self.source = source
    }

    /// Cancels auxiliary background lookups (top comments, follow state, next-answer prefetch) on leave.
    func cancelPending() {
        auxiliaryTask?.cancel()
        auxiliaryTask = nil
        nextLookup?.task.cancel()
        nextLookup = nil
    }

    // MARK: Loading

    func loadIfNeeded(_ zhihu: any ZhihuService) async {
        guard document == nil else { return }
        await reload(zhihu)
    }

    /// Loads (or refreshes) the current source. While a document is shown it stays on screen: a failed
    /// refresh only shows a toast. `refreshAccess` re-asks `/me` for 盐选会员 status (after the purchase
    /// sheet or the Zhihu App), so an unlock — or an expiry — is seen.
    func reload(_ zhihu: any ZhihuService, refreshAccess: Bool = false) async {
        let previousPhase = phase
        let requested = source
        loadGeneration += 1
        let generation = loadGeneration
        phase = .loading
        do {
            let loaded = try await Self.fetch(requested, zhihu, refreshVip: refreshAccess)
            guard generation == loadGeneration, source == requested else { return }
            commit(loaded, zhihu)
        } catch {
            guard generation == loadGeneration else { return }
            if Self.isCancellation(error) {
                phase = previousPhase
            } else if document != nil {
                phase = .loaded
                toast = "刷新失败：\(error.userMessage)"
            } else {
                phase = .failed(error.userMessage)
            }
        }
    }

    private static func isCancellation(_ error: Error) -> Bool {
        if error is CancellationError { return true }
        if let urlError = error as? URLError, urlError.code == .cancelled { return true }
        return false
    }

    /// Shows a freshly loaded document. A refresh of the same document keeps the open record and
    /// re-reads the follow state; a different document is recorded as opened.
    private func commit(_ loaded: ReaderDocument, _ zhihu: any ZhihuService, animated: Bool = false) {
        let isRefresh = document?.ref == loaded.ref
        if document?.ref != loaded.ref || document?.blocks != loaded.blocks { contentRevision += 1 }
        documentStamp += 1
        let apply = {
            self.document = loaded
            self.collectedFolderIDs = []
            self.wasFavoritedAtLoad = loaded.isFavorited
            self.phase = .loaded
        }
        if animated {
            withAnimation(.easeInOut(duration: 0.25), apply)
        } else {
            apply()
        }
        if openedRef != loaded.ref {
            openedRef = loaded.ref
            didOpen(loaded, zhihu)
        }
        loadAuxiliary(for: loaded, refreshFollow: isRefresh, zhihu)
    }

    private func didOpen(_ doc: ReaderDocument, _ zhihu: any ZhihuService) {
        let ref = doc.ref
        Task { await zhihu.addReadHistory(ref) }
        LocalHistoryStore.shared.record(HistoryItem(
            ref: doc.ref,
            title: doc.title,
            authorName: doc.author?.name ?? "知乎日报",
            readAt: Date(),
            excerpt: LocalHistoryStore.excerpt(of: doc.blocks),
            thumbnailURL: doc.images.first?.url ?? doc.heroURL,
            voteCount: doc.supportsActions ? doc.voteCount : nil,
            commentCount: doc.supportsActions ? doc.commentCount : nil,
            blockCount: doc.isLocked || doc.blocks.isEmpty ? nil : doc.blocks.count
        ))
    }

    private static func fetch(_ source: ReaderSource, _ zhihu: any ZhihuService, refreshVip: Bool = false) async throws -> ReaderDocument {
        let html: String
        var doc: ReaderDocument
        switch source {
        case .answer(let id):
            let a = try await zhihu.answer(id: id)
            let readable = await Self.readable(a.contentHTML, a.paid, ContentRef(kind: .answer, id: a.id), zhihu, refreshVip: refreshVip)
            html = readable.html
            doc = ReaderDocument(
                ref: ContentRef(kind: .answer, id: a.id), title: a.questionTitle, questionID: a.questionID,
                author: a.author, createdAt: a.createdAt, updatedAt: a.updatedAt, blocks: [], images: [], minutes: 1,
                voteCount: a.voteCount, commentCount: a.commentCount, isVoted: a.isVoted, isDownvoted: a.isDownvoted, isFavorited: a.isFavorited,
                paywall: readable.paywall, shareURL: URL(string: "https://www.zhihu.com/question/\(a.questionID)/answer/\(a.id)"), ipInfo: a.ipInfo,
                favoriteCount: a.favoriteCount
            )
        case .article(let id):
            let a = try await zhihu.article(id: id)
            let readable = await Self.readable(a.contentHTML, a.paid, ContentRef(kind: .article, id: a.id), zhihu, refreshVip: refreshVip)
            html = readable.html
            doc = ReaderDocument(
                ref: ContentRef(kind: .article, id: a.id), title: a.title, questionID: nil,
                author: a.author, createdAt: a.createdAt, updatedAt: a.updatedAt, blocks: [], images: [], minutes: 1,
                voteCount: a.voteCount, commentCount: a.commentCount, isVoted: a.isVoted, isFavorited: a.isFavorited,
                paywall: readable.paywall, shareURL: URL(string: "https://zhuanlan.zhihu.com/p/\(a.id)"), columnTitle: a.columnTitle, columnID: a.columnID, ipInfo: a.ipInfo,
                favoriteCount: a.favoriteCount
            )
        case .daily(let id):
            let d = try await zhihu.dailyStory(id: id)
            html = d.bodyHTML
            doc = ReaderDocument(
                ref: ContentRef(kind: .daily, id: d.id), title: d.title, questionID: nil, author: nil,
                createdAt: nil, updatedAt: nil, blocks: [], images: [], minutes: 1,
                voteCount: 0, commentCount: 0, isVoted: false, isFavorited: false,
                shareURL: d.shareURL ?? URL(string: "https://daily.zhihu.com/story/\(d.id)"), heroURL: d.imageURL
            )
        }
        let parsed = await Task.detached(priority: .userInitiated) {
            let blocks = ReaderHTMLParser.parse(html)
            let layoutItems = ReaderLayoutItem.items(for: blocks)
            return (blocks, layoutItems)
        }.value
        doc.blocks = parsed.0
        doc.layoutItems = parsed.1
        doc.images = parsed.0.readerImages
        doc.minutes = parsed.0.readingMinutes
        return doc
    }

    /// What the reader may show of paid content (rules in `ReaderPaywallGate`). `paid_info.content`
    /// carries the full text even without access; using it then would get around the paywall, so it isn't.
    private static func readable(_ content: String, _ paid: PaidAccess?, _ ref: ContentRef, _ zhihu: any ZhihuService,
                                 refreshVip: Bool) async -> (html: String, paywall: ReaderPaywall?) {
        guard let paid else { return (content, nil) }
        var card: PaidCard?
        // Also fetched once purchased: it carries the column shown above and below the text.
        if !paid.hasPurchased || paid.kind == .paidColumn { card = try? await zhihu.paidCard(for: ref) }
        let ownership = card?.hasOwnership
        var vip = false
        if ReaderPaywallGate.needsVipCheck(paid, cardOwnership: ownership) { vip = await isVip(zhihu, refresh: refreshVip) }
        let unlocked = ReaderPaywallGate.isUnlocked(paid, cardOwnership: ownership, isVip: vip)
        let html = ReaderPaywallGate.readableHTML(content: content, paid: paid, unlocked: unlocked)
        return (html, ReaderPaywall(kind: paid.kind, isLocked: !unlocked, card: card))
    }

    /// 盐选会员 status from `/me` (loaded once per session; `refresh` re-asks, e.g. after the purchase
    /// sheet closes). A failed refresh falls back to the last known status.
    static func isVip(_ zhihu: any ZhihuService, refresh: Bool = false) async -> Bool {
        let session = ZhihuSession.shared
        let (loggedIn, cached) = await MainActor.run { (session.isLoggedIn, session.me?.isVip) }
        guard loggedIn else { return false }
        if !refresh, let cached { return cached }
        if let me = try? await zhihu.me(), let vip = me.isVip { return vip }
        return cached ?? false
    }

    // MARK: Vote

    /// After a comment was posted: bump the count (and confirm, unless the comment sheet shows it).
    func commentPosted(_ posted: Comment? = nil, showToast: Bool = true) {
        document?.commentCount += 1
        if let posted {
            switch topCommentsState {
            case .loaded(var items):
                if !items.contains(where: { $0.id == posted.id }), items.count < 3 {
                    items.append(posted)
                    topCommentsState = .loaded(Self.selectTopComments(items, limit: 3))
                }
            case .idle, .failed:
                topCommentsState = .loaded([posted])
            case .loading:
                break
            }
        }
        if showToast { toast = "评论已发布" }
    }

    /// Tap on 赞同 (`.up`) or 反对 (`.down`). Tapping the active state again clears it.
    /// Optimistic; rolled back if the request fails. A second tap while one is in flight is ignored.
    func vote(_ tapped: VoteValue, _ zhihu: any ZhihuService) async {
        guard let before = document, before.supportsActions, !isVoting else { return }
        if tapped == .down && before.ref.kind != .answer { return }
        let current: VoteValue = before.isVoted ? .up : (before.isDownvoted ? .down : .neutral)
        let target: VoteValue = current == tapped ? .neutral : tapped
        isVoting = true
        Haptics.toggle()
        defer { isVoting = false }
        let ref = before.ref
        var after = before
        after.isVoted = target == .up
        after.isDownvoted = target == .down
        if current == .up { after.voteCount = Swift.max(0, after.voteCount - 1) }
        if target == .up { after.voteCount += 1 }
        let delta = after.voteCount - before.voteCount
        document = after
        let stamp = documentStamp
        do {
            try await zhihu.setVote(ref, target)
        } catch {
            // Undo only this tap. If a refresh replaced the document meanwhile, it already shows
            // Zhihu's state (the vote never went through), so there is nothing to undo.
            if var shown = document, shown.ref == ref, documentStamp == stamp {
                shown.isVoted = before.isVoted
                shown.isDownvoted = before.isDownvoted
                shown.voteCount = Swift.max(0, shown.voteCount - delta)
                document = shown
            }
            if !Self.isCancellation(error) { toast = error.userMessage }
        }
    }

    // MARK: Collections

    func setCollected(_ folder: CollectionFolder, collected: Bool, _ zhihu: any ZhihuService) async {
        guard let ref = document?.ref else { return }
        Haptics.toggle()
        do {
            try await zhihu.setCollected(ref, collectionID: folder.id, collected: collected)
            guard document?.ref == ref else { return }
            if collected { collectedFolderIDs.insert(folder.id) } else { collectedFolderIDs.remove(folder.id) }
            // Folders it was in before opening are unknown: removing it from this session's folders
            // can't make it un-favorited then, and the count only moves for this session's own adds.
            let nowFavorited = wasFavoritedAtLoad || !collectedFolderIDs.isEmpty
            // Read, then write: reading `document` inside its own mutation is an exclusivity violation (crash).
            guard var updated = document else { return }
            if updated.isFavorited != nowFavorited {
                updated.favoriteCount = Swift.max(0, updated.favoriteCount + (nowFavorited ? 1 : -1))
            }
            updated.isFavorited = nowFavorited
            document = updated
        } catch {
            toast = error.userMessage
        }
    }

    // MARK: Author follow & next-answer preview

    /// Looks up what the end-of-article area needs besides the document itself: whether the author is
    /// followed, the top 3 comments, and which answer comes next (with the question's answer count). Failures are silent.
    private func loadAuxiliary(for doc: ReaderDocument, refreshFollow: Bool, _ zhihu: any ZhihuService) {
        auxiliaryTask?.cancel()
        nextState = doc.ref.kind == .answer ? .unknown : .none
        answerTotal = nil
        questionStats = nil
        topCommentsState = (doc.supportsActions && doc.commentCount > 0) ? .loading : .loaded([])
        auxiliaryTask = Task { [weak self] in
            guard let self else { return }
            async let follow: Void = self.loadFollowState(doc.author, force: refreshFollow, zhihu)
            async let topComments: Void = self.loadTopComments(for: doc, zhihu)
            if doc.ref.kind == .answer, let questionID = doc.questionID {
                // The question's counts go to the header as soon as they arrive.
                async let stats: Void = self.loadQuestionStats(questionID, for: doc.ref, zhihu)
                do {
                    let next = try await self.lookUpNextAnswer(after: doc.ref.id, questionID: questionID, maxPages: 2, zhihu)
                    await stats
                    if !Task.isCancelled, self.document?.ref == doc.ref {
                        switch next {
                        case .found(let summary):
                            self.nextState = .available(summary)
                        case .last:
                            self.nextState = .none
                        case .notFound:
                            // Background prefetch stops after 2 pages; keep the control tappable unless full list ended.
                            self.nextState = self.answerEnd ? .none : .failed
                        }
                    }
                } catch {
                    await stats
                    if !Task.isCancelled, self.document?.ref == doc.ref {
                        // Unknown: keep the button so a tap can retry (and explain).
                        self.nextState = .failed
                    }
                }
            }
            await follow
            await topComments
        }
    }

    private func loadTopComments(for doc: ReaderDocument, _ zhihu: any ZhihuService) async {
        guard doc.supportsActions, doc.commentCount > 0 else { return }
        do {
            let page = try await zhihu.comments(for: doc.ref, sort: .score, next: nil)
            guard !Task.isCancelled, self.document?.ref == doc.ref else { return }
            self.topCommentsState = .loaded(Self.selectTopComments(page.items, limit: 3))
        } catch {
            guard !Task.isCancelled, !Self.isCancellation(error), self.document?.ref == doc.ref else { return }
            self.topCommentsState = .failed
        }
    }

    private func loadQuestionStats(_ questionID: String, for ref: ContentRef, _ zhihu: any ZhihuService) async {
        guard let question = try? await zhihu.question(id: questionID),
              !Task.isCancelled, document?.ref == ref else { return }
        answerTotal = question.answerCount
        questionStats = (question.answerCount, question.followerCount)
    }

    /// `force` re-reads it (pull-to-refresh) even when already known.
    private func loadFollowState(_ author: Author?, force: Bool = false, _ zhihu: any ZhihuService) async {
        guard let token = author?.urlToken, !token.isEmpty, force || followed[token] == nil else { return }
        if let person = try? await zhihu.person(urlToken: token) {
            authorProfiles[token] = person
            // A follow tap in flight wins over what the profile said before it.
            if !followBusy { followed[token] = person.isFollowing }
        }
    }

    /// 关注 / 取消关注 the current author. Optimistic; rolled back if the request fails.
    func setFollowing(_ follow: Bool, _ zhihu: any ZhihuService) async {
        guard !followBusy, let token = document?.author?.urlToken, !token.isEmpty, followed[token] != follow else { return }
        followBusy = true
        Haptics.toggle()
        defer { followBusy = false }
        let before = followed[token]
        followed[token] = follow
        do {
            try await zhihu.followPerson(urlToken: token, follow: follow)
        } catch {
            followed[token] = before
            if !Self.isCancellation(error) { toast = error.userMessage }
        }
    }

    // MARK: Next answer

    func nextAnswer(_ zhihu: any ZhihuService) async {
        guard case .answer(let currentID) = source, let questionID = document?.questionID, !isLoadingNext else { return }
        isLoadingNext = true
        defer { isLoadingNext = false }
        do {
            let nextID: String
            switch try await lookUpNextAnswer(after: currentID, questionID: questionID, maxPages: 12, zhihu) {
            case .found(let summary):
                nextID = summary.id
            case .last:
                toast = "已经是最后一个回答了"
                nextState = .none
                return
            case .notFound:
                // The rest of the question stays reachable from 查看问题的全部回答.
                toast = "没有找到下一个回答"
                nextState = .none
                return
            }
            let loaded = try await Self.fetch(.answer(nextID), zhihu)
            guard source == .answer(currentID) else { return }
            // Any reload still in flight is for the previous answer: drop its result.
            loadGeneration += 1
            source = .answer(nextID)
            commit(loaded, zhihu, animated: true)
        } catch let error where Self.isCancellation(error) {
        } catch {
            toast = error.userMessage
        }
    }

    /// The prefetch and a tap on 下一个回答 share one lookup for the same answer (continuing if tap needs more pages).
    private func lookUpNextAnswer(after currentID: String, questionID: String, maxPages: Int = 12, _ zhihu: any ZhihuService) async throws -> ReaderNextLookup {
        let key = "\(questionID)/\(currentID)"
        if let existing = nextLookup, existing.key == key {
            let initial = try await existing.task.value
            if case .notFound = initial, maxPages > existing.maxPages, !answerEnd {
                let continuation = Task {
                    try await self.findNextAnswer(after: currentID, questionID: questionID, maxPages: maxPages - existing.maxPages, zhihu)
                }
                nextLookup = (key, maxPages, continuation)
                defer { if nextLookup?.key == key, nextLookup?.maxPages == maxPages { nextLookup = nil } }
                return try await continuation.value
            }
            return initial
        }
        let task = Task { try await self.findNextAnswer(after: currentID, questionID: questionID, maxPages: maxPages, zhihu) }
        nextLookup = (key, maxPages, task)
        defer { if nextLookup?.key == key, nextLookup?.maxPages == maxPages { nextLookup = nil } }
        return try await task.value
    }

    private func findNextAnswer(after currentID: String, questionID: String, maxPages: Int = 12, _ zhihu: any ZhihuService) async throws -> ReaderNextLookup {
        if answerQuestionID != questionID {
            answerQuestionID = questionID
            answerList = []
            answerNext = nil
            answerEnd = false
        }
        var pages = 0
        while true {
            if let index = answerList.firstIndex(where: { $0.id == currentID }) {
                if index + 1 < answerList.count { return .found(answerList[index + 1]) }
                if answerEnd { return .last }
            }
            if answerEnd || pages >= maxPages {
                // Not in the pages scanned (folded or far down): don't jump to some other answer.
                return answerList.contains(where: { $0.id == currentID }) ? .last : .notFound
            }
            let page = try await zhihu.questionAnswers(questionID: questionID, sort: .default, next: answerNext)
            let known = Set(answerList.map(\.id))
            answerList += page.items.filter { !known.contains($0.id) }
            answerNext = page.next
            answerEnd = page.isEnd || page.next == nil
            pages += 1
        }
    }
}
