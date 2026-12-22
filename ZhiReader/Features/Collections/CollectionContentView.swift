import SwiftUI

/// Items inside one collection folder.
struct CollectionContentView: View {
    var collectionID: String
    var title: String

    var body: some View {
        LibraryEnv { zhihu, _ in
            CollectionContentBody(collectionID: collectionID, title: title, service: zhihu)
        }
    }
}

private struct CollectionContentBody: View {
    let collectionID: String
    let title: String
    let service: any ZhihuService

    @State private var loader: PagedLoader<FeedItem>
    @State private var searchText = ""
    @State private var removedIDs: Set<String> = []
    /// Only your own folders can have items removed (a followed folder belongs to someone else).
    @State private var isOwner = false
    @State private var undoItem: FeedItem?
    @State private var undoTask: Task<Void, Never>?
    @State private var exportTask: Task<Void, Never>?
    @State private var exportPayload: CollectionExport?

    init(collectionID: String, title: String, service: any ZhihuService) {
        self.collectionID = collectionID
        self.title = title
        self.service = service
        _loader = State(initialValue: PagedLoader { next in
            try await service.collectionItems(collectionID: collectionID, next: next)
        })
    }

    private var visibleItems: [FeedItem] {
        let base = loader.items.filter { !removedIDs.contains($0.id) }
        let keyword = searchText.trimmingCharacters(in: .whitespaces)
        guard !keyword.isEmpty else { return base }
        return base.filter { $0.title.localizedCaseInsensitiveContains(keyword) }
    }

    var body: some View {
        let items = visibleItems
        return list(items)
    }

    private func list(_ items: [FeedItem]) -> some View {
        List {
            ForEach(items) { item in
                LibraryContentRow(item: item)
                    .trackedRow(item.id)
                    .contentRow()
                    .onAppear { loader.loadMoreIfNeeded(after: item) }
                    .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                        if isOwner {
                            Button(role: .destructive) { uncollect(item) } label: {
                                Label("取消收藏", systemImage: "star.slash")
                            }
                        }
                    }
            }
            PagingFooter(loader: loader)
                .listRowInsets(EdgeInsets())
        }
        .contentListStyle()
        .background(Palette.background)
        .overlay {
            if !searchText.isEmpty && items.isEmpty && !loader.items.isEmpty {
                StateMessage(title: "没有匹配的内容", message: "仅搜索已加载的收藏标题。")
            } else if items.isEmpty && !loader.items.isEmpty && loader.isEnd {
                StateMessage(title: "收藏夹是空的")
            } else {
                LibraryStateOverlay(loader: loader, emptyTitle: "收藏夹是空的")
            }
        }
        .refreshable { await loader.refresh(); removedIDs = [] }
        .rememberingListPosition(key: "collection.\(collectionID)", ids: items.map(\.id), loader: loader)
        .searchable(text: $searchText, placement: .navigationBarDrawer(displayMode: .automatic), prompt: "搜索已收藏的标题")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                VStack(spacing: 0) {
                    Text(title).font(Typo.rowTitle).foregroundStyle(Palette.ink).lineLimit(1)
                    Text(countText).font(.system(size: 10.5)).foregroundStyle(Palette.secondary)
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button { startExport() } label: {
                    Text("导出").font(.system(size: 14))
                }
                .disabled(loader.items.isEmpty || exportTask != nil)
                .accessibilityLabel("导出收藏夹")
            }
        }
        .safeAreaInset(edge: .bottom) { bottomBanner }
        .sheet(item: $exportPayload) { payload in
            CollectionShareSheet(text: payload.text)
                .presentationDetents([.medium, .large])
        }
        .task { isOwner = await OwnedCollections.isOwned(collectionID, service: service) }
        .onDisappear { exportTask?.cancel(); undoTask?.cancel() }
    }

    private var countText: String {
        let count = loader.items.filter { !removedIDs.contains($0.id) }.count
        return "\(count) 条内容" + (loader.isEnd ? "" : "+")
    }

    /// The exporting progress, or the 撤销 banner after removing an item.
    @ViewBuilder
    private var bottomBanner: some View {
        if exportTask != nil {
            HStack(spacing: 10) {
                ProgressView()
                Text("正在加载全部内容…").font(Typo.meta).foregroundStyle(Palette.ink)
                Spacer(minLength: 0)
                Button("取消") { exportTask?.cancel() }
                    .font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.blue)
                    .frame(minWidth: 44, minHeight: 44)
            }
            .bannerChrome()
        } else if undoItem != nil {
            HStack(spacing: 10) {
                Text("已取消收藏").font(Typo.meta).foregroundStyle(Palette.ink)
                Spacer(minLength: 0)
                Button("撤销") { undo() }
                    .font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.blue)
                    .frame(minWidth: 44, minHeight: 44)
            }
            .bannerChrome()
        }
    }

    /// Loads the remaining pages (at most 50), then offers the whole folder as Markdown.
    private func startExport() {
        guard exportTask == nil else { return }
        exportTask = Task {
            var pages = 0
            while !loader.isEnd, loader.error == nil, pages < 50, !Task.isCancelled {
                if loader.isLoading { await loader.waitUntilIdle(); continue }
                await loader.loadMore()
                pages += 1
            }
            let cancelled = Task.isCancelled
            exportTask = nil
            guard !cancelled else { return }
            exportPayload = CollectionExport(text: exportText(complete: loader.isEnd))
        }
    }

    private func exportText(complete: Bool) -> String {
        let items = loader.items.filter { !removedIDs.contains($0.id) }
        var lines = ["# \(title)", ""]
        if !complete { lines += ["（仅包含已加载的 \(items.count) 条）", ""] }
        for item in items {
            if let url = item.libraryWebURL {
                lines.append("- [\(item.title)](\(url.absoluteString))")
            } else {
                lines.append("- \(item.title)")
            }
        }
        return lines.joined(separator: "\n")
    }

    /// Removes the item at once; a 5 s banner offers 撤销, which collects it again.
    private func uncollect(_ item: FeedItem) {
        removedIDs.insert(item.id)
        Task {
            do {
                try await service.setCollected(item.ref, collectionID: collectionID, collected: false)
                undoItem = item
                undoTask?.cancel()
                undoTask = Task {
                    try? await Task.sleep(for: .seconds(5))
                    guard !Task.isCancelled else { return }
                    undoItem = nil
                }
            } catch {
                removedIDs.remove(item.id)
                ToastCenter.shared.show(error.userMessage, style: .error)
            }
        }
    }

    private func undo() {
        guard let item = undoItem else { return }
        undoTask?.cancel()
        undoItem = nil
        Task {
            do {
                try await service.setCollected(item.ref, collectionID: collectionID, collected: true)
                removedIDs.remove(item.id)
            } catch {
                ToastCenter.shared.show(error.userMessage, style: .error)
            }
        }
    }
}

private extension View {
    func bannerChrome() -> some View {
        self.padding(.horizontal, 14)
            .background(Palette.surface, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Palette.hairline, lineWidth: 0.5))
            .padding(.horizontal, Metrics.gutter)
            .padding(.bottom, 6)
    }
}

private struct CollectionExport: Identifiable {
    let id = UUID()
    let text: String
}

private struct CollectionShareSheet: UIViewControllerRepresentable {
    let text: String
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [text], applicationActivities: nil)
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

/// Which folders are the signed-in user's own. Filled by the 收藏 tab and, for a folder opened another way
/// (a link, a followed list), by reading the user's folder list once.
@MainActor
enum OwnedCollections {
    private static var ids: Set<String> = []
    private static var complete = false

    static func register(_ folders: [CollectionFolder]) { ids.formUnion(folders.map(\.id)) }

    /// Forgets the cached folder ids (logout / account switch).
    static func reset() { ids = []; complete = false }

    static func isOwned(_ id: String, service: any ZhihuService) async -> Bool {
        if ids.contains(id) { return true }
        if complete { return false }
        var next: URL?
        for _ in 0..<10 {
            guard let page = try? await service.myCollections(next: next) else { return false }
            ids.formUnion(page.items.map(\.id))
            if ids.contains(id) { return true }
            if page.isEnd || page.next == nil { complete = true; return false }
            next = page.next
        }
        return false
    }
}
