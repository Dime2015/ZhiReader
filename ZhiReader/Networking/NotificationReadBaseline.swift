import Foundation

/// Some category counters never drop after `readall` (「新增关注」 also counts subscription updates
/// and sits at 99+). After the user marks a category read we remember the server count at that
/// moment and only show what came in on top of it. When the server count falls below the baseline
/// (readall cleared the real items) the baseline is lowered to that count and 0 is shown: a decrease
/// is never a new notification, and anything arriving later counts on top of the lowered baseline.
enum NotificationReadBaseline {
    private static let baselineKey = "notifications.readBaseline"
    private static let lastRawKey = "notifications.lastRawUnread"
    /// Guards the read-modify-write on UserDefaults (called from background executors).
    private static let lock = NSLock()

    /// Records the raw counters and returns the ones to display.
    static func apply(_ raw: [NotificationCategory: Int], defaults: UserDefaults = .standard) -> [NotificationCategory: Int] {
        lock.lock()
        defer { lock.unlock() }
        let oldBaseline = load(baselineKey, defaults)
        var baseline = oldBaseline
        var shown: [NotificationCategory: Int] = [:]
        for (category, count) in raw {
            let base = baseline[category.rawValue] ?? 0
            if count < base {
                baseline[category.rawValue] = count
                shown[category] = 0
            } else {
                shown[category] = count - base
            }
        }
        if baseline != oldBaseline { defaults.set(baseline, forKey: baselineKey) }
        let newRaw = Dictionary(uniqueKeysWithValues: raw.map { ($0.key.rawValue, $0.value) })
        if newRaw != load(lastRawKey, defaults) { defaults.set(newRaw, forKey: lastRawKey) }
        return shown
    }

    static func markRead(_ categories: [NotificationCategory], defaults: UserDefaults = .standard) {
        lock.lock()
        defer { lock.unlock() }
        let lastRaw = load(lastRawKey, defaults)
        var baseline = load(baselineKey, defaults)
        for category in categories {
            baseline[category.rawValue] = lastRaw[category.rawValue] ?? 0
        }
        defaults.set(baseline, forKey: baselineKey)
    }

    /// Forgets the baseline and last raw counters (logout: they belong to the previous account).
    static func reset(defaults: UserDefaults = .standard) {
        lock.lock()
        defer { lock.unlock() }
        defaults.removeObject(forKey: baselineKey)
        defaults.removeObject(forKey: lastRawKey)
    }

    private static func load(_ key: String, _ defaults: UserDefaults) -> [String: Int] {
        defaults.dictionary(forKey: key) as? [String: Int] ?? [:]
    }
}
