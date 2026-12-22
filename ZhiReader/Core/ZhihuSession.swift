import Foundation
import os
import Security

/// Login state and the cookie jar. Cookies live in the Keychain only.
@MainActor
@Observable
final class ZhihuSession {
    struct CookieSnapshot: Sendable {
        var cookies: [String: String]
        var cookieHeader: String
        var generation: Int
        var isLoggedIn: Bool
    }

    static let shared = ZhihuSession()

    enum State: Equatable {
        case loggedOut
        case guest
        case loggedIn
    }

    private(set) var state: State {
        didSet { publishCookieSnapshot() }
    }
    @ObservationIgnored private(set) var cookies: [String: String] {
        didSet { publishCookieSnapshot() }
    }
    var me: Me?

    /// Bumped on logout, login and trial-login changes. The HTTP client captures it when a request
    /// is sent and drops that response's Set-Cookie if it changed meanwhile, so a late response
    /// cannot write cookies back into a session that has logged out or switched account.
    @ObservationIgnored private(set) var generation = 0
    /// While a manual login is being checked, cookies are used in memory only (see `beginTrialLogin`).
    @ObservationIgnored private var isTrial = false
    @ObservationIgnored private var cookiesBeforeTrial: [String: String] = [:]
    @ObservationIgnored private let cookieLock: OSAllocatedUnfairLock<CookieSnapshot>

    var isLoggedIn: Bool { state == .loggedIn }
    var dc0: String? { cookies["d_c0"] }

    private init() {
        let stored = Keychain.loadCookies()
        let initialState: State
        if stored["z_c0"] != nil {
            initialState = .loggedIn
        } else if UserDefaults.standard.bool(forKey: "guestMode") {
            initialState = .guest
        } else {
            initialState = .loggedOut
        }
        cookies = stored
        state = initialState
        cookieLock = OSAllocatedUnfairLock(initialState: Self.makeSnapshot(
            cookies: stored,
            generation: 0,
            isLoggedIn: initialState == .loggedIn
        ))
    }

    private func publishCookieSnapshot() {
        let snapshot = Self.makeSnapshot(cookies: cookies, generation: generation, isLoggedIn: state == .loggedIn)
        cookieLock.withLock { $0 = snapshot }
    }

    nonisolated func cookieSnapshot() -> CookieSnapshot {
        cookieLock.withLock { $0 }
    }

    private nonisolated static func makeSnapshot(cookies: [String: String], generation: Int, isLoggedIn: Bool) -> CookieSnapshot {
        let header = cookies.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: "; ")
        return CookieSnapshot(cookies: cookies, cookieHeader: header, generation: generation, isLoggedIn: isLoggedIn)
    }

    /// Called by the login screens once `z_c0` is present.
    func completeLogin(cookies newCookies: [String: String]) {
        let wasTrial = isTrial
        isTrial = false
        cookiesBeforeTrial = [:]
        generation &+= 1
        // A trial login already fetched `me` for these cookies; otherwise it may belong to another account.
        if !wasTrial { me = nil }
        cookies.merge(newCookies) { _, new in new }
        Keychain.saveCookiesAsync(cookies)
        UserDefaults.standard.set(false, forKey: "guestMode")
        state = .loggedIn
    }

    /// Use `trialCookies` for requests without changing `state` or the Keychain, so a manually
    /// entered login can be checked with `/me` first. Finish with `completeLogin` or `cancelTrialLogin`.
    func beginTrialLogin(cookies trialCookies: [String: String]) {
        if !isTrial { cookiesBeforeTrial = cookies }
        isTrial = true
        generation &+= 1
        cookies = trialCookies
    }

    /// Restores the cookies from before `beginTrialLogin`.
    func cancelTrialLogin() {
        guard isTrial else { return }
        isTrial = false
        generation &+= 1
        cookies = cookiesBeforeTrial
        cookiesBeforeTrial = [:]
        me = nil
    }

    /// Merge cookies set by responses (e.g. refreshed d_c0) without changing state.
    func updateCookies(_ newCookies: [String: String]) {
        guard let merged = Self.merging(newCookies, into: cookies) else { return }
        cookies = merged
        if !isTrial { Keychain.saveCookiesAsync(merged) }
    }

    func continueAsGuest() {
        UserDefaults.standard.set(true, forKey: "guestMode")
        state = .guest
    }

    /// Shows the login screen without deleting any local data (history, scroll positions, drafts).
    /// A guest just leaves guest mode; a logged-in user whose cookies went stale drops only the cookies and `me`.
    func requireLogin() {
        isTrial = false
        cookiesBeforeTrial = [:]
        generation &+= 1
        cookies = [:]
        me = nil
        Keychain.saveCookiesAsync([:])
        UserDefaults.standard.set(false, forKey: "guestMode")
        state = .loggedOut
    }

    /// Real logout: drops the cookies and everything stored per account on this device.
    func logout() {
        requireLogin()
        StateRestoration.shared.clearAll()
        LocalHistoryStore.shared.clearAll()
        SearchHistoryStore.clear()
        NotificationReadBaseline.reset()
        UnreadCenter.shared.clear()
        URLCache.shared.removeAllCachedResponses()
        ReaderImageLoader.clearMemoryCache()
        CommentComposerModel.clearAll()
        OwnedCollections.reset()
    }

    var cookieHeader: String {
        cookies.map { "\($0.key)=\($0.value)" }.joined(separator: "; ")
    }

    /// `old` with `new` merged in, or nil when that changes nothing (so the Keychain is not rewritten).
    nonisolated static func merging(_ new: [String: String], into old: [String: String]) -> [String: String]? {
        guard !new.isEmpty else { return nil }
        let merged = old.merging(new) { _, latest in latest }
        return merged == old ? nil : merged
    }
}

enum Keychain {
    private static let service = "com.zhireader.app"
    private static let account = "zhihu-cookies"
    private static let ioQueue = DispatchQueue(label: "ZhiReader.Keychain.io", qos: .utility)
    private static let seqLock = OSAllocatedUnfairLock(initialState: 0)

    static func saveCookiesAsync(_ cookies: [String: String]) {
        let seq = seqLock.withLock { current -> Int in
            current &+= 1
            return current
        }
        ioQueue.async {
            let latest = seqLock.withLock { $0 }
            guard seq == latest else { return }
            saveCookies(cookies)
        }
    }

    static func loadCookies() -> [String: String] {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
        ]
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data,
              let cookies = try? JSONDecoder().decode([String: String].self, from: data)
        else { return [:] }
        return cookies
    }

    /// Updates the stored item in place (adding it the first time); an empty jar deletes it.
    /// Returns whether the Keychain now holds `cookies`.
    @discardableResult
    static func saveCookies(_ cookies: [String: String]) -> Bool {
        let base: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        guard !cookies.isEmpty else {
            let status = SecItemDelete(base as CFDictionary)
            return status == errSecSuccess || status == errSecItemNotFound
        }
        guard let data = try? JSONEncoder().encode(cookies) else { return false }
        let attributes: [String: Any] = [kSecValueData as String: data]
        var status = SecItemUpdate(base as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            var add = base
            add[kSecValueData as String] = data
            add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            status = SecItemAdd(add as CFDictionary, nil)
        }
        return status == errSecSuccess
    }
}
