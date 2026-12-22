import Foundation

/// Unread total for the 通知 tile and the 我的 tab badge: notification categories plus
/// unread conversations (marketing inboxes excluded, they would never go quiet).
@MainActor
@Observable
final class UnreadCenter {
    static let shared = UnreadCenter()

    private(set) var total = 0
    private var lastRefresh: Date?
    private var refreshTask: Task<Void, Never>?

    func update(from center: MessageCenter) {
        let notifications = center.unread.values.reduce(0, +)
        let messages = center.conversations
            .filter { $0.kind != .marketing }
            .reduce(0) { $0 + $1.unreadCount }
        total = notifications + messages
    }

    func clear() {
        refreshTask?.cancel()
        refreshTask = nil
        total = 0
        lastRefresh = nil
    }

    /// Best-effort lightweight badge check; coalesced and throttled so foreground blips don't spam requests.
    func refresh(using zhihu: any ZhihuService, loggedIn: Bool, force: Bool = false) async {
        guard loggedIn else { total = 0; return }
        if let refreshTask {
            await refreshTask.value
            return
        }
        if !force, let lastRefresh, Date().timeIntervalSince(lastRefresh) < 180 { return }
        lastRefresh = Date()
        let task = Task { @MainActor [weak self] in
            if let center = try? await zhihu.unreadMessageCenter() {
                self?.update(from: center)
            }
            self?.refreshTask = nil
        }
        refreshTask = task
        await task.value
    }
}
