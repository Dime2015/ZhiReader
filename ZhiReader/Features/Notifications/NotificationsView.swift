import SwiftUI

/// 消息首页: five category tiles, 私信, 官方与系统 and a collapsed marketing row.
struct NotificationsView: View {
    var body: some View {
        MessagesEnv { service in MessagesHubContent(service: service) }
    }
}

private struct MessagesHubContent: View {
    let service: any ZhihuService

    @Environment(ZhihuSession.self) private var session
    @Environment(\.openURL) private var openURL

    @State private var center: MessageCenter?
    @State private var isLoading = false
    @State private var loadError: Error?
    @State private var showMarketing = false
    @State private var isMarking = false
    @State private var toast: String?
    @State private var toastTask: Task<Void, Never>?
    @State private var alertMessage: String?

    var body: some View {
        Group {
            if session.isLoggedIn {
                hub
            } else {
                StateMessage(title: "登录后查看消息", actionTitle: "去登录") { session.requireLogin() }
            }
        }
        .background(Palette.background)
        .navigationTitle("消息")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if session.isLoggedIn {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button("全部已读") { markAllRead() }
                        .font(.system(size: 13))
                        .foregroundStyle(Palette.blue)
                        .disabled(isMarking || center == nil)
                    #if DEBUG
                    Menu {
                        Button { copyRawData() } label: { Label("复制原始数据", systemImage: "doc.on.doc") }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                    .accessibilityLabel("更多")
                    #endif
                }
            }
        }
        .overlay(alignment: .bottom) {
            if let toast {
                Text(toast)
                    .font(.system(size: 12.5))
                    .foregroundStyle(Palette.background)
                    .padding(.horizontal, 14).padding(.vertical, 9)
                    .background(Palette.ink.opacity(0.9), in: Capsule())
                    .padding(.bottom, 24)
                    .transition(.opacity)
            }
        }
        .alert("操作失败", isPresented: Binding(get: { alertMessage != nil }, set: { if !$0 { alertMessage = nil } })) {
            Button("好", role: .cancel) {}
        } message: {
            Text(alertMessage ?? "")
        }
        // Runs again when returning from a category / thread, so badges and dots stay current.
        .task(id: session.state) {
            if session.isLoggedIn { await load() }
        }
    }

    // MARK: Content

    @ViewBuilder private var hub: some View {
        if let center {
            ScrollView {
                LazyVStack(spacing: 0) {
                    categoryTiles(center)
                    Palette.groupedBackground.frame(height: 6)
                    sections(center)
                }
            }
            .refreshable { await load() }
        } else if let loadError {
            StateMessage(error: loadError) { Task { await load() } }
        } else {
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func categoryTiles(_ center: MessageCenter) -> some View {
        HStack(alignment: .top, spacing: 0) {
            ForEach(NotificationCategory.allCases) { category in
                MessagesCategoryTile(category: category, count: center.unread[category] ?? 0)
                    .frame(maxWidth: .infinity)
            }
        }
        .padding(.horizontal, 8)
        .padding(.top, 10)
        .padding(.bottom, 14)
    }

    @ViewBuilder private func sections(_ center: MessageCenter) -> some View {
        let people = center.conversations.filter { $0.kind == .user }
        let official = center.conversations.filter { $0.kind == .official || $0.kind == .system }
        let marketing = center.conversations.filter { $0.kind == .marketing }

        MessagesSectionHeader(title: "私信", topPadding: 12)
        if people.isEmpty {
            Text("暂无私信").font(Typo.meta).foregroundStyle(Palette.secondary)
                .padding(.horizontal, Metrics.gutter).padding(.vertical, 12)
        } else {
            ForEach(people) { conversation in
                link(conversation) { MessagesPersonRow(conversation: conversation) }
            }
        }

        if !official.isEmpty {
            MessagesSectionHeader(title: "官方与系统", topPadding: 14)
            ForEach(official) { conversation in
                link(conversation) { MessagesOfficialRow(conversation: conversation) }
            }
        }

        if !marketing.isEmpty {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) { showMarketing.toggle() }
            } label: {
                HStack(spacing: 4) {
                    Text("折叠的营销与活动消息 \(marketing.count) 条")
                    Image(systemName: showMarketing ? "chevron.up" : "chevron.right")
                        .font(.system(size: 9, weight: .semibold))
                        .accessibilityHidden(true)
                }
                .font(Typo.meta)
                .foregroundStyle(Palette.secondary)
                .frame(maxWidth: .infinity, minHeight: 40)
            }
            .buttonStyle(.plain)
            .accessibilityHint(showMarketing ? "收起" : "展开")
            if showMarketing {
                ForEach(marketing) { conversation in
                    link(conversation) { MessagesOfficialRow(conversation: conversation) }
                }
            }
        }
        Color.clear.frame(height: 24)
    }

    /// Opens the thread when the conversation has one, otherwise its web link in Safari.
    @ViewBuilder private func link<Label: View>(_ conversation: Conversation, @ViewBuilder label: () -> Label) -> some View {
        if !conversation.peerID.isEmpty {
            NavigationLink(value: Route.conversation(peerID: conversation.peerID, name: conversation.peer.name)) { label() }
                .buttonStyle(.plain)
        } else if let url = conversation.link, url.scheme?.hasPrefix("http") == true {
            Button { openURL(url) } label: { label() }.buttonStyle(.plain)
        } else {
            label()
        }
    }

    // MARK: Actions

    private func load() async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            let loaded = try await service.messageCenter()
            center = loaded
            UnreadCenter.shared.update(from: loaded)
            loadError = nil
        } catch {
            if Task.isCancelled || (error as? URLError)?.code == .cancelled || error is CancellationError { return }
            if center == nil { loadError = error }
        }
    }

    private func markAllRead() {
        isMarking = true
        Task {
            defer { isMarking = false }
            do {
                try await service.markAllNotificationsRead()
                center?.unread = Dictionary(uniqueKeysWithValues: NotificationCategory.allCases.map { ($0, 0) })
                if let center { UnreadCenter.shared.update(from: center) }
                show("已全部标记为已读")
            } catch {
                // Some categories may still have been marked: say so and re-read the real counters.
                show("部分通知没能标记为已读，请稍后重试")
                await load()
            }
        }
    }

    #if DEBUG
    /// Debug only: the message centre JSON contains private-message excerpts, so it never goes to the
    /// shared pasteboard (local to this device, gone after 10 minutes).
    private func copyRawData() {
        Task {
            do {
                let text = try await service.messageCenterRawJSON()
                UIPasteboard.general.setItems(
                    [["public.utf8-plain-text": text]],
                    options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(600)]
                )
                show("已复制原始数据（\(text.count) 字，含私信摘要）")
            } catch {
                alertMessage = error.userMessage
            }
        }
    }
    #endif

    private func show(_ message: String) {
        // A newer toast replaces the older one and gets its full time.
        toastTask?.cancel()
        withAnimation { toast = message }
        AccessibilityNotification.Announcement(message).post()
        toastTask = Task {
            try? await Task.sleep(for: .seconds(2.4))
            guard !Task.isCancelled else { return }
            withAnimation { toast = nil }
        }
    }
}

// MARK: - Pieces

private struct MessagesSectionHeader: View {
    var title: String
    var topPadding: CGFloat

    var body: some View {
        Text(title)
            .font(.system(size: 11, weight: .semibold))
            .tracking(1)
            .foregroundStyle(Palette.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Metrics.gutter)
            .padding(.top, topPadding)
            .padding(.bottom, 4)
            .accessibilityAddTraits(.isHeader)
    }
}

private struct MessagesCategoryTile: View {
    var category: NotificationCategory
    var count: Int

    private var highlighted: Bool { category == .comment || category == .like }

    var body: some View {
        NavigationLink(value: Route.notificationCategory(category)) {
            VStack(spacing: 6) {
                ZStack {
                    Circle().fill(highlighted ? Palette.blueTint : Palette.chip)
                    Group {
                        if let glyph = category.actionGlyph {
                            ActionGlyph(kind: glyph, size: 23, lineWidth: 1.4)
                        } else {
                            Image(systemName: category.systemImage).font(.system(size: 19, weight: .regular))
                        }
                    }
                        .foregroundStyle(highlighted ? Palette.blueText : Palette.body)
                }
                .frame(width: 44, height: 44)
                .overlay(alignment: .topTrailing) {
                    if count > 0 {
                        Text(count > 99 ? "99+" : "\(count)")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(Palette.onBlue)
                            .padding(.horizontal, 5)
                            .frame(minWidth: 18, minHeight: 18)
                            .background(Palette.blue, in: Capsule())
                            .overlay(Capsule().stroke(Palette.background, lineWidth: 2))
                            .offset(x: 6, y: -4)
                    }
                }
                Text(category.label)
                    .font(Typo.meta)
                    .foregroundStyle(Palette.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(count > 0 ? "\(category.label)，\(count) 条未读" : category.label)
    }
}

private struct MessagesPersonRow: View {
    var conversation: Conversation

    var body: some View {
        HStack(alignment: .center, spacing: 11) {
            AvatarView(author: conversation.peer, size: 38)
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(conversation.peer.name)
                        .font(Typo.body(1.5)).fontWeight(.semibold)
                        .foregroundStyle(Palette.ink)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    if let date = conversation.date {
                        Text(MessagesTime.listStamp(date)).font(Typo.meta).foregroundStyle(Palette.secondary)
                    }
                }
                HStack(spacing: 6) {
                    Text(conversation.lastMessage)
                        .font(Typo.body(-1))
                        .foregroundStyle(Palette.secondary)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    if conversation.unreadCount > 0 { MessagesUnreadDot() }
                }
            }
            .padding(.bottom, 9)
            .overlay(alignment: .bottom) { Palette.hairline.frame(height: 1) }
        }
        .padding(.horizontal, Metrics.gutter)
        .padding(.top, 9)
        .contentShape(Rectangle())
    }
}

private struct MessagesOfficialRow: View {
    var conversation: Conversation

    private var tag: (text: String, background: Color, foreground: Color) {
        switch conversation.kind {
        case .system: ("系统", Palette.chip, Palette.secondary)
        case .marketing: ("活动", Palette.chip, Palette.secondary)
        default: ("官方", Palette.blueTint, Palette.blueText)
        }
    }

    private var icon: String {
        switch conversation.kind {
        case .system: "shield"
        case .marketing: "megaphone"
        default: "checkmark.seal"
        }
    }

    var body: some View {
        let tag = tag
        let neutral = conversation.kind != .official
        HStack(alignment: .center, spacing: 11) {
            ZStack {
                RoundedRectangle(cornerRadius: 10).fill(neutral ? Palette.chip : Palette.blueTint)
                Image(systemName: icon)
                    .font(.system(size: 17))
                    .foregroundStyle(neutral ? Palette.body : Palette.blueText)
                // Official accounts have a real logo; show it instead of the generic icon.
                if conversation.kind == .official, let url = conversation.peer.avatarURL {
                    ZhihuImage(url: url)
                }
            }
            .frame(width: 38, height: 38)
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(conversation.peer.name)
                        .font(Typo.body(1.5)).fontWeight(.semibold)
                        .foregroundStyle(Palette.ink)
                        .lineLimit(1)
                    Text(tag.text)
                        .font(.system(size: 10))
                        .padding(.horizontal, 5)
                        .frame(height: 15)
                        .background(tag.background, in: RoundedRectangle(cornerRadius: 3))
                        .foregroundStyle(tag.foreground)
                    Spacer(minLength: 0)
                    if let date = conversation.date {
                        Text(MessagesTime.listStamp(date)).font(Typo.meta).foregroundStyle(Palette.secondary)
                    }
                }
                HStack(spacing: 6) {
                    Text(conversation.lastMessage)
                        .font(Typo.body(-1))
                        .foregroundStyle(Palette.secondary)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    if conversation.unreadCount > 0 { MessagesUnreadDot() }
                }
            }
            .padding(.bottom, 9)
            .overlay(alignment: .bottom) { Palette.hairline.frame(height: 1) }
        }
        .padding(.horizontal, Metrics.gutter)
        .padding(.top, 9)
        .contentShape(Rectangle())
    }
}
