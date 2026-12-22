import SwiftUI

struct QuestionView: View {
    var questionID: String
    @Environment(\.zhihu) private var zhihu

    var body: some View {
        QuestionContent(questionID: questionID, zhihu: zhihu)
            .id(questionID)
    }
}

/// Chips of topics, tap → topic page. Also used by the Pin page.
struct QuestionTopicChips: View {
    var topics: [TopicRef]

    var body: some View {
        if !topics.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(topics) { topic in
                        NavigationLink(value: Route.topic(id: topic.id)) {
                            Text(topic.name)
                                .font(.system(size: 11))
                                .foregroundStyle(Palette.blueText)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 2)
                                .background(Palette.blueTint, in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }
}

private enum QuestionFormat {
    static func grouped(_ n: Int) -> String { CountFormat.string(n) }
    static func wan(_ n: Int) -> String { CountFormat.string(n) }
}

private struct QuestionContent: View {
    let questionID: String
    let zhihu: any ZhihuService

    @State private var detail: QuestionDetail?
    @State private var detailError: Error?
    @State private var loader: PagedLoader<AnswerSummary>
    @State private var sort: AnswerSort = .default
    @State private var descriptionExpanded = false
    /// `detail.detailHTML` parsed with paragraph breaks and links, computed once when the detail loads.
    @State private var descriptionText = ""
    @State private var descriptionLinks: [CommentLink] = []
    @State private var isFollowing = false
    @State private var followBusy = false
    @Environment(AppSettings.self) private var settings
    @Environment(\.layoutMetrics) private var layoutMetrics
    @Environment(\.openDetail) private var openDetail
    @Environment(\.pushRoute) private var pushRoute
    @Environment(\.selectedDetailRoute) private var selectedDetailRoute
    @Environment(\.openPadWriteAnswer) private var openPadWriteAnswer

    private var shareURL: URL { URL(string: "https://www.zhihu.com/question/\(questionID)")! }

    init(questionID: String, zhihu: any ZhihuService) {
        self.questionID = questionID
        self.zhihu = zhihu
        _loader = State(initialValue: PagedLoader { next in
            try await zhihu.questionAnswers(questionID: questionID, sort: .default, next: next)
        })
    }

    var body: some View {
        let scrollKey = sort == .default ? "question.\(questionID)" : "question.\(questionID).\(sort.rawValue)"
        let protectedTopIDs = Set(loader.items.prefix(2).map(\.id))
        return ScrollView {
            // The sort bar scrolls with the list: pinned, it stacked under the translucent
            // navigation bar's buttons and looked like overlapping layers.
            LazyVStack(spacing: 0) {
                VStack(spacing: 0) {
                    headerBlock
                    Rectangle().fill(Palette.groupedBackground).frame(height: 6)
                }
                .id(homeTopAnchor)
                Section {
                    answersBlock
                } header: {
                    sortBar
                }
            }
            .scrollTargetLayout()
            .centeredColumn(maxWidth: (layoutMetrics.mode == .mediumPortrait && openDetail == nil) ? LayoutMetrics.portraitContentMaxWidth : nil)
        }
        .background(Palette.background)
        .refreshable { await reload() }
        .rememberingScrollPosition(key: scrollKey, protectedTopIDs: protectedTopIDs, load: {
            async let d: Void = loadDetail()
            async let a: Void = loader.loadFirst()
            _ = await (d, a)
            seedFirstAnswerIfNeeded()
        }, ensure: { await loader.loadUntil(id: $0) })
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                ShareLink(item: shareURL) { Image(systemName: "square.and.arrow.up") }
                    .accessibilityLabel("分享")
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button {
                        ZhihuAppOpener.open(ref: ContentRef(kind: .question, id: questionID), fallbackURL: shareURL)
                    } label: { Label("在知乎 App 中打开", systemImage: "arrow.up.right.square") }
                    Button { UIApplication.shared.open(shareURL) } label: { Label("在浏览器中打开", systemImage: "safari") }
                    Button { LinkCopy.copy(shareURL) } label: { Label("复制链接", systemImage: "link") }
                } label: { Image(systemName: "ellipsis") }
                .accessibilityLabel("更多")
            }
        }
    }

    // MARK: Header

    @ViewBuilder
    private var headerBlock: some View {
        if let detail {
            VStack(alignment: .leading, spacing: 10) {
                QuestionTopicChips(topics: detail.topics)
                Text(detail.title)
                    .font(Typo.title(3))
                    .foregroundStyle(Palette.ink)
                    .lineSpacing(3)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
                descriptionBlock(detail)
                Text("\(QuestionFormat.grouped(detail.followerCount)) 人关注 · \(QuestionFormat.grouped(detail.answerCount)) 个回答 · \(QuestionFormat.wan(detail.visitCount)) 次浏览")
                    .font(Typo.meta)
                    .foregroundStyle(Palette.secondary)
                HStack(spacing: 10) {
                    Button { Task { await toggleFollow() } } label: {
                        Text(isFollowing ? "已关注" : "关注问题")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(isFollowing ? Palette.blue : Palette.onBlue)
                            .frame(maxWidth: .infinity)
                            .frame(height: 34)
                            .background(isFollowing ? Color.clear : Palette.blue, in: RoundedRectangle(cornerRadius: 8))
                            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Palette.blue, lineWidth: isFollowing ? 1 : 0))
                    }
                    .disabled(followBusy)
                    if let openPadWriteAnswer {
                        Button { openPadWriteAnswer(questionID, detail.title) } label: {
                            Text("写回答")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(Palette.ink)
                                .frame(maxWidth: .infinity)
                                .frame(height: 34)
                                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Palette.outline, lineWidth: 1))
                        }
                    } else {
                        NavigationLink(value: Route.writeAnswer(questionID: questionID, title: detail.title)) {
                            Text("写回答")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(Palette.ink)
                                .frame(maxWidth: .infinity)
                                .frame(height: 34)
                                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Palette.outline, lineWidth: 1))
                        }
                    }
                }
                .buttonStyle(.plain)
                .padding(.top, 2)
            }
            .padding(.horizontal, Metrics.gutter)
            .padding(.top, 8)
            .padding(.bottom, 14)
        } else if let detailError {
            StateMessage(error: detailError, title: "问题加载失败") {
                Task { await loadDetail() }
            }
            .frame(height: 220)
        } else {
            ProgressView().frame(maxWidth: .infinity).frame(height: 160)
        }
    }

    @ViewBuilder
    private func descriptionBlock(_ detail: QuestionDetail) -> some View {
        let text = descriptionText
        if !text.isEmpty {
            let collapsible = text.count > 60 || text.contains("\n")
            let bodySize = settings.listBodySize + 1.5
            VStack(alignment: .leading, spacing: 2) {
                SelectableRichTextView(
                    text: text,
                    links: descriptionLinks,
                    font: FontManager.shared.uiFont(settings.listBodyFont, size: bodySize),
                    textColor: UIColor(Palette.body),
                    accentColor: UIColor(Palette.blue),
                    lineSpacing: 3,
                    paragraphSpacing: max(6, round(bodySize * 0.55)),
                    singleBreakParagraphSpacing: max(4, round(bodySize * 0.35)),
                    lineLimit: descriptionExpanded ? 0 : 3,
                    rendersEmojis: false,
                    onOpenURL: { openLink($0) }
                )
                .frame(maxWidth: .infinity, alignment: .leading)
                if collapsible {
                    Button(descriptionExpanded ? "收起" : "展开") {
                        withAnimation(.easeInOut(duration: 0.2)) { descriptionExpanded.toggle() }
                    }
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(Palette.blueText)
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: Sort bar + answers

    private var sortBar: some View {
        HStack {
            Text("\(QuestionFormat.grouped(detail?.answerCount ?? 0)) 个回答")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Palette.ink)
            Spacer()
            Menu {
                Picker("排序", selection: Binding(get: { sort }, set: { changeSort($0) })) {
                    ForEach(AnswerSort.allCases, id: \.self) { Text($0.label).tag($0) }
                }
            } label: {
                HStack(spacing: 3) {
                    Text(sort.label)
                    Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold))
                }
                .font(.system(size: 12))
                .foregroundStyle(Palette.secondary)
                .frame(height: 30)
            }
        }
        .padding(.horizontal, Metrics.gutter)
        .frame(height: 40)
        .background(Palette.background)
        .overlay(alignment: .bottom) { Rectangle().fill(Palette.hairline).frame(height: 0.5) }
    }

    @ViewBuilder
    private var answersBlock: some View {
        if loader.items.isEmpty {
            Group {
                if let error = loader.error {
                    StateMessage(error: error, title: "回答加载失败") {
                        Task { await loader.refresh() }
                    }
                } else if loader.isEnd {
                    StateMessage(title: "还没有回答")
                } else {
                    LibraryEmptyContinuation(loader: loader)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 240)
        } else {
            ForEach(loader.items) { answer in
                HomeRowLink(route: .answer(id: answer.id)) {
                    QuestionAnswerRow(answer: answer, showsThumb: settings.showThumbnails)
                }
                .onAppear { loader.loadMoreIfNeeded(after: answer) }
            }
            PagingFooter(loader: loader)
        }
    }

    // MARK: Actions

    private func changeSort(_ new: AnswerSort) {
        guard new != sort else { return }
        sort = new
        Task {
            await loader.reset { next in
                try await zhihu.questionAnswers(questionID: questionID, sort: new, next: next)
            }
        }
    }

    private func loadDetail() async {
        do {
            let firstLoad = detail == nil
            let d = try await zhihu.question(id: questionID)
            let parsed = ZhihuMapper.richTextBody(d.detailHTML, preserveParagraphs: true)
            descriptionText = parsed.text
            descriptionLinks = parsed.links
            detail = d
            if firstLoad { Task { await zhihu.addReadHistory(ContentRef(kind: .question, id: questionID)) } }
            if firstLoad { LocalHistoryStore.shared.recordQuestion(d) }
            isFollowing = d.isFollowing
            detailError = nil
        } catch is CancellationError {
        } catch {
            if detail == nil { detailError = error }
        }
    }

    private func seedFirstAnswerIfNeeded() {
        guard layoutMetrics.mode == .wideLandscape,
              let openDetail,
              let first = loader.items.first
        else { return }
        let alreadyShowingQuestionAnswer = loader.items.contains { Route.answer(id: $0.id) == selectedDetailRoute }
        if !alreadyShowingQuestionAnswer {
            openDetail(.answer(id: first.id))
        }
    }

    private func openLink(_ url: URL) {
        guard LinkOpener.isWebURL(url) else { return }
        if let route = ReaderLinkRouter.route(for: url) {
            if let openDetail {
                openDetail(route)
            } else if let pushRoute {
                pushRoute(route)
            } else {
                LinkOpener.open(url, mode: AppSettings.shared.linkOpenMode)
            }
        } else {
            LinkOpener.open(url, mode: AppSettings.shared.linkOpenMode)
        }
    }

    private func reload() async {
        async let d: Void = loadDetail()
        async let a: Void = loader.refresh()
        _ = await (d, a)
    }

    private func toggleFollow() async {
        guard !followBusy else { return }
        let target = !isFollowing
        followBusy = true
        isFollowing = target
        Haptics.toggle()
        defer { followBusy = false }
        do {
            try await zhihu.followQuestion(id: questionID, follow: target)
        } catch is CancellationError {
            isFollowing = !target
        } catch {
            isFollowing = !target
            ToastCenter.shared.show(error.userMessage, style: .error)
        }
    }
}

private struct QuestionAnswerRow: View {
    let answer: AnswerSummary
    let showsThumb: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            CardAuthorRow(author: answer.author)
            HStack(alignment: .top, spacing: 12) {
                Text(answer.excerpt)
                    .font(Typo.body(1.5))
                    .foregroundStyle(Palette.body)
                    .lineSpacing(3)
                    .lineLimit(3)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if showsThumb, let url = answer.thumbnailURL {
                    ThumbView(url: url, size: Metrics.thumb)
                }
            }
            HStack(spacing: 10) {
                if answer.voteCount > 0 { VoteCapsule(count: answer.voteCount) }
                if answer.commentCount > 0 { CommentCount(count: answer.commentCount) }
                Spacer(minLength: 0)
                if let date = answer.createdAt {
                    Text(date.relativeZh).lineLimit(1).fixedSize()
                }
            }
            .font(CardStyle.footer)
            .foregroundStyle(Palette.secondary)
            .frame(minHeight: 20)
        }
        .padding(.top, 13)
        .padding(.bottom, 12)
        .contentShape(Rectangle())
    }
}
