import SwiftUI

/// Design tokens shared by every screen. Values mirror the design canvas; every token
/// adapts to light / dark ("深灰": blue-tinted charcoal, brighter blue accent).
/// Never hard-code colours in views — add a token here instead.
enum Palette {
    /// Page background (lists, reader chrome around content).
    static let background = Color(light: 0xFFFFFF, dark: 0x111317)
    /// Raised surfaces: grouped-list cells, sheets, floating bars.
    static let surface = Color(light: 0xFFFFFF, dark: 0x1C1F25)
    static let ink = Color(light: 0x1A1A1A, dark: 0xE6E8EB)
    static let body = Color(light: 0x222222, dark: 0xD3D6DA)
    static let secondary = Color(light: 0x6B6B6B, dark: 0x9097A1)
    /// Quieter than `secondary` but still ≥ 4.5:1 on the background: counts, chevrons, placeholders.
    /// Use this instead of `secondary.opacity(…)`.
    static let tertiary = Color(light: 0x767676, dark: 0x8A919B)
    static let hairline = Color(light: 0xEDEDED, dark: 0x262A31)
    /// Stronger outline (outlined buttons, tags).
    static let outline = Color(light: 0xD6D6D6, dark: 0x3A3F47)
    static let chip = Color(light: 0xF2F2F0, dark: 0x262A31)
    static let groupedBackground = Color(light: 0xF6F6F4, dark: 0x0B0D10)
    static let blue = Color(light: 0x056DE8, dark: 0x4C93FF)
    static let blueText = Color(light: 0x0558C6, dark: 0x8DB8FF)
    static let blueTint = Color(light: 0xEAF2FE, dark: 0x1B2B44)
    /// Text/icons on a `blue` fill.
    static let onBlue = Color(light: 0xFFFFFF, dark: 0x0B0D10)
    /// Accent text on the inverted (ink-filled) toast capsule, e.g. its 撤销 button.
    static let inverseAccent = Color(light: 0x8DB8FF, dark: 0x056DE8)
    /// Filled 收藏 star: darker amber on light backgrounds for contrast, the bright one in dark.
    static let favoriteStar = Color(light: 0xC77700, dark: 0xF2A100)
    /// `favoriteStar` for a surface whose darkness is known (reader themes).
    static func favoriteStarColor(dark: Bool) -> Color { Color(hex: dark ? 0xF2A100 : 0xC77700) }
    /// History row type badges (one colour per content kind).
    static let badgeArticle = Color(light: 0xC77700, dark: 0xC77700)
    static let badgePin = Color(light: 0x0E9A70, dark: 0x0E9A70)
    static let badgeQuestion = Color(light: 0x7B61FF, dark: 0x7B61FF)
    static let badgePerson = Color(light: 0xF2557A, dark: 0xF2557A)
    static let badgeVideo = Color(light: 0xEF5B3C, dark: 0xEF5B3C)
    static let badgeDaily = Color(light: 0x1E8FA5, dark: 0x1E8FA5)
    static let badgeOther = Color(light: 0x8A8A8A, dark: 0x6B717B)
    static let highlight = Color(light: 0xFCEFA1, dark: 0x5A4E22)
    static let destructive = Color(light: 0xB83A2B, dark: 0xF07A6A)
    /// Initial letter on placeholder avatars / tiles.
    static let avatarText = Color(light: 0x4A4235, dark: 0xC9CDD3)
    static let thumbTones: [Color] = [
        Color(light: 0xDDE3E6, dark: 0x252A31), Color(light: 0xE9E4DA, dark: 0x2B2A27),
        Color(light: 0xE4E6DD, dark: 0x262B27), Color(light: 0xE2E0E8, dark: 0x28263A),
        Color(light: 0xE9DCCF, dark: 0x2E2722), Color(light: 0xE6E1D8, dark: 0x2A2724),
    ]
}

extension Color {
    /// A colour that resolves per trait collection (light / dark).
    init(light: UInt32, dark: UInt32) {
        self.init(uiColor: UIColor { traits in
            UIColor(Color(hex: traits.userInterfaceStyle == .dark ? dark : light))
        })
    }

    init(hex: UInt32, opacity: Double = 1) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: opacity
        )
    }
}

/// Typography helpers. Serif faces are system fonts that iOS downloads on demand
/// (see `FontManager`); until they arrive we fall back to PingFang.
enum Typo {
    static func serif(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        FontManager.shared.font(.song, size: size, weight: weight)
    }

    static func sans(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight)
    }

    // List typography follows the user's 外观与排版 settings. These are computed so
    // views re-render when the settings change.
    private static var settings: AppSettings { .shared }

    /// List title font, `offset` points larger/smaller than the user's title size.
    static func title(_ offset: CGFloat = 0, weight: Font.Weight = .bold) -> Font {
        FontManager.shared.font(settings.listTitleFont, size: settings.listTitleSize + offset, weight: weight)
    }

    /// List body (excerpt) font, `offset` points from the user's body size.
    static func body(_ offset: CGFloat = 0) -> Font {
        FontManager.shared.font(settings.listBodyFont, size: settings.listBodySize + offset)
    }

    /// Feed / list title.
    static var rowTitle: Font { title() }
    /// Feed / list excerpt.
    static var rowExcerpt: Font { body() }
    /// Meta line under a row.
    static var meta: Font { sans(max(10, settings.listBodySize - 1.5)) }
    /// Screen title (收藏, 历史 ...).
    static var screenTitle: Font { title(4) }
    /// Home channel switcher (推荐 / 关注 / 热榜 / 日报).
    static func channel(selected: Bool) -> Font {
        selected ? title(4) : title(0, weight: .regular)
    }
}

enum Metrics {
    static let gutter: CGFloat = 16
    static let rowVertical: CGFloat = 11
    static let thumb: CGFloat = 56
}

/// Corner radii. New code uses these; existing literals are left as they are.
enum Radius {
    static let xs: CGFloat = 4
    static let s: CGFloat = 8
    static let m: CGFloat = 12
    static let l: CGFloat = 16
}

/// A rectangle grown (centred) to at least `size` × `size`; never smaller than the view itself.
private struct MinimumHitShape: Shape {
    var size: CGFloat

    func path(in rect: CGRect) -> Path {
        let dx = min(0, (rect.width - size) / 2)
        let dy = min(0, (rect.height - size) / 2)
        return Path(rect.insetBy(dx: dx, dy: dy))
    }
}

extension View {
    /// Grows the tappable area of a small control (icon button, pill) to at least `size` × `size`
    /// without changing its layout: the content shape reaches past the frame. Apply it to the
    /// button's label.
    func hitTarget(_ size: CGFloat = 44) -> some View {
        contentShape(MinimumHitShape(size: size))
    }
}

/// Reader colour themes from the 排版设置 sheet.
enum ReaderTheme: String, CaseIterable, Identifiable, Codable {
    case white, sepia, gray, black
    var id: String { rawValue }

    var name: String {
        switch self {
        case .white: "白"
        case .sepia: "米"
        case .gray: "灰"
        case .black: "黑"
        }
    }

    var background: Color {
        switch self {
        case .white: Color(hex: 0xFFFFFF)
        case .sepia: Color(hex: 0xF4ECDD)
        case .gray: Color(hex: 0x3A3A3C)
        case .black: Color(hex: 0x111317) // same as the dark-mode page background
        }
    }

    var text: Color {
        switch self {
        case .white: Color(hex: 0x222222)
        case .sepia: Color(hex: 0x3A2E22)
        case .gray: Color(hex: 0xE6E6E6)
        case .black: Color(hex: 0xD3D6DA)
        }
    }

    var secondary: Color {
        switch self {
        case .white: Color(hex: 0x6B6B6B)
        case .sepia: Color(hex: 0x6E5F4E)
        case .gray: Color(hex: 0xB0B0B0)
        case .black: Color(hex: 0x9097A1)
        }
    }

    var hairline: Color {
        switch self {
        case .white: Color(hex: 0xE6E6E6)
        case .sepia: Color(hex: 0xDDD0BA)
        case .gray: Color(hex: 0x545457)
        case .black: Color(hex: 0x262A31)
        }
    }

    var panel: Color {
        switch self {
        case .white: Color(hex: 0xFFFFFF)
        case .sepia: Color(hex: 0xFBF6EC)
        case .gray: Color(hex: 0x2C2C2E)
        case .black: Color(hex: 0x1C1F25)
        }
    }

    var highlight: Color {
        switch self {
        case .white: Color(hex: 0xFCEFA1)
        case .sepia: Color(hex: 0xF1DC8E)
        case .gray: Color(hex: 0x6B5D2A)
        case .black: Color(hex: 0x4D4422)
        }
    }

    var accent: Color {
        switch self {
        case .white, .sepia: Palette.blue
        case .gray, .black: Color(hex: 0x4C93FF)
        }
    }

    /// Subtle full-bleed wash at the end of an answer (next-answer preview).
    var washBackground: Color {
        switch self {
        case .white: Color(hex: 0xF7F7F5)
        case .sepia: Color(hex: 0xECE3D2)
        case .gray: Color(hex: 0x343436)
        case .black: Color(hex: 0x16191F)
        }
    }

    /// Paper-harmonized soft tint for capsules, chips and quiet action fields.
    var chipFill: Color {
        switch self {
        case .white: Color.black.opacity(0.048)
        case .sepia: Color(hex: 0x5C462A).opacity(0.08)
        case .gray: Color.white.opacity(0.08)
        case .black: Color.white.opacity(0.07)
        }
    }

    var authorBadgeBackground: Color {
        isDark ? accent.opacity(0.16) : accent.opacity(0.10)
    }

    var authorBadgeForeground: Color {
        isDark ? Color(hex: 0x8DB8FF) : Color(hex: 0x0558C6)
    }

    var isDark: Bool { self == .gray || self == .black }
}
