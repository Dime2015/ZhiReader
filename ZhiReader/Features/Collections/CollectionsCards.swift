import SwiftUI

// Building blocks of the redesigned 收藏 tab (hero card, cover cards, recent rows).

/// Big faint glyph used as card decoration.
private struct GhostGlyph: View {
    var text: String
    var size: CGFloat
    var offset: CGSize

    var body: some View {
        Text(text)
            .font(Typo.serif(size, weight: .bold))
            .foregroundStyle(Palette.ink.opacity(0.07))
            .lineLimit(1)
            .fixedSize()
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
            .offset(offset)
            .accessibilityHidden(true)
    }
}

/// The default folder: tinted gradient card with stacked thumbnails and its two newest items.
struct CollectionHeroCard: View {
    var folder: CollectionFolder
    var latest: [FeedItem]?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("默认")
                        .font(Typo.sans(10.5, weight: .semibold))
                        .tracking(1)
                        .foregroundStyle(Palette.blue)
                    Text(folder.title).font(Typo.title(5)).foregroundStyle(Palette.ink).lineLimit(1)
                    Text(subtitle).font(Typo.meta).foregroundStyle(Palette.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
                thumbnails
            }
            if let latest, !latest.isEmpty {
                Rectangle().fill(Palette.blue.opacity(0.15)).frame(height: 0.5).padding(.top, 10)
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(latest.prefix(2)) { item in
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(item.title).font(Typo.title(-2, weight: .semibold)).foregroundStyle(Palette.ink)
                                .lineLimit(1)
                            Spacer(minLength: 0)
                            if let date = item.date {
                                Text(date.relativeZh).font(Typo.meta).foregroundStyle(Palette.secondary)
                                    .lineLimit(1).fixedSize()
                            }
                        }
                    }
                }
                .padding(.top, 9)
            }
        }
        .padding(.init(top: 14, leading: 14, bottom: 12, trailing: 14))
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            LinearGradient(colors: [Palette.blueTint, Palette.blueTint.opacity(0.35)], startPoint: .topLeading, endPoint: .bottomTrailing)
        }
        .overlay { GhostGlyph(text: "藏", size: 120, offset: CGSize(width: 6, height: 34)).opacity(0.95) }
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(Palette.blue.opacity(0.16), lineWidth: 0.5) }
        .contentShape(RoundedRectangle(cornerRadius: 14))
        .accessibilityElement(children: .combine)
    }

    private var subtitle: String {
        var text = "\(folder.itemCount) 条内容"
        if let date = folder.updatedAt { text += " · \(CollectionsLayout.updatedLabel(date))更新" }
        return text
    }

    private var thumbnails: some View {
        ZStack(alignment: .topTrailing) {
            tile(url: latest?.dropFirst().first?.thumbnailURL, tint: 0.16)
                .rotationEffect(.degrees(-6))
                .offset(x: -14, y: 8)
            tile(url: latest?.first?.thumbnailURL, tint: 0.26)
                .shadow(color: Palette.blue.opacity(0.18), radius: 4, y: 2)
                .offset(y: 2)
        }
        .frame(width: 78, height: 56, alignment: .topTrailing)
        .accessibilityHidden(true)
    }

    private func tile(url: URL?, tint: Double) -> some View {
        RoundedRectangle(cornerRadius: 6)
            .fill(Palette.blue.opacity(tint))
            .overlay { if let url { ZhihuImage(url: url) } }
            .frame(width: 58, height: 42)
            .clipShape(RoundedRectangle(cornerRadius: 6))
    }
}

/// Grid card for one folder: soft tone, ghost initial, newest item as a 2-line preview.
struct CollectionCoverCard: View {
    var folder: CollectionFolder
    var latest: [FeedItem]?
    /// Footer after the count; defaults to the update time.
    var footerDetail: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 5) {
                Text(folder.title).font(Typo.title(0)).foregroundStyle(Palette.ink).lineLimit(1)
                if !folder.isPublic {
                    Image(systemName: "lock.fill").font(.system(size: 10)).foregroundStyle(Palette.secondary)
                        .accessibilityLabel("私密")
                }
            }
            preview
                .padding(.top, 5)
            Spacer(minLength: 6)
            Text(footer)
                .font(Typo.meta).monospacedDigit()
                .foregroundStyle(Palette.secondary).lineLimit(1)
        }
        .padding(.init(top: 11, leading: 12, bottom: 10, trailing: 12))
        .frame(maxWidth: .infinity, minHeight: 112, alignment: .topLeading)
        .background(libraryTone(folder.id + folder.title))
        .overlay { GhostGlyph(text: String(folder.title.prefix(1)), size: 78, offset: CGSize(width: 4, height: 22)) }
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .contentShape(RoundedRectangle(cornerRadius: 12))
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var preview: some View {
        if let first = latest?.first {
            Text(first.title).font(Typo.body(-1)).foregroundStyle(Palette.body.opacity(0.85))
                .lineLimit(2).multilineTextAlignment(.leading)
        } else if folder.itemCount == 0 || latest != nil {
            Text("还没有内容").font(Typo.body(-1)).foregroundStyle(Palette.secondary)
        } else {
            VStack(alignment: .leading, spacing: 6) {
                Capsule().fill(Palette.ink.opacity(0.07)).frame(height: 7)
                Capsule().fill(Palette.ink.opacity(0.07)).frame(width: 60, height: 7)
            }
            .padding(.top, 4)
        }
    }

    private var footer: String {
        var text = "\(folder.itemCount) 条"
        if let footerDetail {
            text += " · " + footerDetail
        } else if let date = folder.updatedAt {
            text += " · " + CollectionsLayout.updatedLabel(date)
        }
        return text
    }
}

/// "收藏夹 · 6" + sort menu.
struct CollectionSectionHeader: View {
    var title: String
    var sort: Binding<CollectionSort>?

    var body: some View {
        HStack {
            Text(title).font(Typo.sans(12, weight: .semibold)).foregroundStyle(Palette.secondary)
            Spacer()
            if let sort {
                Menu {
                    Picker("排序", selection: sort) {
                        ForEach(CollectionSort.allCases) { Text($0.label).tag($0) }
                    }
                } label: {
                    HStack(spacing: 3) {
                        Text(sort.wrappedValue.label)
                        Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold))
                    }
                    .font(Typo.sans(12)).foregroundStyle(Palette.secondary)
                    .frame(height: 24)
                    .hitTarget()
                }
            }
        }
        .padding(.top, 18)
        .padding(.bottom, 8)
    }
}

/// One "最近收藏" row.
struct RecentCollectedRow: View {
    var row: RecentCollected

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(row.item.title).font(Typo.title(-0.5)).foregroundStyle(Palette.ink)
                .lineLimit(2).multilineTextAlignment(.leading)
            Text(meta).font(Typo.meta).foregroundStyle(Palette.secondary).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 8)
        .contentShape(Rectangle())
    }

    private var meta: String {
        var parts: [String] = []
        if let name = row.item.author?.name, !name.isEmpty { parts.append(name) }
        parts.append("收藏到 \(row.folderTitle)")
        if let date = row.item.date { parts.append(date.relativeZh) }
        return parts.joined(separator: " · ")
    }
}
