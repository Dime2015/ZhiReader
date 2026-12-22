import SwiftUI
import UIKit

/// The three alternate-icon choices. 浅色 is the primary `AppIcon` set (which iOS itself restyles for a dark or
/// tinted Home Screen); 深色 and 单色 are the `AppIconDark` / `AppIconMono` sets listed in
/// `ASSETCATALOG_COMPILER_ALTERNATE_APPICON_NAMES`.
enum AppIconChoice: String, CaseIterable, Identifiable {
    case light, dark, mono
    var id: String { rawValue }

    var label: String {
        switch self {
        case .light: "浅色"
        case .dark: "深色"
        case .mono: "单色"
        }
    }

    /// Name passed to `setAlternateIconName`; nil is the primary icon.
    var alternateName: String? {
        switch self {
        case .light: nil
        case .dark: "AppIconDark"
        case .mono: "AppIconMono"
        }
    }

    /// Preview image in the asset catalog.
    var previewName: String {
        switch self {
        case .light: "IconPreviewLight"
        case .dark: "IconPreviewDark"
        case .mono: "IconPreviewMono"
        }
    }

    init(alternateName: String?) {
        self = Self.allCases.first { $0.alternateName == alternateName } ?? .light
    }
}

/// 外观 card: appearance mode previews, then the App 图标 tiles.
struct SettingsAppearanceCard: View {
    @Environment(AppSettings.self) private var settings
    @State private var icon = AppIconChoice(alternateName: UIApplication.shared.alternateIconName)
    @State private var iconFailed = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 10) {
                ForEach(AppearanceMode.allCases) { mode in
                    AppearanceModeCard(mode: mode, selected: settings.appearance == mode) {
                        settings.appearance = mode
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .padding(.horizontal, SettingsMetrics.inset)
            .padding(.top, 14)
            .padding(.bottom, 12)

            if UIApplication.shared.supportsAlternateIcons {
                SettingsDivider()
                VStack(alignment: .leading, spacing: 10) {
                    Text("App 图标")
                        .font(Typo.sans(14.5))
                        .foregroundStyle(Palette.ink)
                    HStack(spacing: 10) {
                        ForEach(AppIconChoice.allCases) { choice in
                            iconTile(choice)
                                .frame(maxWidth: .infinity)
                        }
                    }
                }
                .padding(.horizontal, SettingsMetrics.inset)
                .padding(.vertical, 12)
            }
        }
        .alert("无法更换图标", isPresented: $iconFailed) {
            Button("好", role: .cancel) {}
        }
    }

    private func iconTile(_ choice: AppIconChoice) -> some View {
        let selected = icon == choice
        return Button {
            select(choice)
        } label: {
            VStack(spacing: 7) {
                Image(choice.previewName)
                    .resizable()
                    .frame(width: 56, height: 56)
                    .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).stroke(Palette.hairline, lineWidth: 1))
                    .padding(3)
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .stroke(selected ? Palette.blue : Color.clear, lineWidth: 2)
                    )
                Text(choice.label)
                    .font(Typo.sans(12.5, weight: selected ? .semibold : .regular))
                    .foregroundStyle(selected ? Palette.blue : Palette.ink)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("App 图标 \(choice.label)")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func select(_ choice: AppIconChoice) {
        guard choice != icon else { return }
        UIApplication.shared.setAlternateIconName(choice.alternateName) { error in
            DispatchQueue.main.async {
                if error == nil {
                    icon = choice
                } else {
                    iconFailed = true
                }
            }
        }
    }
}

/// A small phone-shaped preview of one appearance mode (浅色 / 深色 / 跟随系统) with its label below.
struct AppearanceModeCard: View {
    var mode: AppearanceMode
    var selected: Bool
    var action: () -> Void

    // The previews depict each mode, so their colours are fixed and do not follow the current appearance.
    private struct Scheme {
        var background: Color
        var ink: Color
        var sub: Color
    }

    private static let light = Scheme(background: Color(hex: 0xFFFFFF), ink: Color(hex: 0x1A1A1A), sub: Color(hex: 0xD6D6D6))
    private static let dark = Scheme(background: Color(hex: 0x111317), ink: Color(hex: 0xE6E8EB), sub: Color(hex: 0x3A3F47))

    var body: some View {
        Button(action: action) {
            VStack(spacing: 8) {
                preview
                    .frame(width: 74, height: 108)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Palette.outline.opacity(0.7), lineWidth: 1))
                    .padding(3)
                    .overlay(
                        RoundedRectangle(cornerRadius: 15, style: .continuous)
                            .stroke(selected ? Palette.blue : Color.clear, lineWidth: 2)
                    )
                Text(mode.label)
                    .font(Typo.sans(12.5, weight: selected ? .semibold : .regular))
                    .foregroundStyle(selected ? Palette.blue : Palette.ink)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(mode.label)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    @ViewBuilder
    private var preview: some View {
        switch mode {
        case .light:
            page(Self.light)
        case .dark:
            page(Self.dark)
        case .system:
            // Half light / half dark: draw both full pages and reveal each with a half-width mask.
            ZStack {
                page(Self.dark)
                page(Self.light)
                    .mask(alignment: .leading) { Rectangle().frame(width: 37) }
            }
        }
    }

    private func page(_ scheme: Scheme) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            line(scheme.ink, height: 5, width: 0.7)
            line(scheme.sub, height: 3, width: 1)
            line(scheme.sub, height: 3, width: 0.85)
            line(scheme.ink, height: 5, width: 0.6).padding(.top, 8)
            line(scheme.sub, height: 3, width: 0.95)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 12)
        .frame(width: 74, height: 108, alignment: .topLeading)
        .background(scheme.background)
    }

    private func line(_ colour: Color, height: CGFloat, width: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: height / 2)
            .fill(colour)
            .frame(width: 60 * width, height: height)
    }
}
