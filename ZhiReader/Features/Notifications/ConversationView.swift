import SwiftUI

/// A private-message (or official inbox) thread.
struct ConversationView: View {
    var peerID: String
    var name: String

    var body: some View {
        MessagesEnv { service in MessagesThread(peerID: peerID, name: name, service: service) }
    }
}

/// Rows of the flipped chat list: newest message first, a time separator after the message it precedes.
private enum MessagesThreadRow: Identifiable {
    case message(PrivateMessage)
    case time(id: String, text: String)

    var id: String {
        switch self {
        case .message(let message): "m-\(message.id)"
        case .time(let id, _): "t-\(id)"
        }
    }
}

private struct MessagesThread: View {
    let peerID: String
    let name: String
    let service: any ZhihuService

    @Environment(\.scenePhase) private var scenePhase
    @State private var loader: PagedLoader<PrivateMessage>
    /// Messages sent from this screen, newest first, until the server list includes them.
    @State private var sent: [PrivateMessage] = []
    /// Messages found by polling that the loaded pages don't have yet, newest first.
    @State private var incoming: [PrivateMessage] = []
    /// Polled messages waiting while the user reads older ones (merged once they are back at the newest).
    @State private var held: [PrivateMessage] = []
    @State private var atNewest = true
    @State private var linkCache = MessagesLinkCache()
    @State private var sendGate = MessagesSendGate()
    @State private var pollResetNonce = 0

    private struct PollKey: Equatable {
        var scenePhase: ScenePhase
        var nonce: Int
    }

    init(peerID: String, name: String, service: any ZhihuService) {
        self.peerID = peerID
        self.name = name
        self.service = service
        _loader = State(initialValue: PagedLoader { next in
            try await service.conversationMessages(peerID: peerID, next: next)
        })
    }

    /// Official inboxes (negative ids) are read-only.
    private var canSend: Bool { !peerID.hasPrefix("-") }

    /// A 32-hex id is a member id, which `PersonView` accepts.
    private var personToken: String? {
        peerID.count == 32 && peerID.allSatisfy(\.isHexDigit) ? peerID : nil
    }

    private var newestFirst: [PrivateMessage] {
        let loaded = Set(loader.items.map(\.id))
        let fresh = incoming.filter { !loaded.contains($0.id) }
        let known = loaded.union(fresh.map(\.id))
        return sent.filter { !known.contains($0.id) } + fresh + loader.items
    }

    private var rows: [MessagesThreadRow] {
        let messages = newestFirst
        var result: [MessagesThreadRow] = []
        for (index, message) in messages.enumerated() {
            result.append(.message(message))
            let older = index + 1 < messages.count ? messages[index + 1] : nil
            guard let date = message.date else { continue }
            if let olderDate = older?.date {
                if date.timeIntervalSince(olderDate) > 300 {
                    result.append(.time(id: message.id, text: MessagesTime.separator(date)))
                }
            } else if loader.isEnd {
                result.append(.time(id: message.id, text: MessagesTime.separator(date)))
            }
        }
        return result
    }

    var body: some View {
        VStack(spacing: 0) {
            thread
            if canSend {
                MessagesComposer(peerID: peerID, service: service, gate: sendGate) {
                    sent.insert($0, at: 0)
                    pollResetNonce &+= 1
                }
            }
        }
        .background(Palette.groupedBackground)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                if let personToken {
                    NavigationLink(value: Route.person(urlToken: personToken)) { titleLabel }.buttonStyle(.plain)
                } else {
                    titleLabel
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button { Task { await loader.refresh() } } label: { Image(systemName: "arrow.clockwise") }
                    .accessibilityLabel("刷新")
            }
        }
        .task { await loader.loadFirst() }
        .task(id: PollKey(scenePhase: scenePhase, nonce: pollResetNonce)) { await pollLoop() }
        .onChange(of: loader.revision) { _, _ in reconcile() }
        .onChange(of: atNewest) { _, isNewest in
            guard isNewest, !held.isEmpty else { return }
            incoming = held + incoming
            held = []
        }
    }

    // MARK: Polling

    /// While the screen is visible, interactive, and active: poll with backoff (20 -> 30 -> 60 -> 120s).
    private func pollLoop() async {
        guard canSend, scenePhase == .active else { return }
        let intervals = [20, 30, 60, 120]
        var step = 0
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(intervals[step]))
            guard !Task.isCancelled else { return }
            let gotFresh = await pollOnce()
            step = gotFresh ? 0 : min(step + 1, intervals.count - 1)
        }
    }

    @discardableResult
    private func pollOnce() async -> Bool {
        guard !sendGate.isSending, !loader.isLoading, !loader.items.isEmpty else { return false }
        guard let page = try? await service.conversationMessages(peerID: peerID, next: nil), !Task.isCancelled else { return false }
        let known = Set(loader.items.map(\.id) + incoming.map(\.id) + held.map(\.id))
        let fresh = page.items.filter { !known.contains($0.id) }
        guard !fresh.isEmpty else { return false }
        // Not at the newest message: don't shift what the user is reading.
        if atNewest { incoming = fresh + incoming } else { held = fresh + held }
        reconcile()
        return true
    }

    /// Server copies replace local echoes and already-loaded polled messages.
    private func reconcile() {
        let loadedIDs = Set(loader.items.map(\.id))
        if incoming.contains(where: { loadedIDs.contains($0.id) }) { incoming.removeAll { loadedIDs.contains($0.id) } }
        if held.contains(where: { loadedIDs.contains($0.id) }) { held.removeAll { loadedIDs.contains($0.id) } }
        let pruned = MessagesLocalEcho.pruned(sent, against: incoming + loader.items)
        if pruned.count != sent.count { sent = pruned }
    }

    private var titleLabel: some View {
        Text(name.isEmpty ? "私信" : name)
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(Palette.ink)
            .lineLimit(1)
    }

    // MARK: Thread

    private var thread: some View {
        let rows = rows
        return ScrollView {
            // Flipped so the newest message sits at the bottom and older pages append at the visual top.
            LazyVStack(spacing: 8) {
                ForEach(rows) { row in
                    Group {
                        switch row {
                        case .message(let message):
                            MessagesBubble(message: message, cache: linkCache)
                        case .time(_, let text):
                            Text(text)
                                .font(.system(size: 10.5))
                                .foregroundStyle(Palette.secondary)
                                .padding(.vertical, 4)
                                .frame(maxWidth: .infinity)
                        }
                    }
                    .scaleEffect(y: -1)
                    .onAppear {
                        if case .message(let message) = row { loader.loadMoreIfNeeded(after: message) }
                    }
                }
                PagingFooter(loader: loader).scaleEffect(y: -1)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
        }
        .onScrollGeometryChange(for: Bool.self) { geometry in
            geometry.contentOffset.y + geometry.contentInsets.top < 60
        } action: { _, isNewest in
            atNewest = isNewest
        }
        .scaleEffect(y: -1)
        .scrollDismissesKeyboard(.interactively)
        .overlay {
            if rows.isEmpty { emptyState }
        }
    }

    @ViewBuilder private var emptyState: some View {
        if let error = loader.error {
            VStack(spacing: 8) {
                StateMessage(error: error) {
                    Task { await loader.refresh() }
                }
                if let web = URL(string: "https://www.zhihu.com/inbox/\(peerID)") {
                    Button("在浏览器中打开") { UIApplication.shared.open(web) }
                        .font(.system(size: 13))
                        .foregroundStyle(Palette.blue)
                        .padding(.bottom, 24)
                }
            }
        } else if loader.isEnd && !loader.isLoading {
            StateMessage(title: "暂无消息", message: canSend ? "发一条私信开始聊天。" : "")
        } else {
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

/// Lets the thread know a send is running without re-rendering it (plain reference, not observed).
private final class MessagesSendGate {
    var isSending = false
}

// MARK: - Composer

/// Text field + send button. Owns the draft, so typing re-renders only this view, not the thread.
private struct MessagesComposer: View {
    let peerID: String
    let service: any ZhihuService
    let gate: MessagesSendGate
    var onSent: (PrivateMessage) -> Void

    @State private var draft = ""
    @State private var isSending = false
    @State private var sendError: String?
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 0) {
            if let sendError {
                Text(sendError)
                    .font(.system(size: 12))
                    .foregroundStyle(Palette.destructive)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16).padding(.vertical, 6)
                    .background(Palette.surface)
                    .accessibilityLabel("发送失败：\(sendError)")
            }
            HStack(spacing: 8) {
                TextField("发私信…", text: $draft, axis: .vertical)
                    .font(.system(size: 13))
                    .lineLimit(1...4)
                    .focused($focused)
                    .padding(.horizontal, 12)
                    .frame(minHeight: 36)
                    .background(Palette.chip, in: RoundedRectangle(cornerRadius: 18))
                    .accessibilityLabel("输入私信")
                    .onChange(of: draft) { _, _ in sendError = nil }
                Button { send() } label: {
                    Group {
                        if isSending {
                            ProgressView().tint(Palette.onBlue)
                        } else {
                            Text("发送").font(.system(size: 13, weight: .semibold))
                        }
                    }
                    .foregroundStyle(Palette.onBlue)
                    .frame(minWidth: 56)
                    .frame(height: 36)
                    .background(canSubmit ? Palette.blue : Palette.blue.opacity(0.4), in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(!canSubmit)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Palette.surface)
            .overlay(alignment: .top) { Palette.hairline.frame(height: 1) }
        }
    }

    private var canSubmit: Bool {
        !isSending && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func send() {
        let text = draft
        guard canSubmit else { return }
        isSending = true
        gate.isSending = true
        sendError = nil
        Task {
            defer { isSending = false; gate.isSending = false }
            do {
                let message = try await service.sendMessage(peerID: peerID, text: text)
                onSent(message)
                // Keep whatever was typed while the request ran.
                draft = CommentDraftRule.remainder(current: draft, sent: text)
            } catch {
                sendError = error.userMessage
            }
        }
    }
}

// MARK: - Bubble

private struct MessagesBubble: View {
    var message: PrivateMessage
    let cache: MessagesLinkCache

    var body: some View {
        HStack(spacing: 0) {
            if message.isMine { Spacer(minLength: 56) }
            Text(cache.attributed(for: message))
                .font(Typo.body(1))
                .lineSpacing(3)
                .foregroundStyle(message.isMine ? Palette.onBlue : Palette.ink)
                .textSelection(.enabled)
                .padding(.horizontal, 11)
                .padding(.vertical, 8)
                .background(message.isMine ? Palette.blue : Palette.surface, in: shape)
                .overlay { if !message.isMine { shape.stroke(Palette.hairline) } }
            if !message.isMine { Spacer(minLength: 56) }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(message.isMine ? "我" : "对方")：\(message.text)")
    }

    private var shape: UnevenRoundedRectangle {
        UnevenRoundedRectangle(
            topLeadingRadius: 14,
            bottomLeadingRadius: message.isMine ? 14 : 4,
            bottomTrailingRadius: message.isMine ? 4 : 14,
            topTrailingRadius: 14
        )
    }
}
