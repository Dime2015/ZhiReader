import SwiftUI

/// 排版设置: compact panel bound live to `AppSettings`.
struct ReaderSettingsSheet: View {
    var isPopover: Bool = false
    @Environment(AppSettings.self) private var settings
    @Environment(\.dismiss) private var dismiss
    @Environment(\.pushRoute) private var pushRoute
    @Environment(\.openPadSettings) private var openPadSettings
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showFullSettings = false

    private static let leadings: [(value: Double, label: String)] = [(1.55, "紧凑"), (1.75, "标准"), (2.0, "宽松")]

    var body: some View {
        let theme = settings.readerTheme
        let chip = chipColor(theme)
        let range = settings.readerFontSizeRange
        VStack(spacing: 10) {
            row("背景") {
                HStack(spacing: 6) {
                    // Only the backgrounds that suit the current appearance: 白 / 米 in light mode,
                    // 黑 / 灰 in dark mode.
                    ForEach(ReaderTheme.allCases.filter { $0.isDark == theme.isDark }) { option in
                        backgroundOption(option, label: option.name, chip: chip)
                    }
                }
            }

            row("字号") {
                HStack(spacing: 0) {
                    Button {
                        Haptics.selection()
                        withAnimation(Motion.anim(Motion.snappy, reduceMotion: reduceMotion)) {
                            settings.readerFontSize = Swift.max(range.lowerBound, settings.readerFontSize - 1)
                        }
                    } label: {
                        Text("A").font(FontManager.shared.font(settings.readerFont, size: 13)).frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(chip)
                    }
                    .disabled(settings.readerFontSize <= range.lowerBound)
                    .accessibilityLabel("字号减小")
                    Rectangle().fill(theme.hairline).frame(width: 1)
                    Text("\(Int(settings.readerFontSize))")
                        .font(.system(size: 13).monospacedDigit())
                        .contentTransition(.numericText())
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .accessibilityLabel("当前字号 \(Int(settings.readerFontSize))")
                    Rectangle().fill(theme.hairline).frame(width: 1)
                    Button {
                        Haptics.selection()
                        withAnimation(Motion.anim(Motion.snappy, reduceMotion: reduceMotion)) {
                            settings.readerFontSize = Swift.min(range.upperBound, settings.readerFontSize + 1)
                        }
                    } label: {
                        Text("A").font(FontManager.shared.font(settings.readerFont, size: 19)).frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(chip)
                    }
                    .disabled(settings.readerFontSize >= range.upperBound)
                    .accessibilityLabel("字号增大")
                }
                .buttonStyle(TactileRowButtonStyle())
                .frame(height: 38)
                .clipShape(RoundedRectangle(cornerRadius: 9))
                .overlay(RoundedRectangle(cornerRadius: 9).stroke(theme.hairline))
            }

            row("字体") {
                HStack(spacing: 6) {
                    ForEach(FontManager.Family.allCases) { family in
                        optionButton(selected: settings.readerFont == family, chip: chip) {
                            settings.readerFont = family
                        } label: {
                            Text(family.label)
                                .font(FontManager.shared.font(family, size: 13, weight: settings.readerFont == family ? .bold : .regular))
                        }
                    }
                }
            }

            row("行距") {
                HStack(spacing: 6) {
                    ForEach(Self.leadings, id: \.value) { option in
                        let selected = abs(settings.readerLineSpacing - option.value) < 0.01
                        optionButton(selected: selected, chip: chip) {
                            settings.readerLineSpacing = option.value
                        } label: {
                            Text(option.label).font(.system(size: 12.5, weight: selected ? .semibold : .regular))
                        }
                    }
                }
            }

            if settings.isPad {
                row("页宽") {
                    HStack(spacing: 6) {
                        ForEach(PadReadingWidth.allCases) { option in
                            let selected = settings.padReadingWidth == option
                            optionButton(selected: selected, chip: chip) {
                                settings.padReadingWidth = option
                            } label: {
                                Text(option.label).font(.system(size: 12.5, weight: selected ? .semibold : .regular))
                            }
                        }
                    }
                }
            }

            moreSettingsLink(theme)
        }
        .padding(.horizontal, 16)
        .padding(.top, isPopover ? 16 : 22)
        .padding(.bottom, isPopover ? 14 : 10)
        .frame(width: isPopover ? 312 : nil)
        .frame(maxWidth: isPopover ? 312 : .infinity, maxHeight: isPopover ? nil : .infinity, alignment: .top)
        .fixedSize(horizontal: false, vertical: isPopover)
        .foregroundStyle(theme.text)
        .background(theme.panel)
        .sheet(isPresented: $showFullSettings) {
            // Fallback when the sheet is shown outside a tab's navigation stack.
            SettingsSheetStack()
        }
    }

    /// One 背景 choice: a colour swatch plus the name; selected = bold + border + trait.
    private func backgroundOption(_ option: ReaderTheme, label: String, chip: Color) -> some View {
        let selected = settings.readerTheme == option
        return optionButton(selected: selected, chip: chip) {
            settings.readerTheme = option
        } label: {
            HStack(spacing: 5) {
                Circle()
                    .fill(option.background)
                    .overlay(Circle().stroke(option.hairline, lineWidth: 1))
                    .frame(width: 12, height: 12)
                Text(label)
                    .font(.system(size: 13, weight: selected ? .bold : .regular))
                    .lineLimit(1)
            }
        }
        .accessibilityLabel("背景 \(label)")
    }

    /// 更多排版设置: opens the full 设置 page (pushed on the enclosing stack, after this sheet closes).
    private func moreSettingsLink(_ theme: ReaderTheme) -> some View {
        Button {
            if let openPadSettings {
                dismiss()
                openPadSettings()
            } else if let pushRoute {
                pushRoute(.settings)
                dismiss()
            } else {
                showFullSettings = true
            }
        } label: {
            HStack(spacing: 3) {
                Text("更多排版设置")
                Image(systemName: "chevron.right").font(Typo.sans(9, weight: .semibold))
            }
            .font(Typo.sans(12))
            .foregroundStyle(theme.secondary)
            .padding(.horizontal, 12)
            .frame(height: 24)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func row<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 12) {
            Text(title)
                .font(.system(size: 12))
                .foregroundStyle(settings.readerTheme.secondary)
                .frame(width: 32, alignment: .leading)
            content().frame(maxWidth: .infinity)
        }
    }

    private func optionButton<Label: View>(selected: Bool, chip: Color, action: @escaping () -> Void, @ViewBuilder label: () -> Label) -> some View {
        let theme = settings.readerTheme
        return Button {
            if !selected { Haptics.selection() }
            withAnimation(Motion.anim(Motion.snappy, reduceMotion: reduceMotion)) {
                action()
            }
        } label: {
            label()
                .frame(maxWidth: .infinity)
                .frame(height: 38)
                .background(chip, in: RoundedRectangle(cornerRadius: 9))
                .overlay(RoundedRectangle(cornerRadius: 9).stroke(selected ? theme.text : theme.hairline, lineWidth: selected ? 1.5 : 1))
        }
        .buttonStyle(TactileCardButtonStyle())
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func chipColor(_ theme: ReaderTheme) -> Color {
        switch theme {
        case .white: Color(hex: 0xF6F6F6)
        case .sepia: Color(hex: 0xF4ECDD)
        case .gray: Color(hex: 0x3A3A3C)
        case .black: Color(hex: 0x0A0A0A)
        }
    }
}
