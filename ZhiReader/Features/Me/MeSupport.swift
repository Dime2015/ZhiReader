import SwiftUI

// Shared pieces of the 我的 tab: number formatting, cover, glass button, card chrome.

enum MeFormat {
    /// 3402 → "3,402", 12345 → "1.2 万", 230000000 → "2.3 亿"; nil → "–".
    static func count(_ n: Int?) -> String {
        guard let n else { return "–" }
        return CountFormat.string(n)
    }

    /// The label a notification category carries on 我的 (the hub says 收藏, here it reads as who did what).
    static func tileLabel(_ category: NotificationCategory) -> String {
        category == .favorite ? "收藏了我" : category.label
    }

    /// Order of the four tiles on 我的.
    static let tileCategories: [NotificationCategory] = [.comment, .like, .follow, .favorite]
}

extension View {
    /// Round glass button background: Liquid Glass on iOS 26, a thin material before.
    @ViewBuilder
    func meGlassCircle(size: CGFloat) -> some View {
        if #available(iOS 26, *) {
            self.frame(width: size, height: size)
                .glassEffect(.regular.interactive(), in: Circle())
        } else {
            self.frame(width: size, height: size)
                .background(.ultraThinMaterial, in: Circle())
                .overlay(Circle().strokeBorder(Palette.hairline, lineWidth: 0.5))
        }
    }
}

/// Profile cover: the user's image (muted) or a soft blue-grey gradient, fading into the page background.
struct MeCover: View {
    var url: URL?
    var height: CGFloat
    /// Logged-out: the same cover, quieter.
    var faded = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        LinearGradient(
            colors: [Color(light: 0xB7C7DA, dark: 0x2B3748), Color(light: 0xDCE5EF, dark: 0x1D2531)],
            startPoint: .topLeading, endPoint: .bottomTrailing
        )
        .frame(height: height)
        .overlay {
            if let url, !faded {
                ZhihuImage(url: url, maxPixel: 1200).saturation(0.6)
                Palette.groupedBackground.opacity(scheme == .dark ? 0.35 : 0.12)
            }
        }
        .overlay(alignment: .bottom) {
            LinearGradient(colors: [Palette.groupedBackground.opacity(0), Palette.groupedBackground],
                           startPoint: .top, endPoint: .bottom)
                .frame(height: height * 0.62)
        }
        .overlay { if faded { Palette.groupedBackground.opacity(0.45) } }
        .clipped()
        .accessibilityHidden(true)
    }
}

/// White (surface) rounded card with an optional title row.
struct MeCard<Content: View, Trailing: View>: View {
    var title: String
    @ViewBuilder var trailing: () -> Trailing
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(title)
                    .font(Typo.sans(13, weight: .semibold))
                    .foregroundStyle(Palette.ink)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                trailing()
            }
            .padding(.horizontal, 14)
            .padding(.top, 12)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.surface, in: RoundedRectangle(cornerRadius: 14))
    }
}

extension MeCard where Trailing == EmptyView {
    init(title: String, @ViewBuilder content: @escaping () -> Content) {
        self.init(title: title, trailing: { EmptyView() }, content: content)
    }
}
