import Photos
import SwiftUI
import UIKit

// MARK: - Export environment

/// Present while a reader view is being rendered into a long image. Block views then draw
/// synchronously from `images` (nothing can load inside `ImageRenderer`) and leave out
/// scroll views, navigation links and buttons.
struct ReaderExportContext {
    var images: [URL: UIImage]
}

private struct ReaderExportContextKey: EnvironmentKey {
    static let defaultValue: ReaderExportContext? = nil
}

extension EnvironmentValues {
    var readerExport: ReaderExportContext? {
        get { self[ReaderExportContextKey.self] }
        set { self[ReaderExportContextKey.self] = newValue }
    }
}

private extension View {
    func readerExportEnvironment(_ settings: AppSettings, _ context: ReaderExportContext) -> some View {
        environment(settings)
            .environment(\.readerExport, context)
            .environment(\.colorScheme, settings.readerTheme.isDark ? .dark : .light)
    }
}

// MARK: - Result

/// One rendered page: the PNG on disk plus a small preview (full bitmaps are not kept in memory).
struct ReaderExportPage {
    var file: URL
    var thumbnail: UIImage
}

struct ReaderExportResult: Identifiable {
    let id = UUID()
    /// What the preview shows (thumbnails when `files` is set).
    var images: [UIImage]
    var title: String
    /// Full-size PNG per page, inside one temp folder the preview sheet deletes when it closes.
    var files: [URL] = []
}

// MARK: - Export views

private enum ReaderExportItem {
    case header
    case block(Int)
    /// A vertical piece of a block taller than a page: `height` points starting `offset` points down.
    case blockSlice(Int, offset: CGFloat, height: CGFloat)
    case footer
}

/// One top-level block with the same spacing the on-screen list gives it.
private struct ReaderExportBlockRow: View {
    var blocks: [ReaderBlock]
    var index: Int
    @Environment(AppSettings.self) private var settings

    var body: some View {
        let next = index + 1 < blocks.count ? blocks[index + 1] : nil
        ReaderBlockView(block: blocks[index], inset: 18, inQuote: false, onOpenImage: { _ in })
            .padding(.bottom, ReaderBlockList.spacing(after: blocks[index], next: next, size: CGFloat(settings.readerFontSize)))
    }
}

private struct ReaderExportItemView: View {
    var document: ReaderDocument
    var item: ReaderExportItem
    @Environment(AppSettings.self) private var settings

    var body: some View {
        switch item {
        case .header:
            ReaderHeaderView(document: document, typo: ReaderTypography(settings), scroll: nil)
        case .block(let index):
            ReaderExportBlockRow(blocks: document.blocks, index: index)
        case .blockSlice(let index, let offset, let height):
            ReaderExportBlockRow(blocks: document.blocks, index: index)
                .fixedSize(horizontal: false, vertical: true)
                .offset(y: -offset)
                .frame(height: height, alignment: .top)
                .clipped()
        case .footer:
            ReaderFooterView(document: document, theme: settings.readerTheme)
        }
    }
}

/// The small "来自 知读 · 链接 · 日期" line at the bottom of every image.
private struct ReaderExportSignature: View {
    var url: URL?
    var date: Date
    var page: Int
    var pageCount: Int
    /// The article footer already ends in a hairline; only pages without it draw their own.
    var showsRule: Bool
    @Environment(AppSettings.self) private var settings

    var body: some View {
        let theme = settings.readerTheme
        VStack(alignment: .leading, spacing: 8) {
            if showsRule { Rectangle().fill(theme.hairline).frame(height: 1) }
            Text(line)
                .font(.system(size: 10.5))
                .foregroundStyle(theme.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 18)
        .padding(.top, 20)
        .padding(.bottom, 18)
    }

    private var line: String {
        var parts = ["来自 知读"]
        if let url { parts.append(url.absoluteString) }
        parts.append(ReaderExport.dateString(date))
        if pageCount > 1 { parts.append("\(page + 1)/\(pageCount)") }
        return parts.joined(separator: " · ")
    }
}

private struct ReaderExportPageView: View {
    var document: ReaderDocument
    var items: [ReaderExportItem]
    var page: Int
    var pageCount: Int
    var generated: Date
    var width: CGFloat
    @Environment(AppSettings.self) private var settings

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if page > 0 { Color.clear.frame(height: ReaderLongImage.continuationInset) }
            ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                ReaderExportItemView(document: document, item: item)
            }
            ReaderExportSignature(
                url: document.shareURL, date: generated, page: page, pageCount: pageCount,
                showsRule: !items.contains { if case .footer = $0 { true } else { false } }
            )
        }
        .frame(width: width, alignment: .topLeading)
        .background(settings.readerTheme.background)
    }
}

// MARK: - Generator

@MainActor
enum ReaderLongImage {
    /// Longest page, in points (12000 px at scale 2).
    static let maxPageHeight: CGFloat = 6000
    static let continuationInset: CGFloat = 20
    private static let imageTimeout: Duration = .seconds(10)
    private static let imageMaxPixel = 1000

    static var screenWidth: CGFloat {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        return min(scene?.screen.bounds.width ?? 393, 430)
    }

    /// Same as `generatePages`, but returns the pages as images (decoded from the PNGs, which are then
    /// deleted). Prefer `generatePages` so the full bitmaps never sit in memory.
    static func generate(document: ReaderDocument, settings: AppSettings) async -> [UIImage] {
        let pages = await generatePages(document: document, settings: settings)
        defer { if let first = pages.first { try? FileManager.default.removeItem(at: first.file.deletingLastPathComponent()) } }
        return pages.compactMap { page in (try? Data(contentsOf: page.file)).flatMap { UIImage(data: $0) } }
    }

    /// Preloads the pictures, lays the document out at the screen width and renders it page by page into
    /// PNG files in one temp folder (`ReaderExport-…`), keeping only a small thumbnail of each in memory.
    /// Returns an empty array when cancelled.
    static func generatePages(document: ReaderDocument, settings: AppSettings) async -> [ReaderExportPage] {
        let width = screenWidth
        var urls = document.images.map(\.url)
        urls += videoPosters(in: document.blocks)
        if let hero = document.heroURL { urls.append(hero) }
        if let avatar = document.author?.avatarURL { urls.append(avatar) }
        let context = ReaderExportContext(images: await preload(urls))
        guard !Task.isCancelled else { return [] }
        // Let the HUD stay on screen while the (main thread) layout work runs.
        await Task.yield()

        guard let pages = await paginate(document: document, settings: settings, context: context, width: width) else { return [] }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("ReaderExport-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let stem = ReaderLongImageSheet.fileStem(document.title)
        let generated = Date()
        var result: [ReaderExportPage] = []
        for (index, items) in pages.enumerated() {
            guard !Task.isCancelled else {
                try? FileManager.default.removeItem(at: folder)
                return []
            }
            let view = ReaderExportPageView(
                document: document, items: items, page: index, pageCount: pages.count, generated: generated, width: width
            )
            .readerExportEnvironment(settings, context)
            let renderer = ImageRenderer(content: view)
            renderer.scale = 2
            renderer.proposedSize = ProposedViewSize(width: width, height: nil)
            if let image = renderer.uiImage {
                let data = await Task.detached(priority: .userInitiated) { image.pngData() }.value
                let suffix = pages.count > 1 ? "-\(index + 1)" : ""
                let file = folder.appendingPathComponent("知读-\(stem)\(suffix).png")
                if let data, (try? data.write(to: file)) != nil {
                    result.append(ReaderExportPage(file: file, thumbnail: thumbnail(of: image)))
                }
            }
            await Task.yield()
        }
        if result.isEmpty { try? FileManager.default.removeItem(at: folder) }
        return result
    }

    /// A 1x copy for the preview (the page itself is rendered at 2x).
    private static func thumbnail(of image: UIImage) -> UIImage {
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: image.size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: image.size))
        }
    }

    private static func videoPosters(in blocks: [ReaderBlock]) -> [URL] {
        blocks.flatMap { block -> [URL] in
            switch block {
            case .video(_, _, let poster): return poster.map { [$0] } ?? []
            case .quote(let inner): return videoPosters(in: inner)
            default: return []
            }
        }
    }

    /// Deletes leftover export folders; call once at app launch.
    nonisolated static func purgeExportTemp() {
        let temp = FileManager.default.temporaryDirectory
        let names = (try? FileManager.default.contentsOfDirectory(atPath: temp.path)) ?? []
        for name in names where name.hasPrefix("ReaderExport-") {
            try? FileManager.default.removeItem(at: temp.appendingPathComponent(name))
        }
    }

    // MARK: Preloading

    private static func preload(_ urls: [URL]) async -> [URL: UIImage] {
        var unique: [URL] = []
        var seen = Set<URL>()
        for url in urls where seen.insert(url).inserted { unique.append(url) }
        guard !unique.isEmpty else { return [:] }

        var result: [URL: UIImage] = [:]
        var finished = 0
        let timeout = imageTimeout
        let maxPixel = imageMaxPixel
        await withTaskGroup(of: (URL, UIImage?)?.self) { group in
            for url in unique {
                group.addTask {
                    // Anything already on screen is in the cache; otherwise fetch a size that is
                    // plenty for a 2x render at screen width.
                    if let hit = ReaderImageLoader.cached(url, maxPixel: 1600) { return (url, hit) }
                    return (url, await ReaderImageLoader.load(url, maxPixel: maxPixel))
                }
            }
            group.addTask {
                try? await Task.sleep(for: timeout)
                return nil
            }
            for await item in group {
                guard let item else { break }
                finished += 1
                if let image = item.1 { result[item.0] = image.stillFrame }
                if finished == unique.count { break }
            }
            group.cancelAll()
        }
        return result
    }

    // MARK: Layout

    private static func height(of view: AnyView, host: UIHostingController<AnyView>, width: CGFloat) -> CGFloat {
        host.rootView = view
        let size = host.sizeThatFits(in: CGSize(width: width, height: 100_000))
        return ceil(size.height)
    }

    /// Splits header / blocks / footer into pages of at most `maxPageHeight`, cutting between blocks;
    /// a block taller than a page is sliced across pages. Yields to the main run loop every few blocks
    /// so the HUD keeps animating and 取消 stays tappable; returns nil when cancelled.
    private static func paginate(document: ReaderDocument, settings: AppSettings, context: ReaderExportContext, width: CGFloat) async -> [[ReaderExportItem]]? {
        var items: [ReaderExportItem] = [.header]
        items += document.blocks.indices.map { ReaderExportItem.block($0) }
        if !document.isLocked { items.append(.footer) }

        let host = UIHostingController(rootView: AnyView(EmptyView()))
        host.view.backgroundColor = .clear

        var heights: [CGFloat] = []
        heights.reserveCapacity(items.count)
        for (n, item) in items.enumerated() {
            if n % 10 == 9 {
                await Task.yield()
                if Task.isCancelled { return nil }
            }
            let view = AnyView(ReaderExportItemView(document: document, item: item).readerExportEnvironment(settings, context).frame(width: width))
            heights.append(height(of: view, host: host, width: width))
        }
        if Task.isCancelled { return nil }
        let signatureView = AnyView(
            ReaderExportSignature(url: document.shareURL, date: Date(), page: 0, pageCount: 9, showsRule: true)
                .readerExportEnvironment(settings, context)
                .frame(width: width)
        )
        let signature = height(of: signatureView, host: host, width: width)
        let limit = maxPageHeight - signature
        let sliceMax = max(200, limit - continuationInset)

        var pages: [[ReaderExportItem]] = [[]]
        var used: CGFloat = 0
        for index in items.indices {
            let item = items[index]
            let h = heights[index]
            if h > sliceMax, case .block(let blockIndex) = item {
                if !pages[pages.count - 1].isEmpty {
                    pages.append([])
                    used = continuationInset
                }
                var offset: CGFloat = 0
                while offset < h {
                    let piece = min(sliceMax, h - offset)
                    pages[pages.count - 1].append(.blockSlice(blockIndex, offset: offset, height: piece))
                    used += piece
                    offset += piece
                    if offset < h {
                        pages.append([])
                        used = continuationInset
                    }
                }
                continue
            }
            if used + h > limit, !pages[pages.count - 1].isEmpty {
                var carried: [ReaderExportItem] = []
                var carriedHeight: CGFloat = 0
                // Keep a heading together with the text it introduces.
                if let last = pages[pages.count - 1].last, pages[pages.count - 1].count > 1,
                   case .block(let blockIndex) = last, case .heading = document.blocks[blockIndex],
                   let position = items.firstIndex(where: { if case .block(let i) = $0 { i == blockIndex } else { false } }) {
                    carried = [pages[pages.count - 1].removeLast()]
                    carriedHeight = heights[position]
                }
                pages.append(carried)
                used = continuationInset + carriedHeight
            }
            pages[pages.count - 1].append(item)
            used += h
        }
        return pages
    }
}

// MARK: - Sharing helpers

@MainActor
enum ReaderSharePresenter {
    static func present(_ items: [Any]) {
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first,
              let window = scene.windows.first(where: \.isKeyWindow) ?? scene.windows.first,
              var top = window.rootViewController else { return }
        while let presented = top.presentedViewController { top = presented }
        let controller = UIActivityViewController(activityItems: items, applicationActivities: nil)
        controller.popoverPresentationController?.sourceView = top.view
        controller.popoverPresentationController?.sourceRect = CGRect(x: top.view.bounds.midX, y: top.view.bounds.maxY - 40, width: 1, height: 1)
        top.present(controller, animated: true)
    }
}

// MARK: - Preview sheet

struct ReaderLongImageSheet: View {
    var result: ReaderExportResult
    var theme: ReaderTheme
    @Environment(\.dismiss) private var dismiss
    @State private var message: String?
    @State private var busy = false
    @State private var tempFolder: URL?

    var body: some View {
        VStack(spacing: 0) {
            topBar
            Rectangle().fill(theme.hairline).frame(height: 1)
            ScrollView {
                LazyVStack(spacing: 14) {
                    ForEach(Array(result.images.enumerated()), id: \.offset) { index, image in
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFit()
                            .overlay(Rectangle().stroke(theme.hairline, lineWidth: 1))
                            .accessibilityLabel("长图 \(index + 1)，共 \(result.images.count) 张")
                    }
                }
                .padding(16)
            }
            Rectangle().fill(theme.hairline).frame(height: 1)
            actions
        }
        .background(theme.panel)
        .overlay(alignment: .bottom) {
            if let message {
                Text(message)
                    .font(.system(size: 13))
                    .foregroundStyle(theme.background)
                    .padding(.horizontal, 14).padding(.vertical, 9)
                    .background(theme.text.opacity(0.92), in: Capsule())
                    .padding(.bottom, 84)
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.15), value: message)
        .task(id: message) {
            guard message != nil else { return }
            try? await Task.sleep(for: .seconds(2))
            message = nil
        }
        .onDisappear {
            if let tempFolder { try? FileManager.default.removeItem(at: tempFolder) }
            if let first = result.files.first { try? FileManager.default.removeItem(at: first.deletingLastPathComponent()) }
        }
    }

    private var topBar: some View {
        ZStack {
            VStack(spacing: 1) {
                Text("长图预览")
                    .font(Typo.title(1, weight: .semibold))
                    .foregroundStyle(theme.text)
                Text(result.images.count > 1 ? "共 \(result.images.count) 张，按顺序阅读" : "1 张")
                    .font(.system(size: 11))
                    .foregroundStyle(theme.secondary)
            }
            HStack {
                Spacer()
                Button { dismiss() } label: {
                    Text("完成")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(theme.accent)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("关闭预览")
            }
            .padding(.horizontal, 8)
        }
        .frame(height: 52)
    }

    private var actions: some View {
        HStack(spacing: 12) {
            Button { Task { await share() } } label: {
                Label("分享", systemImage: "square.and.arrow.up")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(theme.isDark ? theme.background : Palette.onBlue)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(theme.isDark ? theme.accent : Palette.blue, in: RoundedRectangle(cornerRadius: 10))
            }
            .accessibilityLabel("分享长图")
            Button { Task { await save() } } label: {
                Label("保存到相册", systemImage: "square.and.arrow.down")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(theme.accent)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(theme.accent))
            }
            .accessibilityLabel("保存长图到相册")
        }
        .disabled(busy)
        .padding(.horizontal, 16)
        .padding(.top, 12)
        .padding(.bottom, 12)
    }

    // MARK: Actions

    private func pngData() async -> [Data] {
        let images = result.images
        return await Task.detached(priority: .userInitiated) { images.compactMap { $0.pngData() } }.value
    }

    private func share() async {
        if !result.files.isEmpty {
            ReaderSharePresenter.present(result.files)
            return
        }
        busy = true
        defer { busy = false }
        let datas = await pngData()
        guard !datas.isEmpty else { message = "长图导出失败"; return }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("ReaderExport-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        if let tempFolder { try? FileManager.default.removeItem(at: tempFolder) }
        tempFolder = folder
        let base = Self.fileStem(result.title)
        var urls: [URL] = []
        for (index, data) in datas.enumerated() {
            let suffix = datas.count > 1 ? "-\(index + 1)" : ""
            let url = folder.appendingPathComponent("知读-\(base)\(suffix).png")
            if (try? data.write(to: url)) != nil { urls.append(url) }
        }
        guard !urls.isEmpty else { message = "长图导出失败"; return }
        ReaderSharePresenter.present(urls)
    }

    private func save() async {
        busy = true
        defer { busy = false }
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else {
            message = "没有相册权限，请在系统设置中允许知读添加照片"
            return
        }
        if !result.files.isEmpty {
            let files = result.files
            do {
                try await PHPhotoLibrary.shared().performChanges {
                    for file in files {
                        PHAssetCreationRequest.forAsset().addResource(with: .photo, fileURL: file, options: nil)
                    }
                }
                message = files.count > 1 ? "已保存 \(files.count) 张到相册" : "已保存到相册"
            } catch {
                message = "保存失败：\(error.userMessage)"
            }
            return
        }
        let datas = await pngData()
        do {
            try await PHPhotoLibrary.shared().performChanges {
                for data in datas {
                    PHAssetCreationRequest.forAsset().addResource(with: .photo, data: data, options: nil)
                }
            }
            message = datas.count > 1 ? "已保存 \(datas.count) 张到相册" : "已保存到相册"
        } catch {
            message = "保存失败：\(error.userMessage)"
        }
    }

    fileprivate static func fileStem(_ title: String) -> String {
        let cleaned = title.components(separatedBy: CharacterSet(charactersIn: "/\\:*?\"<>|\n")).joined()
            .trimmingCharacters(in: .whitespaces)
        return String(cleaned.prefix(24)).isEmpty ? "长图" : String(cleaned.prefix(24))
    }
}

// MARK: - Progress HUD

struct ReaderExportHUD: View {
    var theme: ReaderTheme
    var onCancel: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.18).ignoresSafeArea()
            VStack(spacing: 12) {
                ProgressView().controlSize(.regular)
                Text("正在生成长图…")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(theme.text)
                Button(action: onCancel) {
                    Text("取消")
                        .font(.system(size: 13))
                        .foregroundStyle(theme.secondary)
                        .frame(minWidth: 44, minHeight: 32)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("取消生成长图")
            }
            .padding(.horizontal, 28).padding(.vertical, 20)
            .background(theme.panel, in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(theme.hairline))
        }
        .transition(.opacity)
    }
}
