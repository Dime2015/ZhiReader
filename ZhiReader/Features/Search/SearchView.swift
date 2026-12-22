import SwiftUI

/// Pushed search screen: recent searches, then typed / sorted / time-filtered results.
struct SearchView: View {
    var isEmbeddedInRail: Bool = false

    var body: some View {
        LibraryEnv { zhihu, settings in SearchContent(service: zhihu, settings: settings, isEmbeddedInRail: isEmbeddedInRail) }
    }
}

/// Last 20 queries, newest first.
enum SearchHistoryStore {
    private static let key = "recentSearches"

    static func load() -> [String] {
        UserDefaults.standard.stringArray(forKey: key) ?? []
    }

    static func add(_ query: String) -> [String] {
        var list = load().filter { $0 != query }
        list.insert(query, at: 0)
        list = Array(list.prefix(20))
        UserDefaults.standard.set(list, forKey: key)
        return list
    }

    static func remove(_ query: String) -> [String] {
        let list = load().filter { $0 != query }
        UserDefaults.standard.set(list, forKey: key)
        return list
    }

    static func clear() {
        UserDefaults.standard.removeObject(forKey: key)
    }
}

private struct SearchContent: View {
    let service: any ZhihuService
    let settings: AppSettings
    let isEmbeddedInRail: Bool

    @Environment(\.dismiss) private var dismiss
    @Environment(\.layoutMetrics) private var layoutMetrics
    @FocusState private var focused: Bool
    @State private var query = ""
    @State private var submitted: String?
    @State private var type: SearchType = .general
    @State private var sort: SearchSort = .default
    @State private var time: SearchTime = .any
    @State private var loader: PagedLoader<SearchResult>?
    @State private var recents: [String] = SearchHistoryStore.load()
    @State private var confirmClearRecents = false
    /// The running first-page load of the current search; replaced (and cancelled) on every new search.
    @State private var searchTask: Task<Void, Never>?

    var body: some View {
        VStack(spacing: 0) {
            searchBar
            if let submitted, let loader {
                SearchTypeBar(selection: $type)
                if type == .general || type == .answer || type == .article {
                    filterChips
                }
                Divider().overlay(Palette.hairline)
                SearchResultsList(loader: loader, query: submitted)
                    .id(ObjectIdentifier(loader))
            } else {
                recentList
            }
        }
        .centeredColumn(maxWidth: layoutMetrics.mode == .mediumPortrait ? LayoutMetrics.portraitContentMaxWidth : nil)
        .background(Palette.background)
        .toolbar(.hidden, for: .navigationBar)
        .task {
            // Focusing while the push transition is still running is dropped; a short delay is enough.
            try? await Task.sleep(for: .milliseconds(120))
            if submitted == nil { focused = true }
        }
        .onChange(of: query) { _, newValue in
            if newValue.isEmpty { searchTask?.cancel(); submitted = nil; loader = nil }
        }
        .onChange(of: type) { _, _ in rerunSearch() }
        .onChange(of: sort) { _, _ in rerunSearch() }
        .onChange(of: time) { _, _ in rerunSearch() }
        .confirmationDialog("清除全部最近搜索？", isPresented: $confirmClearRecents, titleVisibility: .visible) {
            Button("清除", role: .destructive) {
                SearchHistoryStore.clear()
                recents = []
            }
            Button("取消", role: .cancel) {}
        }
    }

    // MARK: Header

    private var searchBar: some View {
        HStack(spacing: 10) {
            HStack(spacing: 7) {
                Image(systemName: "magnifyingglass").font(.system(size: 14)).foregroundStyle(Palette.secondary)
                TextField("搜索知乎", text: $query)
                    .font(.system(size: 14))
                    .focused($focused)
                    .submitLabel(.search)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .onSubmit { submit(query) }
                if !query.isEmpty {
                    Button { query = ""; focused = true } label: {
                        Image(systemName: "xmark.circle.fill").font(.system(size: 14)).foregroundStyle(Palette.tertiary)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                            .padding(.horizontal, -15).padding(.vertical, -4)
                    }
                    .accessibilityLabel("清空")
                }
            }
            .padding(.horizontal, 10)
            .frame(height: 36)
            .background(Palette.chip, in: RoundedRectangle(cornerRadius: 10))
            if !isEmbeddedInRail {
                Button("取消") { dismiss() }
                    .font(.system(size: 14))
                    .foregroundStyle(Palette.ink)
            }
        }
        .padding(.horizontal, Metrics.gutter)
        .padding(.top, 6)
        .padding(.bottom, 8)
    }

    private var filterChips: some View {
        HStack(spacing: 8) {
            Menu {
                Picker("排序", selection: $sort) {
                    ForEach(SearchSort.allCases, id: \.self) { Text($0.label).tag($0) }
                }
            } label: {
                SearchChipLabel(text: "排序：\(sort.label)")
            }
            Menu {
                Picker("时间", selection: $time) {
                    ForEach(SearchTime.allCases, id: \.self) { Text($0.label).tag($0) }
                }
            } label: {
                SearchChipLabel(text: "时间：\(time.label)")
            }
            Spacer()
        }
        .padding(.horizontal, Metrics.gutter)
        // Clear of the tab bar's selection line above, and of the divider below.
        .padding(.top, 12)
        .padding(.bottom, 10)
    }

    // MARK: Recent searches

    @ViewBuilder
    private var recentList: some View {
        if recents.isEmpty {
            Text("搜索问题、回答、用户和话题")
                .font(Typo.meta)
                .foregroundStyle(Palette.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            List {
                HStack {
                    Text("最近搜索").font(.system(size: 11, weight: .semibold)).tracking(1).foregroundStyle(Palette.secondary)
                    Spacer()
                    Button("清除") { confirmClearRecents = true }
                    .font(.system(size: 12))
                    .foregroundStyle(Palette.secondary)
                }
                .contentRow()
                .listRowSeparator(.hidden)
                ForEach(recents, id: \.self) { item in
                    Button {
                        query = item
                        submit(item)
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "clock.arrow.circlepath").font(.system(size: 13)).foregroundStyle(Palette.secondary)
                            Text(item).font(.system(size: 14)).foregroundStyle(Palette.ink)
                            Spacer()
                        }
                        .padding(.vertical, 10)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .contentRow()
                    .swipeActions {
                        Button(role: .destructive) { recents = SearchHistoryStore.remove(item) } label: {
                            Label("删除", systemImage: "trash")
                        }
                    }
                }
            }
            .contentListStyle()
        }
    }

    // MARK: Searching

    private func submit(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        query = trimmed
        recents = SearchHistoryStore.add(trimmed)
        submitted = trimmed
        focused = false
        runSearch()
    }

    /// Type / sort / time changed: if the text field holds a different query than the one searched, search that.
    private func rerunSearch() {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty, trimmed != submitted {
            submit(trimmed)
        } else {
            runSearch()
        }
    }

    private func runSearch() {
        guard let q = submitted else { return }
        searchTask?.cancel()
        let service = service, settings = settings
        let type = type, sort = sort, time = time
        let newLoader = PagedLoader<SearchResult>(filter: { result in
            if case .content(let item, _) = result { return settings.filter.allows(item) }
            return true
        }, fetch: { next in
            try await service.search(query: q, type: type, sort: sort, time: time, next: next)
        })
        loader = newLoader
        searchTask = Task { await newLoader.loadFirst() }
    }
}

private struct SearchChipLabel: View {
    var text: String
    var body: some View {
        HStack(spacing: 3) {
            Text(text)
            Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold))
        }
        .font(.system(size: 11.5))
        .foregroundStyle(Palette.ink)
        .padding(.horizontal, 9)
        .frame(height: 26)
        .overlay(Capsule().stroke(Palette.outline))
    }
}

private struct SearchTypeBar: View {
    @Binding var selection: SearchType
    @Namespace private var typeNS
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 18) {
            ForEach(SearchType.allCases) { type in
                let selected = type == selection
                Button {
                    guard !selected else { return }
                    Haptics.selection()
                    withAnimation(Motion.springOrFade(Motion.snappy, reduceMotion: reduceMotion)) {
                        selection = type
                    }
                } label: {
                    Text(type.label)
                        .font(.system(size: 13, weight: selected ? .semibold : .regular))
                        .foregroundStyle(selected ? Palette.ink : Palette.secondary)
                        .frame(height: 34)
                        .overlay(alignment: .bottom) {
                            if selected {
                                Capsule()
                                    .fill(Palette.blue)
                                    .frame(height: 2)
                                    .matchedGeometryEffect(id: "search-type", in: typeNS)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
            Spacer()
        }
        .padding(.horizontal, Metrics.gutter)
    }
}

// MARK: - Results

private struct SearchResultsList: View {
    var loader: PagedLoader<SearchResult>
    var query: String

    var body: some View {
        List {
            ForEach(loader.items) { result in
                row(for: result)
                    .contentRow()
                    .onAppear { loader.loadMoreIfNeeded(after: result) }
            }
            PagingFooter(loader: loader)
                .listRowInsets(EdgeInsets())
        }
        .contentListStyle()
        .scrollDismissesKeyboard(.immediately)
        .overlay { LibraryStateOverlay(loader: loader, emptyTitle: "没有找到相关内容") }
        .refreshable { await loader.refresh() }
        .task { await loader.loadFirst() }
    }

    @ViewBuilder
    private func row(for result: SearchResult) -> some View {
        switch result {
        case .content(let item, let highlight):
            SearchContentRow(item: item, keywords: keywords(highlight))
                .libraryLink(Route.open(item.ref), fallbackAction: item.externalFallbackAction)
        case .person(let person):
            SearchPersonRow(person: person)
                .libraryLink(.person(urlToken: person.urlToken))
        case .topic(let topic):
            SearchTopicRow(topic: topic)
                .libraryLink(.topic(id: topic.id))
        }
    }

    private func keywords(_ highlight: String?) -> [String] {
        var tokens = query.split(whereSeparator: \.isWhitespace).map(String.init)
        if let highlight, !highlight.isEmpty { tokens.append(highlight) }
        return tokens
    }
}

private struct SearchContentRow: View {
    var item: FeedItem
    var keywords: [String]

    var body: some View {
        FeedRow(item: item, highlight: { highlighted($0, $1) })
    }

    /// Sets every occurrence of the search keywords in bold against lighter surrounding text. The title is
    /// bold by default, so in a result its other words drop to regular weight for the keywords to stand out;
    /// in the excerpt the keywords also take the body ink colour.
    private func highlighted(_ raw: String, _ role: FeedRowTextRole) -> AttributedString {
        let text = raw
            .replacingOccurrences(of: "<em>", with: "")
            .replacingOccurrences(of: "</em>", with: "")
        var attributed = AttributedString(text)
        let ranges = keywordRanges(in: text).compactMap { Range<AttributedString.Index>($0, in: attributed) }
        switch role {
        case .title:
            // Every result title gets the lighter weight, with or without a keyword, so rows look alike.
            attributed.font = Typo.title(0, weight: .regular)
            for range in ranges { attributed[range].font = Typo.rowTitle }
        case .pinText:
            for range in ranges { attributed[range].font = Typo.title(-1, weight: .bold) }
        case .excerpt:
            for range in ranges {
                attributed[range].font = Typo.rowExcerpt.bold()
                attributed[range].foregroundColor = Palette.ink
            }
        }
        return attributed
    }

    private func keywordRanges(in text: String) -> [Range<String.Index>] {
        var ranges: [Range<String.Index>] = []
        for keyword in keywords where !keyword.isEmpty {
            var cursor = text.startIndex
            while cursor < text.endIndex,
                  let found = text.range(of: keyword, options: [.caseInsensitive], range: cursor..<text.endIndex) {
                ranges.append(found)
                cursor = found.upperBound
            }
        }
        return ranges
    }
}

private struct SearchPersonRow: View {
    var person: Person

    var body: some View {
        HStack(spacing: 10) {
            AvatarView(author: Author(id: person.id, urlToken: person.urlToken, name: person.name,
                                      headline: person.headline, avatarURL: person.avatarURL), size: 36)
            VStack(alignment: .leading, spacing: 1) {
                Text(person.name).font(.system(size: 14, weight: .semibold)).foregroundStyle(Palette.ink)
                if !person.headline.isEmpty {
                    Text(person.headline).font(Typo.meta).foregroundStyle(Palette.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(Palette.tertiary)
        }
        .padding(.vertical, 10)
        .contentShape(Rectangle())
    }
}

private struct SearchTopicRow: View {
    var topic: TopicDetail

    var body: some View {
        HStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 7).fill(libraryTone(topic.id))
                Text(String(topic.name.prefix(1)))
                    .font(Typo.rowTitle)
                    .foregroundStyle(Palette.avatarText)
            }
            .frame(width: 36, height: 36)
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(topic.name).font(.system(size: 14, weight: .semibold)).foregroundStyle(Palette.ink)
                Text("话题 · \(CountFormat.string(topic.followerCount)) 关注 · \(CountFormat.string(topic.questionCount)) 个问题")
                    .font(Typo.meta).foregroundStyle(Palette.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(Palette.tertiary)
        }
        .padding(.vertical, 10)
        .contentShape(Rectangle())
    }
}
