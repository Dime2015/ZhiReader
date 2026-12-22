import SwiftUI

/// 我的 tab root: only what is about me on Zhihu (profile, 消息, 我关注的). Appearance, filters,
/// version and logout live in 设置, reached with the gear.
struct AccountView: View {
    @Environment(ZhihuSession.self) private var session
    @Environment(\.zhihu) private var zhihu
    @Environment(\.layoutMetrics) private var layoutMetrics
    @Environment(\.openPadSettings) private var openPadSettings
    @Environment(PadStageCoordinator.self) private var coordinator: PadStageCoordinator?

    @State private var person: Person?
    @State private var center: MessageCenter?
    @State private var isMarking = false
    /// A load failed and there is nothing from an earlier load to show instead.
    @State private var loadFailed = false

    private let coverHeight: CGFloat = 190
    private let overlap: CGFloat = 40

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                MeCover(url: session.isLoggedIn ? person?.coverURL : nil, height: coverHeight, faded: !session.isLoggedIn)
                if session.isLoggedIn {
                    loggedIn
                } else {
                    MeLoggedOutBlock { session.requireLogin() }
                        .padding(.top, -overlap)
                        .padding(.bottom, 32)
                }
            }
        }
        .ignoresSafeArea(edges: .top)
        .background(Palette.groupedBackground.ignoresSafeArea())
        .overlay(alignment: .topTrailing) {
            if layoutMetrics.mode != .wideLandscape {
                gear
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        // Always bounces, so the short page can still be pulled; it runs under the status bar, where the
        // system spinner can't be seen.
        .coverRefreshable(top: 7) { await reload() }
        // Runs on every appear (returning from a thread or category refreshes badges and counts).
        .task(id: session.state) { await reload() }
    }

    // MARK: Pieces

    private var gear: some View {
        Group {
            if let openPadSettings {
                Button { openPadSettings() } label: {
                    gearGlyph
                }
                .buttonStyle(.plain)
            } else {
                NavigationLink(value: Route.settings) {
                    gearGlyph
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.trailing, 14)
        .padding(.top, 6) // the overlay already sits below the status bar
        .accessibilityLabel("设置")
    }

    private var gearGlyph: some View {
        let isPortraitPad = layoutMetrics.mode == .mediumPortrait
        return Image(systemName: "gearshape")
            .font(.system(size: isPortraitPad ? 18 : 16, weight: .regular))
            .foregroundStyle(Palette.ink)
            .meGlassCircle(size: isPortraitPad ? 42 : 36)
            .contentShape(Circle())
    }

    @ViewBuilder
    private var loggedIn: some View {
        let me = session.me
        let name = person?.name.isEmpty == false ? person!.name : (me?.name ?? "我的账号")
        let headline = person?.headline.isEmpty == false ? person!.headline : (me?.headline ?? "")
        let avatar = Author(
            id: person?.id ?? me?.id ?? "",
            urlToken: person?.urlToken ?? me?.urlToken ?? "",
            name: name,
            headline: headline,
            avatarURL: person?.avatarURL ?? me?.avatarURL
        )
        VStack(spacing: 14) {
            profileBlock(name: name, headline: headline, avatar: avatar)
            if loadFailed {
                Button { Task { await reload() } } label: {
                    Text("加载失败 · 重试")
                        .font(Typo.sans(12.5))
                        .foregroundStyle(Palette.blueText)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.horizontal, Metrics.gutter)
            }
            VStack(spacing: 12) {
                MeMessagesCard(center: center, isMarking: isMarking, onMarkAllRead: markAllRead)
                MeFollowingCard(person: person)
            }
            .padding(.horizontal, Metrics.gutter)
        }
        .centeredColumn(maxWidth: layoutMetrics.mode == .mediumPortrait ? LayoutMetrics.portraitContentMaxWidth : nil)
        .padding(.top, -overlap)
        .padding(.bottom, 32)
    }

    @ViewBuilder
    private func profileBlock(name: String, headline: String, avatar: Author) -> some View {
        let block = MeProfileBlock(
            name: name, headline: headline, ipInfo: person?.ipInfo, avatar: avatar,
            followingCount: person?.followingCount, followerCount: person?.followerCount, voteupCount: person?.voteupCount
        )
        if !avatar.urlToken.isEmpty {
            AdaptiveRouteLink(route: .person(urlToken: avatar.urlToken)) { block }
                .accessibilityHint("打开我的主页")
        } else {
            block
        }
    }

    // MARK: Loading

    private func reload() async {
        guard session.isLoggedIn else {
            person = nil
            center = nil
            loadFailed = false
            return
        }
        async let profile = loadProfile()
        async let messages = loadMessages()
        let (profileOK, messagesOK) = await (profile, messages)
        // A failed reload keeps what was loaded before; only an empty page gets the retry row.
        loadFailed = (!profileOK && person == nil) || (!messagesOK && center == nil)
        if layoutMetrics.mode == .wideLandscape {
            coordinator?.seedInitialDetailIfNeeded(.notifications, for: .account)
        }
    }

    /// `/me` once (kept in the session), then the full profile for cover, counts and IP.
    /// Returns false when a request failed (cancellation doesn't count).
    private func loadProfile() async -> Bool {
        var token = session.me?.urlToken ?? ""
        if token.isEmpty {
            do {
                let me = try await zhihu.me()
                session.me = me
                token = me.urlToken
            } catch is CancellationError {
                return true
            } catch {
                return false
            }
        }
        guard !token.isEmpty else { return true }
        do {
            person = try await zhihu.person(urlToken: token)
            return true
        } catch is CancellationError {
            return true
        } catch {
            return false
        }
    }

    private func loadMessages() async -> Bool {
        do {
            let loaded = try await zhihu.messageCenter()
            center = loaded
            UnreadCenter.shared.update(from: loaded)
            return true
        } catch is CancellationError {
            return true
        } catch {
            return false
        }
    }

    private func markAllRead() {
        isMarking = true
        Task {
            defer { isMarking = false }
            do {
                try await zhihu.markAllNotificationsRead()
                if var current = center {
                    current.unread = Dictionary(uniqueKeysWithValues: NotificationCategory.allCases.map { ($0, 0) })
                    center = current
                    UnreadCenter.shared.update(from: current)
                }
            } catch {
                ToastCenter.shared.show("部分通知没能标记为已读", style: .error)
                // Some categories were marked: show what is still unread.
                _ = await loadMessages()
            }
        }
    }
}
