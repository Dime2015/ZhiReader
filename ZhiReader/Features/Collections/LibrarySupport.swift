import SwiftUI

// Small helpers shared by the library screens (收藏 / 历史 / 搜索 / 用户 / 话题 / 通知).

/// Reads the service and settings from the environment and hands them to `content`,
/// so child views can build their `PagedLoader` in an initializer.
struct LibraryEnv<Content: View>: View {
    @Environment(\.zhihu) private var zhihu
    @Environment(AppSettings.self) private var settings
    @ViewBuilder var content: (any ZhihuService, AppSettings) -> Content

    var body: some View { content(zhihu, settings) }
}

/// Full-screen loading / error / empty state drawn over a list while it has no rows.
struct LibraryStateOverlay<Item: Identifiable>: View {
    var loader: PagedLoader<Item>
    var emptyTitle: String
    var emptyMessage: String = ""

    var body: some View {
        if loader.items.isEmpty {
            if let error = loader.error {
                StateMessage(error: error) {
                    Task { await loader.refresh() }
                }
            } else if loader.isEnd && !loader.isLoading {
                StateMessage(title: emptyTitle, message: emptyMessage)
            } else {
                LibraryEmptyContinuation(loader: loader).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }
}

/// Shown while a list has no rows yet and isn't finished: a spinner that keeps loading further pages when
/// every page so far was filtered out. After a few empty rounds it stops and offers "继续加载".
struct LibraryEmptyContinuation<Item: Identifiable>: View {
    var loader: PagedLoader<Item>
    @State private var rounds = 0
    @State private var gaveUp = false

    private struct DriveKey: Equatable {
        var stalled: Bool
        var isLoading: Bool
        var isEnd: Bool
        var hasError: Bool
        var isEmpty: Bool
        var gaveUp: Bool
    }

    var body: some View {
        if gaveUp {
            StateMessage(title: "内容都被过滤了", actionTitle: "继续加载") {
                rounds = 0
                gaveUp = false
            }
        } else {
            ProgressView().task(id: DriveKey(
                stalled: loader.isStalledEmpty,
                isLoading: loader.isLoading,
                isEnd: loader.isEnd,
                hasError: loader.error != nil,
                isEmpty: loader.items.isEmpty,
                gaveUp: gaveUp
            )) {
                await drive()
            }
        }
    }

    private func drive() async {
        guard !Task.isCancelled else { return }
        if loader.isEnd || loader.error != nil || !loader.items.isEmpty { return }
        guard loader.isStalledEmpty else { return }
        if rounds >= 6 {
            gaveUp = true
            return
        }
        rounds += 1
        await loader.loadMore()
    }
}

/// The same states as a single list row (for lists that have a header above the rows).
struct LibraryInlineState<Item: Identifiable>: View {
    var loader: PagedLoader<Item>
    var emptyText: String

    var body: some View {
        if loader.items.isEmpty {
            Group {
                if let error = loader.error {
                    let state = ErrorState(error: error) { Task { await loader.refresh() } }
                    VStack(spacing: 8) {
                        Text(state.message).font(Typo.meta).foregroundStyle(Palette.secondary)
                        Button(state.actionTitle, action: state.action)
                            .font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.blue)
                    }
                } else if loader.isEnd && !loader.isLoading {
                    Text(emptyText).font(Typo.rowExcerpt).foregroundStyle(Palette.secondary)
                } else {
                    LibraryEmptyContinuation(loader: loader)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 40)
            .listRowSeparator(.hidden)
            .listRowInsets(EdgeInsets())
        }
    }
}

/// Compact tab-root header: serif title (+ caption) on the left, actions on the right.
struct LibraryHeader<Trailing: View>: View {
    var title: String
    var caption: String?
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack(alignment: .center) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(title).font(Typo.screenTitle).foregroundStyle(Palette.ink)
                if let caption {
                    Text(caption).font(.system(size: 11.5)).foregroundStyle(Palette.secondary)
                }
            }
            Spacer()
            HStack(spacing: 0) { trailing() }
        }
        .foregroundStyle(Palette.ink)
        .frame(height: 44)
        .padding(.horizontal, Metrics.gutter)
    }
}

extension View {
    /// Makes a list row navigate without the system disclosure chevron; routes into the right detail
    /// column on wide iPad split views and shows an active selection indicator.
    @ViewBuilder
    func libraryLink(_ route: Route?, fallbackAction: (() -> Void)? = nil) -> some View {
        if let route {
            modifier(LibraryLinkModifier(route: route))
        } else if let fallbackAction {
            contentWithExternalAction(fallbackAction)
        } else {
            self
        }
    }

    private func contentWithExternalAction(_ action: @escaping () -> Void) -> some View {
        background {
            Button(action: action) {
                Rectangle().fill(Color.clear).contentShape(Rectangle())
            }
            .buttonStyle(TactileRowButtonStyle())
        }
        .accessibilityAddTraits(.isButton)
    }
}

private struct LibraryLinkModifier: ViewModifier {
    var route: Route
    @Environment(\.openDetail) private var openDetail
    @Environment(\.selectedDetailRoute) private var selectedDetailRoute

    func body(content: Content) -> some View {
        if let openDetail {
            let isSelected = selectedDetailRoute == route
            content
                .background {
                    Button {
                        openDetail(route)
                    } label: {
                        Rectangle()
                            .fill(isSelected ? Palette.blueTint.opacity(0.45) : Color.clear)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(TactileRowButtonStyle())
                }
                .overlay(alignment: .leading) {
                    if isSelected {
                        Rectangle().fill(Palette.blue).frame(width: 3)
                    }
                }
                .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        } else {
            content.background { NavigationLink(value: route) { EmptyView() }.opacity(0) }
        }
    }
}

/// A `FeedRow` that pushes the item's reader/question/pin screen when tapped.
struct LibraryContentRow: View {
    var item: FeedItem
    var showsAuthor = true
    var body: some View {
        FeedRow(item: item, showsAuthor: showsAuthor)
            .libraryLink(Route.open(item.ref), fallbackAction: item.externalFallbackAction)
    }
}

/// Stable warm tone for a string (String.hashValue is randomised per launch).
func libraryTone(_ key: String) -> Color {
    let sum = key.unicodeScalars.reduce(0) { ($0 &+ Int($1.value)) & 0xFFFF }
    return Palette.thumbTones[sum % Palette.thumbTones.count]
}

extension FeedItem {
    /// Public web address, used for exporting / sharing.
    var libraryWebURL: URL? {
        switch ref.kind {
        case .answer:
            if let questionID { return URL(string: "https://www.zhihu.com/question/\(questionID)/answer/\(ref.id)") }
            return URL(string: "https://www.zhihu.com/answer/\(ref.id)")
        case .article: return URL(string: "https://zhuanlan.zhihu.com/p/\(ref.id)")
        case .pin: return URL(string: "https://www.zhihu.com/pin/\(ref.id)")
        case .question: return URL(string: "https://www.zhihu.com/question/\(ref.id)")
        case .video: return URL(string: "https://www.zhihu.com/zvideo/\(ref.id)")
        case .daily: return URL(string: "https://daily.zhihu.com/story/\(ref.id)")
        case .unknown: return webURL
        }
    }

    /// Fallback action opening unsupported items (`video` / `unknown` with URL) in the official Zhihu app.
    var externalFallbackAction: (() -> Void)? {
        guard Route.open(ref) == nil,
              ZhihuAppOpener.canOpenExternally(ref: ref, questionID: questionID, fallbackURL: webURL)
        else { return nil }
        let ref = ref, questionID = questionID, webURL = webURL
        return {
            MainActor.assumeIsolated {
                ZhihuAppOpener.open(ref: ref, questionID: questionID, fallbackURL: webURL)
            }
        }
    }
}
