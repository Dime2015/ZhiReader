import SwiftUI

/// A 专栏 page (free or 付费专栏): cover, author, stats, intro, 订阅 and the list of pieces.
/// Paid pieces open in the reader, which shows the free part and the unlock card.
struct ColumnView: View {
    var columnID: String

    var body: some View {
        LibraryEnv { zhihu, _ in ColumnContent(columnID: columnID, service: zhihu) }
    }
}

private struct ColumnContent: View {
    let columnID: String
    let service: any ZhihuService

    @State private var column: ColumnDetail?
    @State private var columnError: Error?
    /// Price, subscription state and "预计更新" come from the paywall card of any piece in the column.
    @State private var card: PaidCard?
    @State private var loader: PagedLoader<FeedItem>
    @State private var payLink: ReaderWebLink?

    init(columnID: String, service: any ZhihuService) {
        self.columnID = columnID
        self.service = service
        // No content filter here: in a 付费专栏 every piece is paid, and hiding them would empty the list.
        _loader = State(initialValue: PagedLoader { next in try await service.columnItems(id: columnID, next: next) })
    }

    var body: some View {
        Group {
            if let column {
                List {
                    ColumnHeader(column: column, card: card) { openWeb() }
                        .listRowInsets(EdgeInsets())
                        .listRowSeparator(.hidden)
                    sectionTitle(column)
                        .listRowInsets(EdgeInsets())
                        .listRowSeparator(.hidden)
                    ForEach(loader.items) { item in
                        LibraryContentRow(item: item, showsAuthor: false)
                            .trackedRow(item.id)
                            .contentRow()
                            .onAppear { loader.loadMoreIfNeeded(after: item) }
                    }
                    LibraryInlineState(loader: loader, emptyText: "专栏里还没有内容")
                    PagingFooter(loader: loader)
                        .listRowInsets(EdgeInsets())
                }
                .contentListStyle()
                .rememberingListPosition(key: "column.\(columnID)", ids: loader.items.map(\.id), loader: loader)
                .refreshable {
                    await loadColumn()
                    await loader.refresh()
                    await loadCard()
                }
            } else if let columnError {
                StateMessage(error: columnError) {
                    Task { await loadColumn() }
                }
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(Palette.background)
        .navigationBarTitleDisplayMode(.inline)
        .navigationTitle(column?.isPaid == true ? "付费专栏" : "专栏")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { openWeb() } label: { Image(systemName: "globe") }
                    .accessibilityLabel("在知乎网页中打开")
            }
        }
        .sheet(item: $payLink, onDismiss: {
            // A new subscription shows up in the paywall card; the list itself doesn't change.
            Task { await loadCard() }
        }) { link in
            ReaderPaySheet(url: link.url)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
        .task { if column == nil { await loadColumn() } }
        .task { await loader.loadFirst() }
        // The card is only requested for a paid column, once its detail and a first piece are there.
        .task(id: "\(column?.isPaid == true)-\(loader.items.first?.id ?? "")") { await loadCard() }
    }

    private func sectionTitle(_ column: ColumnDetail) -> some View {
        HStack(spacing: 6) {
            Text("已更内容")
                .font(Typo.sans(15, weight: .semibold))
                .foregroundStyle(Palette.ink)
            Text("\(column.itemsCount)")
                .font(Typo.sans(13))
                .foregroundStyle(Palette.secondary)
            Spacer()
        }
        .padding(.horizontal, Metrics.gutter)
        .padding(.top, 14)
        .padding(.bottom, 4)
    }

    /// Zhihu's own column page (signed in), where 订阅 goes through the official checkout.
    private func openWeb() {
        if let url = URL(string: "https://www.zhihu.com/column/\(columnID)") { payLink = ReaderWebLink(url: url) }
    }

    private func loadColumn() async {
        do {
            column = try await service.column(id: columnID)
            columnError = nil
        } catch is CancellationError {
        } catch {
            if column == nil { columnError = error }
        }
    }

    private func loadCard() async {
        guard column?.isPaid == true, let first = loader.items.first else { return }
        if let fresh = try? await service.paidCard(for: first.ref), fresh.columnTitle != nil { card = fresh }
    }
}

private struct ColumnHeader: View {
    var column: ColumnDetail
    var card: PaidCard?
    var onSubscribe: () -> Void
    @State private var introExpanded = false

    private var stats: String {
        var parts = ["\(CountFormat.string(column.itemsCount)) 条内容"]
        if column.voteupCount > 0 { parts.append("\(CountFormat.string(column.voteupCount)) 赞同") }
        if column.isPaid {
            // The card's line under 订阅 already says "N 人付费订阅".
            if card?.columnExtra == nil { parts.append("\(CountFormat.string(column.purchaseCount)) 人付费订阅") }
        } else if column.followerCount > 0 {
            parts.append("\(CountFormat.string(column.followerCount)) 人关注")
        }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                Group {
                    if let url = column.imageURL {
                        ReaderRemoteImage(url: url, maxPixel: 300, placeholder: Palette.chip)
                    } else {
                        libraryTone(column.id)
                    }
                }
                .frame(width: 72, height: 72)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 6) {
                    if column.isPaid {
                        Text("付费专栏")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(Palette.blue)
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(Palette.blue.opacity(0.08), in: RoundedRectangle(cornerRadius: 4))
                    }
                    Text(column.title)
                        .font(Typo.screenTitle)
                        .foregroundStyle(Palette.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(stats)
                        .font(Typo.meta)
                        .foregroundStyle(Palette.secondary)
                }
                Spacer(minLength: 0)
            }

            if let author = column.author {
                ProfileLink(author: author) {
                    HStack(spacing: 7) {
                        AvatarView(author: author, size: 22)
                        Text(author.name)
                            .font(Typo.sans(13.5, weight: .medium))
                            .foregroundStyle(Palette.ink)
                        if let badge = author.badgeTitle {
                            Text(badge)
                                .font(Typo.sans(12.5))
                                .foregroundStyle(Palette.secondary)
                        }
                    }
                    .lineLimit(1)
                }
            }

            if !column.intro.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text(column.intro)
                        .font(Typo.body())
                        .foregroundStyle(Palette.body)
                        .lineSpacing(3)
                        .lineLimit(introExpanded ? nil : 4)
                    if column.intro.count > 90 {
                        Button(introExpanded ? "收起" : "展开全部") {
                            withAnimation(.easeOut(duration: 0.2)) { introExpanded.toggle() }
                        }
                        .font(Typo.sans(13, weight: .medium))
                        .foregroundStyle(Palette.blue)
                        .buttonStyle(.plain)
                    }
                }
            }

            if column.isPaid { subscribeRow }
        }
        .padding(.horizontal, Metrics.gutter)
        .padding(.top, 10)
        .padding(.bottom, 8)
    }

    @ViewBuilder
    private var subscribeRow: some View {
        VStack(alignment: .leading, spacing: 6) {
            if card?.columnSubscribed == true {
                Text("已订阅")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Palette.secondary)
                    .frame(maxWidth: .infinity).frame(height: 38)
                    .background(Palette.chip, in: RoundedRectangle(cornerRadius: 8))
            } else {
                Button(action: onSubscribe) {
                    Text(card?.columnPrice.map { "\(ReaderPaywallCard.yuan($0)) 订阅专栏" } ?? "订阅专栏")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Palette.onBlue)
                        .frame(maxWidth: .infinity).frame(height: 38)
                        .background(Palette.blue, in: RoundedRectangle(cornerRadius: 8))
                }
                .buttonStyle(.plain)
            }
            if let extra = card?.columnExtra {
                Text(extra)
                    .font(Typo.meta)
                    .foregroundStyle(Palette.secondary)
            }
        }
        .padding(.top, 2)
    }
}
