import SwiftUI

enum ReaderBarMetrics {
    static let topBarHeight: CGFloat = 44
    /// Floating action bar (see `ReaderFloatingBar`).
    static let bottomBarHeight: CGFloat = 60
    /// Soft fade under the top bar.
    static let topFadeHeight: CGFloat = 14
    /// Gap above the article title so it starts below the fade.
    static let titleTopInset: CGFloat = topFadeHeight + 8
}

/// Back, author chip, Aa, share, more. Sits on the plain reader background with no separator.
struct ReaderTopBar: View {
    var document: ReaderDocument?
    var theme: ReaderTheme
    var scroll: ReaderScrollModel
    var settingsOpen: Bool
    var onBack: () -> Void
    var onSettings: () -> Void
    var onOpenRoute: (Route) -> Void
    var onOpenWeb: (URL) -> Void
    /// Zhihu's own page in the signed-in web sheet (subscribe / buy happen there or in the Zhihu App).
    var onOpenZhihuWeb: (URL) -> Void = { _ in }
    var onReload: () -> Void
    /// Copy / long-image actions; disabled for paid notice screens.
    var canExport = false
    var onCopyText: () -> Void = {}
    var onCopyMarkdown: () -> Void = {}
    var onExportImage: () -> Void = {}
    /// iPad split-view controls: swaps the back chevron for the sidebar/focus toggle and anchors Aa as a popover.
    var showsSidebarButton = false
    var sidebarActive = false
    var onToggleSidebar: (() -> Void)? = nil
    var popoverSettings: Binding<Bool>? = nil

    var body: some View {
        VStack(spacing: 0) {
            bar
                .frame(height: ReaderBarMetrics.topBarHeight)
                .foregroundStyle(theme.text)
                .background(theme.background.ignoresSafeArea(edges: .top))
            // Very soft fade so text slides away instead of being cut by a hard edge.
            LinearGradient(colors: [theme.background, theme.background.opacity(0)], startPoint: .top, endPoint: .bottom)
                .frame(height: ReaderBarMetrics.topFadeHeight)
                .allowsHitTesting(false)
        }
    }

    private var bar: some View {
        HStack(spacing: 0) {
            if showsSidebarButton, let onToggleSidebar {
                Button(action: onToggleSidebar) {
                    Image(systemName: "sidebar.left")
                        .font(.system(size: 16, weight: .regular))
                        .foregroundStyle(sidebarActive ? theme.accent : theme.text)
                        .frame(width: 36, height: 34)
                        .background(sidebarActive ? theme.accent.opacity(0.14) : Color.clear, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel(sidebarActive ? "恢复双栏" : "沉浸阅读")
            } else {
                Button(action: onBack) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 17, weight: .regular))
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("返回")
            }
            if let author = document?.author, !author.urlToken.isEmpty {
                ReaderAuthorChip(author: author, theme: theme, scroll: scroll) {
                    onOpenRoute(.person(urlToken: author.urlToken))
                }
                .padding(.leading, -2)
            }
            Spacer(minLength: 8)
            aaButton
                .modifier(ReaderSettingsPopoverAnchor(isPresented: popoverSettings, theme: theme))
            if let url = document?.shareURL {
                ShareLink(item: url, subject: Text(document?.title ?? ""), message: Text(document?.title ?? "")) {
                    Image(systemName: "square.and.arrow.up")
                        .font(.system(size: 16))
                        .frame(width: 40, height: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("分享")
            } else {
                Image(systemName: "square.and.arrow.up")
                    .font(.system(size: 16))
                    .frame(width: 40, height: 44)
                    .opacity(0.3)
                    .accessibilityHidden(true)
            }
            Menu {
                if let document {
                    if let url = document.shareURL {
                        Button { LinkCopy.copy(url) } label: {
                            Label("复制链接", systemImage: "doc.on.doc")
                        }
                        // Really the system browser: `openURL` / `onOpenWeb` follow the 链接打开方式 setting
                        // (usually the in-app Safari sheet).
                        Button { UIApplication.shared.open(url) } label: {
                            Label("在浏览器中打开", systemImage: "safari")
                        }
                        Button { onOpenZhihuWeb(url) } label: {
                            Label("在知乎网页中打开（已登录）", systemImage: "globe")
                        }
                    }
                    if let column = document.paywall?.card?.columnURL {
                        Button { onOpenZhihuWeb(column) } label: {
                            Label("所属付费专栏（知乎网页）", systemImage: "books.vertical")
                        }
                    }
                    Button(action: onCopyText) { Label("复制全文", systemImage: "doc.plaintext") }
                        .disabled(!canExport)
                    Button(action: onCopyMarkdown) { Label("复制为 Markdown", systemImage: "chevron.left.forwardslash.chevron.right") }
                        .disabled(!canExport)
                    Button(action: onExportImage) { Label("生成长图", systemImage: "photo.on.rectangle.angled") }
                        .disabled(!canExport)
                    if document.ref.kind == .answer, let questionID = document.questionID {
                        Button { onOpenRoute(.question(id: questionID)) } label: {
                            Label("查看问题的全部回答", systemImage: "text.bubble")
                        }
                    }
                    if let author = document.author, !author.urlToken.isEmpty {
                        Button { onOpenRoute(.person(urlToken: author.urlToken)) } label: {
                            Label("作者主页", systemImage: "person.crop.circle")
                        }
                    }
                }
                Button(action: onReload) { Label("重新加载", systemImage: "arrow.clockwise") }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 16))
                    .frame(width: 40, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("更多")
        }
        .padding(.horizontal, 4)
    }

    private var aaButton: some View {
        Button(action: onSettings) {
            Text("Aa")
                .font(.system(size: 15, weight: settingsOpen ? .bold : .semibold))
                .underline(settingsOpen, color: theme.text)
                .frame(width: 40, height: 44)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("排版设置")
    }
}

private struct ReaderSettingsPopoverAnchor: ViewModifier {
    var isPresented: Binding<Bool>?
    var theme: ReaderTheme

    @ViewBuilder
    func body(content: Content) -> some View {
        if let isPresented {
            content.popover(isPresented: isPresented, arrowEdge: .top) {
                ReaderSettingsSheet(isPopover: true)
                    .swipeRightToDismissSheet()
                    .presentationBackground(theme.panel)
            }
        } else {
            content
        }
    }
}

/// Author avatar inside a reading-progress ring plus the name. Only visible once the
/// in-article byline has scrolled away. Reads `scroll` itself so scrolling re-renders
/// just this little view.
struct ReaderAuthorChip: View {
    var author: Author
    var theme: ReaderTheme
    var scroll: ReaderScrollModel
    var action: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let visible = scroll.authorChipVisible
        Button(action: action) {
            HStack(spacing: 7) {
                ReaderProgressRing(author: author, theme: theme, scroll: scroll)
                Text(author.name)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(theme.text)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .frame(minHeight: 44)
            .padding(.trailing, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(TactileIconButtonStyle())
        .opacity(visible ? 1 : 0)
        .animation(Motion.anim(Motion.quickFade, reduceMotion: reduceMotion), value: visible)
        .allowsHitTesting(visible)
        .accessibilityHidden(!visible)
        .accessibilityLabel("作者 \(author.name)")
        .accessibilityHint("打开作者主页")
    }
}

private struct ReaderProgressRing: View {
    var author: Author
    var theme: ReaderTheme
    var scroll: ReaderScrollModel

    var body: some View {
        let progress = scroll.progress
        ZStack {
            Circle().inset(by: 1).stroke(theme.hairline, lineWidth: 2)
            Circle().inset(by: 1)
                .trim(from: 0, to: progress)
                .stroke(theme.accent, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                .rotationEffect(.degrees(-90))
            AvatarView(author: author, size: 22)
        }
        .frame(width: 30, height: 30)
        .accessibilityValue("已读 \(Int((progress * 100).rounded()))%")
    }
}

/// 收藏 sheet: pick the folders that should contain this item.
struct ReaderCollectSheet: View {
    var model: ReaderViewModel
    var theme: ReaderTheme
    @Environment(\.zhihu) private var zhihu
    @State private var loader = PagedLoader<CollectionFolder> { _ in .empty }
    @State private var busy: Set<String> = []
    @State private var prepared = false

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 2) {
                Text("收藏到")
                    .font(Typo.title(1, weight: .semibold))
                    .foregroundStyle(theme.text)
                // Zhihu doesn't say which folders already hold it, so those folders show unticked.
                if model.wasFavoritedAtLoad && model.collectedFolderIDs.isEmpty {
                    Text("已在其他收藏夹中")
                        .font(Typo.meta)
                        .foregroundStyle(theme.secondary)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(minHeight: 48)
            .padding(.vertical, 4)
            Rectangle().fill(theme.hairline).frame(height: 1)
            content
        }
        .background(theme.panel)
        .task {
            guard !prepared else { return }
            prepared = true
            let service = zhihu
            await loader.reset { next in try await service.myCollections(next: next) }
        }
    }

    @ViewBuilder
    private var content: some View {
        if loader.items.isEmpty {
            if loader.isLoading || !prepared {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let error = loader.error {
                let state = ErrorState(error: error) { Task { await loader.refresh() } }
                ReaderMessage(theme: theme, title: state.title, message: state.message, actionTitle: state.actionTitle, action: state.action)
            } else {
                ReaderMessage(theme: theme, title: "还没有收藏夹", message: "")
            }
        } else {
            List {
                ForEach(loader.items) { folder in
                    let selected = model.collectedFolderIDs.contains(folder.id)
                    Button {
                        busy.insert(folder.id)
                        Task {
                            await model.setCollected(folder, collected: !selected, zhihu)
                            busy.remove(folder.id)
                        }
                    } label: {
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(folder.title)
                                    .font(.system(size: 15))
                                    .foregroundStyle(theme.text)
                                Text("\(folder.itemCount) 条内容\(folder.isPublic ? "" : " · 私密")")
                                    .font(Typo.meta)
                                    .foregroundStyle(theme.secondary)
                            }
                            Spacer()
                            if busy.contains(folder.id) {
                                ProgressView().controlSize(.small)
                            } else {
                                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                                    .font(.system(size: 20))
                                    .foregroundStyle(selected ? theme.accent : theme.secondary)
                            }
                        }
                        .padding(.vertical, 10)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(busy.contains(folder.id))
                    .listRowBackground(theme.panel)
                    .listRowSeparatorTint(theme.hairline)
                    .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))
                    .onAppear { loader.loadMoreIfNeeded(after: folder) }
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
                PagingFooter(loader: loader)
                    .listRowBackground(theme.panel)
            }
            .contentListStyle()
        }
    }
}

/// Empty / error message in reader colours.
struct ReaderMessage: View {
    var theme: ReaderTheme
    var title: String
    var message: String = ""
    var actionTitle: String?
    var action: (() -> Void)?

    var body: some View {
        VStack(spacing: 8) {
            Text(title).font(Typo.title(1, weight: .semibold)).foregroundStyle(theme.text)
            if !message.isEmpty {
                Text(message)
                    .font(Typo.rowExcerpt)
                    .foregroundStyle(theme.secondary)
                    .multilineTextAlignment(.center)
            }
            if let actionTitle, let action {
                Button(action: action) {
                    Text(actionTitle)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(theme.isDark ? theme.background : Palette.onBlue)
                        .padding(.horizontal, 16).frame(height: 34)
                        .background(theme.isDark ? theme.accent : Palette.blue, in: RoundedRectangle(cornerRadius: 8))
                }
                .padding(.top, 6)
            }
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
