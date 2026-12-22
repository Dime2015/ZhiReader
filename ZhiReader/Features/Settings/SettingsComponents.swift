import SwiftUI

// Building blocks of the 设置 page: header, small grey section titles, 12pt-radius cards,
// 46pt rows, chips, "A 17 A" steppers and capsule actions. All of it is drawn in the app's
// own style on `Palette.groupedBackground`, not with system grouped lists.

enum SettingsMetrics {
    static let rowHeight: CGFloat = 46
    static let cardRadius: CGFloat = 12
    static let inset: CGFloat = 14
}

/// Back chevron + bold left-aligned title, like every other pushed page.
struct SettingsHeader: View {
    var title: String
    var onBack: () -> Void

    var body: some View {
        HStack(spacing: 4) {
            Button(action: onBack) {
                Image(systemName: "chevron.left")
                    .font(Typo.sans(17, weight: .semibold))
                    .foregroundStyle(Palette.ink)
                    .frame(width: 40, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("返回")
            Text(title)
                .font(Typo.screenTitle)
                .foregroundStyle(Palette.ink)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
        }
        .frame(height: 44)
        .padding(.leading, 6)
        .padding(.trailing, Metrics.gutter)
    }
}

/// Small grey letter-spaced title, a rounded card, and an optional note underneath.
struct SettingsSection<Content: View>: View {
    var title: String
    var note: String?
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(Typo.sans(11, weight: .semibold))
                .tracking(1.2)
                .foregroundStyle(Palette.secondary)
                .padding(.horizontal, 4)
                .accessibilityAddTraits(.isHeader)
            VStack(spacing: 0) { content() }
                .frame(maxWidth: .infinity)
                .background(Palette.surface, in: RoundedRectangle(cornerRadius: SettingsMetrics.cardRadius, style: .continuous))
            if let note {
                SettingsNote(note)
            }
        }
    }
}

struct SettingsNote: View {
    var text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(Typo.sans(11.5))
            .foregroundStyle(Palette.secondary)
            .lineSpacing(2)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 4)
    }
}

struct SettingsDivider: View {
    var body: some View {
        Rectangle().fill(Palette.hairline).frame(height: 1).padding(.leading, SettingsMetrics.inset)
    }
}

/// 46pt row: label (optionally with a small caption) on the left, any trailing control on the right.
struct SettingsRow<Trailing: View>: View {
    var title: String
    var caption: String?
    @ViewBuilder var trailing: () -> Trailing

    init(_ title: String, caption: String? = nil, @ViewBuilder trailing: @escaping () -> Trailing) {
        self.title = title
        self.caption = caption
        self.trailing = trailing
    }

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(Typo.sans(14.5))
                    .foregroundStyle(Palette.ink)
                if let caption {
                    Text(caption)
                        .font(Typo.sans(11.5))
                        .foregroundStyle(Palette.secondary)
                }
            }
            .layoutPriority(1)
            Spacer(minLength: 8)
            trailing()
        }
        .padding(.horizontal, SettingsMetrics.inset)
        .frame(minHeight: SettingsMetrics.rowHeight)
        .contentShape(Rectangle())
    }
}

/// A row that pushes a route: value in grey and a chevron.
struct SettingsNavRow: View {
    var title: String
    var value: String
    var route: Route

    var body: some View {
        NavigationLink(value: route) {
            SettingsRow(title) {
                HStack(spacing: 6) {
                    Text(value)
                        .font(Typo.sans(12.5))
                        .foregroundStyle(Palette.secondary)
                        .lineLimit(1)
                    Image(systemName: "chevron.right")
                        .font(Typo.sans(11, weight: .semibold))
                        .foregroundStyle(Palette.tertiary)
                }
            }
        }
        .buttonStyle(.plain)
    }
}

/// A row that opens a link (chevron only, goes through the app's link setting).
struct SettingsLinkRow: View {
    var title: String
    var value: String = ""
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            SettingsRow(title) {
                HStack(spacing: 6) {
                    if !value.isEmpty {
                        Text(value)
                            .font(Typo.sans(12.5))
                            .foregroundStyle(Palette.secondary)
                    }
                    Image(systemName: "chevron.right")
                        .font(Typo.sans(11, weight: .semibold))
                        .foregroundStyle(Palette.tertiary)
                }
            }
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Controls

/// The look of the Zhihu-blue switch (no behaviour of its own).
private struct SettingsSwitchShape: View {
    var isOn: Bool

    var body: some View {
        ZStack(alignment: isOn ? .trailing : .leading) {
            Capsule().fill(isOn ? Palette.blue : Palette.outline)
            Circle().fill(Color.white).padding(2).shadow(color: .black.opacity(0.18), radius: 1, y: 1)
        }
        .frame(width: 42, height: 26)
    }
}

/// Zhihu-blue switch. The accessibility name comes from the toggle's label, so use it with a label
/// (`SettingsToggleRow` does better: the whole row is one element).
struct SettingsToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button {
            withAnimation(.easeOut(duration: 0.15)) { configuration.isOn.toggle() }
        } label: {
            HStack {
                configuration.label
                Spacer(minLength: 8)
                SettingsSwitchShape(isOn: configuration.isOn)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(configuration.isOn ? "已开启" : "已关闭")
        .accessibilityAddTraits(.isToggle)
    }
}

struct SettingsToggleRow: View {
    var title: String
    var caption: String?
    @Binding var isOn: Bool

    var body: some View {
        // The whole row is the switch: one accessibility element named by the row title.
        SettingsRow(title, caption: caption) {
            SettingsSwitchShape(isOn: isOn)
        }
        .onTapGesture { withAnimation(.easeOut(duration: 0.15)) { isOn.toggle() } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(isOn ? "已开启" : "已关闭")
        .accessibilityHint(caption ?? "")
        .accessibilityAddTraits(.isToggle)
        .accessibilityAction { isOn.toggle() }
    }
}

/// One selectable chip: Zhihu blue when selected.
struct SettingsChip<Label: View>: View {
    var selected: Bool
    var accessibilityLabel: String
    var action: () -> Void
    @ViewBuilder var label: () -> Label

    var body: some View {
        Button(action: action) {
            label()
                .foregroundStyle(selected ? Palette.onBlue : Palette.ink)
                .padding(.horizontal, 12)
                .frame(minWidth: 52)
                .frame(height: 30)
                .background(selected ? Palette.blue : Palette.chip, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .padding(.vertical, 7)
                .contentShape(Rectangle())
                .padding(.vertical, -7)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Row with a label and a trailing group of font chips, each label drawn in its own typeface.
struct SettingsFontRow: View {
    var title: String
    @Binding var selection: FontManager.Family

    var body: some View {
        SettingsRow(title) {
            HStack(spacing: 6) {
                ForEach(FontManager.Family.allCases) { family in
                    SettingsChip(selected: selection == family, accessibilityLabel: family.label) {
                        selection = family
                    } label: {
                        // A font's own sample: the one place a typeface is shown rather than applied.
                        Text(family.label).font(FontManager.shared.font(family, size: 13.5, weight: selection == family ? .bold : .regular))
                    }
                }
            }
        }
    }
}

/// "A 17 A" stepper: smaller / current value / larger.
struct SettingsStepper: View {
    @Binding var value: Double
    var range: ClosedRange<Double>
    var step: Double
    var glyphFont: (CGFloat) -> Font = { Typo.sans($0) }
    var accessibilityName: String

    private var text: String {
        value.truncatingRemainder(dividingBy: 1) == 0 ? "\(Int(value))" : String(format: "%.1f", value)
    }

    var body: some View {
        HStack(spacing: 0) {
            Button {
                value = max(range.lowerBound, value - step)
            } label: {
                Text("A").font(glyphFont(12)).frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(.vertical, 7).contentShape(Rectangle()).padding(.vertical, -7)
            }
            .disabled(value <= range.lowerBound)
            .opacity(value <= range.lowerBound ? 0.35 : 1)
            .accessibilityLabel("\(accessibilityName)减小")
            Rectangle().fill(Palette.outline.opacity(0.6)).frame(width: 1, height: 14)
            Text(text)
                .font(Typo.sans(13.5, weight: .semibold).monospacedDigit())
                .frame(width: 42)
                .accessibilityLabel("\(accessibilityName) \(text)")
            Rectangle().fill(Palette.outline.opacity(0.6)).frame(width: 1, height: 14)
            Button {
                value = min(range.upperBound, value + step)
            } label: {
                Text("A").font(glyphFont(18)).frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(.vertical, 7).contentShape(Rectangle()).padding(.vertical, -7)
            }
            .disabled(value >= range.upperBound)
            .opacity(value >= range.upperBound ? 0.35 : 1)
            .accessibilityLabel("\(accessibilityName)增大")
        }
        .buttonStyle(.plain)
        .foregroundStyle(Palette.ink)
        .frame(width: 138, height: 30)
        .background(Palette.chip, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

/// Small tinted capsule action ("清除", "退出登录", "登录").
struct SettingsCapsuleButton: View {
    enum Tone { case blue, red }
    var title: String
    var tone: Tone
    var action: () -> Void

    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(Typo.sans(13, weight: .semibold))
                .foregroundStyle(tone == .blue ? Palette.blueText : Palette.destructive)
                .padding(.horizontal, 14)
                .frame(height: 28)
                .background(
                    (tone == .blue ? Palette.blueTint : Palette.destructive.opacity(0.12)),
                    in: Capsule()
                )
                .opacity(isEnabled ? 1 : 0.4)
                .padding(.vertical, 8)
                .contentShape(Rectangle())
                .padding(.vertical, -8)
        }
        .buttonStyle(.plain)
    }
}

/// A sample list card drawn with the current list fonts, sizes and thumbnail switch, so the 列表
/// settings show their effect instead of describing it.
struct SettingsListPreview: View {
    var showsThumbnail: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("为什么纸质书读起来更容易记住内容？")
                    .font(Typo.rowTitle)
                    .foregroundStyle(Palette.ink)
                    .lineLimit(2)
                Text("翻页时手指记住了位置，书页的厚度也在提醒你读到了哪里……")
                    .font(Typo.rowExcerpt)
                    .foregroundStyle(Palette.body)
                    .lineLimit(2)
                Text("1.2 万赞同 · 368 评论")
                    .font(Typo.meta)
                    .foregroundStyle(Palette.secondary)
                    .padding(.top, 2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if showsThumbnail {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Palette.groupedBackground)
                    .frame(width: Metrics.thumb, height: Metrics.thumb)
                    .overlay {
                        Image(systemName: "photo")
                            .font(.system(size: 18))
                            .foregroundStyle(Palette.tertiary)
                    }
                    .padding(.top, 2)
                    .transition(.opacity.combined(with: .scale(scale: 0.9)))
            }
        }
        .animation(.easeOut(duration: 0.2), value: showsThumbnail)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("列表预览")
    }
}
