import SwiftUI

/// "来自付费专栏 · 名称 ›" (or "收录于专栏 · 名称 ›" for a free column) under the byline.
struct ReaderColumnBanner: View {
    var title: String
    var isPaid = true
    var theme: ReaderTheme
    var action: () -> Void

    private var label: String { isPaid ? "来自付费专栏 · \(title)" : "收录于专栏 · \(title)" }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: isPaid ? "yensign.circle.fill" : "books.vertical.fill")
                    .font(.system(size: 13))
                Text(label)
                    .font(Typo.sans(13.5, weight: .medium))
                    .lineLimit(1)
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .semibold))
            }
            .foregroundStyle(theme.accent)
            .padding(.horizontal, 12)
            .frame(height: 32)
            .background(theme.accent.opacity(theme.isDark ? 0.16 : 0.08), in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityHint("打开专栏")
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 18)
        .padding(.bottom, 16)
    }
}

/// "所属专栏" card after the text: cover, title, author, stats, 订阅 and the latest update.
struct ReaderColumnCard: View {
    var card: PaidCard
    var theme: ReaderTheme
    var onOpenColumn: () -> Void
    var onSubscribe: () -> Void
    var onOpenRecent: (URL) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text((["所属专栏"] + [card.columnUpdated].compactMap { $0 }).joined(separator: " · "))
                .font(Typo.sans(12.5))
                .foregroundStyle(theme.secondary)
                .padding(.bottom, 10)

            HStack(alignment: .top, spacing: 10) {
                Button(action: onOpenColumn) {
                    HStack(alignment: .top, spacing: 12) {
                        cover
                        info
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .combine)
                .accessibilityHint("打开专栏")
                subscribeButton
            }

            if let title = card.recentTitle, let url = card.recentURL {
                theme.hairline.frame(height: 0.5).padding(.vertical, 12)
                Button { onOpenRecent(url) } label: {
                    (Text("最近更新 · ").foregroundStyle(theme.secondary) + Text(title).foregroundStyle(theme.text))
                        .font(Typo.sans(13.5))
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(14)
        .background(theme.hairline.opacity(theme.isDark ? 0.5 : 0.35), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .padding(.horizontal, 18)
    }

    private var cover: some View {
        Group {
            if let url = card.columnImageURL {
                ReaderRemoteImage(url: url, maxPixel: 300, placeholder: theme.hairline)
            } else {
                theme.hairline
            }
        }
        .frame(width: 60, height: 60)
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        .accessibilityHidden(true)
    }

    private var info: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(card.columnTitle ?? "付费专栏")
                .font(Typo.sans(15.5, weight: .semibold))
                .foregroundStyle(theme.text)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
            if let author = card.columnAuthor {
                HStack(spacing: 5) {
                    if let avatar = author.avatarURL {
                        ReaderRemoteImage(url: avatar, maxPixel: 96, placeholder: theme.hairline)
                            .frame(width: 16, height: 16)
                            .clipShape(Circle())
                    }
                    Text(author.name)
                        .font(Typo.sans(12.5, weight: .medium))
                        .foregroundStyle(theme.text)
                    if let badge = author.badgeTitle {
                        Text(badge)
                            .font(Typo.sans(12))
                            .foregroundStyle(theme.secondary)
                    }
                }
                .lineLimit(1)
            }
            if let extra = card.columnExtra {
                Text(extra)
                    .font(Typo.sans(12))
                    .foregroundStyle(theme.secondary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    @ViewBuilder
    private var subscribeButton: some View {
        if card.columnSubscribed {
            Text("已订阅")
                .font(Typo.sans(13.5, weight: .medium))
                .foregroundStyle(theme.secondary)
                .padding(.horizontal, 12)
                .frame(height: 32)
                .background(theme.hairline, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        } else {
            Button(action: onSubscribe) {
                Text(card.columnPrice.map { "\(ReaderPaywallCard.yuan($0)) 订阅" } ?? "订阅")
                    .font(Typo.sans(13.5, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .frame(height: 32)
                    .background(theme.accent, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
            .buttonStyle(.plain)
        }
    }
}
