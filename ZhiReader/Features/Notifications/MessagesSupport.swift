import SwiftUI

/// Hands the environment's service to a view that needs it in `init` (to build a `PagedLoader`).
struct MessagesEnv<Content: View>: View {
    @Environment(\.zhihu) private var zhihu
    @ViewBuilder var content: (any ZhihuService) -> Content

    var body: some View { content(zhihu) }
}

/// Loading / error / empty state drawn over a list while it has no rows.
struct MessagesStateOverlay<Item: Identifiable>: View {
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
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }
}

/// Overlapping round avatars with a white ring (最多 3 个).
struct MessagesAvatarStack: View {
    var authors: [Author]
    var size: CGFloat = 20

    var body: some View {
        HStack(spacing: -6) {
            ForEach(Array(authors.prefix(3).enumerated()), id: \.offset) { _, author in
                AvatarView(author: author, size: size)
                    .overlay(Circle().stroke(Palette.background, lineWidth: 1.5))
            }
        }
        .accessibilityHidden(true)
    }
}

/// Small unread dot.
struct MessagesUnreadDot: View {
    var size: CGFloat = 7
    var body: some View {
        Circle().fill(Palette.blue).frame(width: size, height: size).accessibilityLabel("未读")
    }
}

/// Full date-time labels for chat separators and the hub list.
enum MessagesTime {
    private static func formatter(_ format: String) -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = format
        return f
    }

    private static let clock = formatter("HH:mm")
    private static let monthDay = formatter("M 月 d 日")
    private static let yearMonthDay = formatter("yyyy 年 M 月 d 日")
    private static let weekday = formatter("EEE")

    /// Thread separator: "09:02", "昨天 09:02", "10 月 29 日 21:14".
    static func separator(_ date: Date) -> String {
        let calendar = Calendar.current
        let time = clock.string(from: date)
        if calendar.isDateInToday(date) { return time }
        if calendar.isDateInYesterday(date) { return "昨天 \(time)" }
        if calendar.component(.year, from: date) == calendar.component(.year, from: Date()) {
            return "\(monthDay.string(from: date)) \(time)"
        }
        return "\(yearMonthDay.string(from: date)) \(time)"
    }

    /// Conversation list stamp: "09:02", "昨天", "周一", "10 月 29 日".
    static func listStamp(_ date: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(date) { return clock.string(from: date) }
        if calendar.isDateInYesterday(date) { return "昨天" }
        if let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: Date())).day, days < 7 {
            return weekday.string(from: date)
        }
        if calendar.component(.year, from: date) == calendar.component(.year, from: Date()) {
            return monthDay.string(from: date)
        }
        return yearMonthDay.string(from: date)
    }
}
