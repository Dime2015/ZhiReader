import ImageIO
import Photos
import SwiftUI
import UIKit

// MARK: - Loading

/// Small cached image pipeline: downsampled for inline display, bigger for the viewer.
/// Animated pictures (GIF, animated WebP / PNG) come back as `UIImage.animatedImage`, which a
/// `UIImageView` plays on its own; `stillFrame` gives the first frame for places that can't animate.
enum ReaderImageLoader {
    private static let cache: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        let physicalMB = Int(ProcessInfo.processInfo.physicalMemory / (1024 * 1024))
        let limitMB = min(120, max(48, physicalMB / 32))
        cache.totalCostLimit = limitMB * 1024 * 1024
        return cache
    }()

    /// Lock-free natural pixel sizes keyed by URL string.
    private static let sizeCache: NSCache<NSString, NSValue> = {
        let c = NSCache<NSString, NSValue>()
        c.countLimit = 4000
        return c
    }()

    /// Decoded frames of one animation may use at most this much memory; bigger ones are scaled down.
    private static let animationBudget = 18 * 1024 * 1024
    private static let maxFrames = 150

    private actor DownloadRegistry {
        struct Entry {
            let task: Task<Data?, Never>
            var waiters: Int
        }
        private var entries: [URL: Entry] = [:]

        func download(_ url: URL) async -> Data? {
            let task: Task<Data?, Never>
            if var existing = entries[url] {
                existing.waiters += 1
                entries[url] = existing
                task = existing.task
            } else {
                let created = Task<Data?, Never> { [url] in
                    let data = await ReaderImageLoader.fetchData(for: url)
                    await self.finish(url)
                    return data
                }
                entries[url] = Entry(task: created, waiters: 1)
                task = created
            }
            return await withTaskCancellationHandler {
                await task.value
            } onCancel: {
                Task { await self.cancelWaiter(url) }
            }
        }

        private func finish(_ url: URL) {
            entries[url] = nil
        }

        private func cancelWaiter(_ url: URL) {
            guard var entry = entries[url] else { return }
            entry.waiters -= 1
            if entry.waiters <= 0 {
                entries[url] = nil
                entry.task.cancel()
            } else {
                entries[url] = entry
            }
        }
    }

    private actor DecodeLimiter {
        private let maxConcurrent = 4
        private var running = 0
        private var queue: [CheckedContinuation<Void, Never>] = []

        func withSlot<T: Sendable>(_ work: @Sendable () -> T) async -> T {
            if running >= maxConcurrent {
                await withCheckedContinuation { queue.append($0) }
            }
            running += 1
            defer {
                running -= 1
                if !queue.isEmpty {
                    let next = queue.removeFirst()
                    next.resume()
                }
            }
            return work()
        }
    }

    private actor DecodeRegistry {
        struct Entry {
            let task: Task<UIImage?, Never>
            var waiters: Int
        }
        private var entries: [String: Entry] = [:]

        func decode(
            key: String,
            url: URL,
            maxPixel: Int,
            allowAnimated: Bool,
            preserveTallAspect: Bool
        ) async -> UIImage? {
            let task: Task<UIImage?, Never>
            if var existing = entries[key] {
                existing.waiters += 1
                entries[key] = existing
                task = existing.task
            } else {
                let created = Task<UIImage?, Never> {
                    let image = await ReaderImageLoader.performLoad(
                        url: url,
                        maxPixel: maxPixel,
                        allowAnimated: allowAnimated,
                        preserveTallAspect: preserveTallAspect
                    )
                    await self.finish(key)
                    return image
                }
                entries[key] = Entry(task: created, waiters: 1)
                task = created
            }
            return await withTaskCancellationHandler {
                await task.value
            } onCancel: {
                Task { await self.cancelWaiter(key) }
            }
        }

        private func finish(_ key: String) {
            entries[key] = nil
        }

        private func cancelWaiter(_ key: String) {
            guard var entry = entries[key] else { return }
            entry.waiters -= 1
            if entry.waiters <= 0 {
                entries[key] = nil
                entry.task.cancel()
            } else {
                entries[key] = entry
            }
        }
    }

    private static let downloads = DownloadRegistry()
    private static let decodeLimiter = DecodeLimiter()
    private static let decodes = DecodeRegistry()
    nonisolated(unsafe) private static var observersInstalled = false
    private static let observerLock = NSLock()

    static func installMemoryObservers() {
        observerLock.lock()
        defer { observerLock.unlock() }
        guard !observersInstalled else { return }
        observersInstalled = true
        NotificationCenter.default.addObserver(
            forName: UIApplication.didReceiveMemoryWarningNotification,
            object: nil,
            queue: nil
        ) { _ in
            clearMemoryCache()
        }
        NotificationCenter.default.addObserver(
            forName: UIApplication.didEnterBackgroundNotification,
            object: nil,
            queue: nil
        ) { _ in
            trimForBackground()
        }
    }

    static func clearMemoryCache() {
        cache.removeAllObjects()
        sizeCache.removeAllObjects()
    }

    static func trimForBackground() {
        let original = cache.totalCostLimit
        cache.totalCostLimit = min(original, 32 * 1024 * 1024)
        cache.totalCostLimit = original
    }

    static func cached(_ url: URL, maxPixel: Int, allowAnimated: Bool = true, preserveTallAspect: Bool = true) -> UIImage? {
        if let animated = cache.object(forKey: animationKey(url, maxPixel: maxPixel)) {
            return allowAnimated ? animated : animated.stillFrame
        }
        return cache.object(forKey: stillKey(url, maxPixel, preserveTallAspect: preserveTallAspect))
    }

    static func load(_ url: URL, maxPixel: Int, allowAnimated: Bool = true, preserveTallAspect: Bool = true) async -> UIImage? {
        if let hit = cached(url, maxPixel: maxPixel, allowAnimated: allowAnimated, preserveTallAspect: preserveTallAspect) {
            return hit
        }
        let key = "\(allowAnimated ? 1 : 0)|\(preserveTallAspect ? 1 : 0)|\(maxPixel)|\(url.absoluteString)"
        return await decodes.decode(
            key: key,
            url: url,
            maxPixel: maxPixel,
            allowAnimated: allowAnimated,
            preserveTallAspect: preserveTallAspect
        )
    }

    private static func performLoad(url: URL, maxPixel: Int, allowAnimated: Bool, preserveTallAspect: Bool) async -> UIImage? {
        guard let data = await downloads.download(url), !Task.isCancelled else { return nil }
        return await decodeLimiter.withSlot {
            guard !Task.isCancelled else { return nil }
            return decodeAndCache(
                data,
                url: url,
                maxPixel: maxPixel,
                allowAnimated: allowAnimated,
                preserveTallAspect: preserveTallAspect
            )
        }
    }

    /// The original bytes (from `URLCache` when possible), e.g. to save a GIF without losing its frames.
    static func data(for url: URL) async -> Data? {
        await downloads.download(url)
    }

    private static func fetchData(for url: URL) async -> Data? {
        var request = URLRequest(url: url)
        request.cachePolicy = .returnCacheDataElseLoad
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse).map({ (200..<300).contains($0.statusCode) }) ?? true else { return nil }
        return data
    }

    private static func key(_ url: URL, _ side: Int) -> NSString { "\(side)|\(url.absoluteString)" as NSString }
    private static func animationKey(_ url: URL, maxPixel: Int) -> NSString { "anim|\(maxPixel)|\(url.absoluteString)" as NSString }

    /// Still pictures are keyed by the side they actually decode to, so a small picture that comes out
    /// the same at 1600 and 3072 is stored once. Before the first decode the size is unknown.
    private static func stillKey(_ url: URL, _ maxPixel: Int, preserveTallAspect: Bool = true) -> NSString {
        guard let size = sizeCache.object(forKey: url.absoluteString as NSString)?.cgSizeValue else {
            return key(url, maxPixel)
        }
        return key(url, decodedSide(width: size.width, height: size.height, maxPixel: maxPixel, preserveTallAspect: preserveTallAspect))
    }

    static func decodedSide(width: Double, height: Double, maxPixel: Int, preserveTallAspect: Bool = true) -> Int {
        guard preserveTallAspect else {
            return min(maxPixel, max(1, Int(max(width, height))))
        }
        return min(stillSide(width: width, height: height, maxPixel: maxPixel), max(1, Int(max(width, height))))
    }

    private static func decodeAndCache(
        _ data: Data,
        url: URL,
        maxPixel: Int,
        allowAnimated: Bool,
        preserveTallAspect: Bool
    ) -> UIImage? {
        guard !Task.isCancelled,
              let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary)
        else { return nil }
        let natural = naturalSize(source)
        if let natural {
            sizeCache.setObject(NSValue(cgSize: natural), forKey: url.absoluteString as NSString)
        }
        let count = CGImageSourceGetCount(source)
        if allowAnimated, count > 1, let animated = animation(source, count: count, maxPixel: maxPixel) {
            let k = animated.images != nil
                ? animationKey(url, maxPixel: maxPixel)
                : stillKey(url, maxPixel, preserveTallAspect: preserveTallAspect)
            cache.setObject(animated, forKey: k, cost: memoryCost(of: animated))
            return animated
        }
        let k = stillKey(url, maxPixel, preserveTallAspect: preserveTallAspect)
        if let hit = cache.object(forKey: k) { return hit }
        let side: Int
        if preserveTallAspect, let natural {
            side = stillSide(width: Double(natural.width), height: Double(natural.height), maxPixel: maxPixel)
        } else {
            side = maxPixel
        }
        guard !Task.isCancelled, let cgImage = thumbnail(source, at: 0, maxPixel: side) else { return nil }
        let image = UIImage(cgImage: cgImage)
        cache.setObject(image, forKey: k, cost: memoryCost(of: image))
        return image
    }

    /// Bytes held by an image; an animation counts each distinct frame once (repeats for timing share a CGImage).
    static func memoryCost(of image: UIImage) -> Int {
        guard let frames = image.images, !frames.isEmpty else { return pixelBytes(image) }
        return memoryCost(frames: frames)
    }

    static func memoryCost(frames: [UIImage]) -> Int {
        var seen = Set<ObjectIdentifier>()
        var total = 0
        for frame in frames {
            let identity = frame.cgImage.map { ObjectIdentifier($0) } ?? ObjectIdentifier(frame)
            if seen.insert(identity).inserted { total += pixelBytes(frame) }
        }
        return total
    }

    private static func pixelBytes(_ image: UIImage) -> Int {
        if let cg = image.cgImage { return cg.width * cg.height * 4 }
        return Int(image.size.width * image.scale * image.size.height * image.scale * 4)
    }

    /// Pixel size as displayed (EXIF orientations 5-8 swap width and height).
    private static func naturalSize(_ source: CGImageSource) -> CGSize? {
        guard let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = (properties[kCGImagePropertyPixelWidth] as? NSNumber)?.doubleValue,
              let height = (properties[kCGImagePropertyPixelHeight] as? NSNumber)?.doubleValue,
              width > 0, height > 0
        else { return nil }
        if let orientation = (properties[kCGImagePropertyOrientation] as? NSNumber)?.intValue, orientation >= 5 {
            return CGSize(width: height, height: width)
        }
        return CGSize(width: width, height: height)
    }

    /// Longest side to decode a still picture at. `maxPixel` limits the width: a tall picture (a long
    /// screenshot) keeps its height, otherwise a 1080×8000 one would come out ~200 px wide and blurry.
    /// Very long ones are scaled down to stay within a pixel budget (`maxPixel`² × 5, at most 16 MP).
    private static func stillSide(width: Double, height: Double, maxPixel: Int) -> Int {
        guard width > 0, height > 0, height > width else { return maxPixel }
        var scale = min(1, Double(maxPixel) / width)
        let budget = min(Double(maxPixel) * Double(maxPixel) * 5, 16_000_000)
        let pixels = width * height * scale * scale
        if pixels > budget { scale *= (budget / pixels).squareRoot() }
        return max(maxPixel, Int((height * scale).rounded(.down)))
    }

    private static func thumbnail(_ source: CGImageSource, at index: Int, maxPixel: Int) -> CGImage? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, index, options as CFDictionary)
    }

    private static func animation(_ source: CGImageSource, count: Int, maxPixel: Int) -> UIImage? {
        let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        let width = (properties?[kCGImagePropertyPixelWidth] as? Double) ?? 0
        let height = (properties?[kCGImagePropertyPixelHeight] as? Double) ?? 0
        guard width > 0, height > 0 else { return nil }

        // Long animations keep every n-th frame (with the skipped frames' time added to it).
        let step = max(1, Int((Double(count) / Double(maxFrames)).rounded(.up)))
        let kept = (count + step - 1) / step
        var scale = min(1, Double(maxPixel) / max(width, height))
        let bytes = width * height * scale * scale * 4 * Double(kept)
        if bytes > Double(animationBudget) { scale *= (Double(animationBudget) / bytes).squareRoot() }
        let side = max(16, Int((max(width, height) * scale).rounded()))

        var frames: [(image: CGImage, delay: Double)] = []
        var index = 0
        while index < count {
            if Task.isCancelled { return nil }
            guard let frame = thumbnail(source, at: index, maxPixel: side) else { index += step; continue }
            var delay = 0.0
            for skipped in index..<min(count, index + step) { delay += frameDelay(source, at: skipped) }
            frames.append((frame, delay))
            index += step
        }
        guard frames.count > 1 else { return frames.first.map { UIImage(cgImage: $0.image) } }

        // `animatedImage` shows every frame for the same time, so uneven delays repeat frames on a
        // shared 10 ms grid (repeats reuse the same CGImage, so they cost no memory).
        let ticks = frames.map { max(1, Int(($0.delay * 100).rounded())) }
        let unit = max(2, ticks.reduce(0) { gcd($0, $1) })
        var sequence: [UIImage] = []
        for (frame, tick) in zip(frames, ticks) {
            let image = UIImage(cgImage: frame.image)
            sequence.append(contentsOf: repeatElement(image, count: max(1, tick / unit)))
        }
        let total = Double(ticks.reduce(0, +)) / 100
        return UIImage.animatedImage(with: sequence, duration: total)
    }

    /// Per-frame delay as browsers play it: very short delays (≤ 10 ms) mean 100 ms.
    private static func frameDelay(_ source: CGImageSource, at index: Int) -> Double {
        let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any]
        let containers: [(CFString, CFString, CFString)] = [
            (kCGImagePropertyGIFDictionary, kCGImagePropertyGIFUnclampedDelayTime, kCGImagePropertyGIFDelayTime),
            (kCGImagePropertyWebPDictionary, kCGImagePropertyWebPUnclampedDelayTime, kCGImagePropertyWebPDelayTime),
            (kCGImagePropertyPNGDictionary, kCGImagePropertyAPNGUnclampedDelayTime, kCGImagePropertyAPNGDelayTime),
        ]
        for (container, unclamped, clamped) in containers {
            guard let dictionary = properties?[container] as? [CFString: Any] else { continue }
            let delay = (dictionary[unclamped] as? Double) ?? (dictionary[clamped] as? Double) ?? 0
            return delay > 0.011 ? delay : 0.1
        }
        return 0.1
    }

    private static func gcd(_ a: Int, _ b: Int) -> Int { b == 0 ? a : gcd(b, a % b) }
}

extension UIImage {
    /// The first frame of an animated image (or the image itself).
    var stillFrame: UIImage { images?.first ?? self }
    var isAnimated: Bool { (images?.count ?? 0) > 1 }
}

/// Image that loads itself and reports its natural aspect ratio. Animated pictures play while the
/// view is on screen (a `UIImageView` stops once it leaves the window), unless Reduce Motion is on.
struct ReaderRemoteImage: View {
    var url: URL
    var maxPixel = 1600
    var placeholder: Color
    /// The markup says this is a GIF; shows a badge until it plays.
    var animatedHint = false
    /// Called with the real aspect ratio once decoded (used when the markup had none).
    var onLoad: ((UIImage) -> Void)?

    @State private var image: UIImage?
    @State private var loadedURL: URL?
    @State private var failed = false
    @State private var attempt = 0
    @Environment(\.readerExport) private var export
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    init(
        url: URL,
        maxPixel: Int = 1600,
        placeholder: Color,
        animatedHint: Bool = false,
        onLoad: ((UIImage) -> Void)? = nil
    ) {
        self.url = url
        self.maxPixel = maxPixel
        self.placeholder = placeholder
        self.animatedHint = animatedHint
        self.onLoad = onLoad
        let hit = ReaderImageLoader.cached(url, maxPixel: maxPixel)
        _image = State(initialValue: hit)
        _loadedURL = State(initialValue: hit != nil ? url : nil)
    }

    private var plays: Bool { export == nil && !reduceMotion && scenePhase == .active && image?.isAnimated == true }
    private var showsBadge: Bool { export == nil && (image?.isAnimated == true || (image == nil && animatedHint)) && !plays }

    var body: some View {
        let activeImage = loadedURL == url ? image : ReaderImageLoader.cached(url, maxPixel: maxPixel)
        ZStack {
            placeholder
            if let image = export != nil ? export?.images[url]?.stillFrame : activeImage {
                if plays {
                    // Taps belong to the parent (opens the viewer); a hosted UIView would swallow them.
                    ReaderAnimatedImageView(image: image, animates: scenePhase == .active)
                        .allowsHitTesting(false)
                        .transition(.opacity)
                } else {
                    Image(uiImage: image.stillFrame)
                        .resizable()
                        .scaledToFill()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .clipped()
                        .transition(.opacity)
                }
            } else if failed, export == nil {
                ReaderLoadFailedView { attempt += 1 }
            }
        }
        .overlay(alignment: .bottomTrailing) {
            if showsBadge { ReaderGIFBadge().padding(6) }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: activeImage != nil)
        .task(id: ReaderLoadKey(url: url, attempt: attempt)) {
            failed = false
            if loadedURL == url, let image {
                onLoad?(image)
                return
            }
            if let hit = ReaderImageLoader.cached(url, maxPixel: maxPixel) {
                image = hit
                loadedURL = url
                onLoad?(hit)
                return
            }
            if let loaded = await ReaderImageLoader.load(url, maxPixel: maxPixel) {
                image = loaded
                loadedURL = url
                onLoad?(loaded)
            } else if !Task.isCancelled {
                failed = true
            }
        }
        .onDisappear {
            // Release strong UIImage ref when scrolled off-screen so NSCache can manage memory freely.
            image = nil
            loadedURL = nil
        }
    }
}

private struct ReaderLoadKey: Hashable {
    var url: URL?
    var attempt: Int
}

/// Small "couldn't load, tap to retry" placeholder. Shows just the symbol when the frame is tiny.
struct ReaderLoadFailedView: View {
    var dark = false
    var retry: () -> Void

    var body: some View {
        Button(action: retry) {
            ViewThatFits {
                VStack(spacing: 4) {
                    Image(systemName: "photo.badge.exclamationmark").font(.system(size: 20))
                    Text("加载失败，点按重试").font(.system(size: 11)).lineLimit(1)
                }
                Image(systemName: "photo.badge.exclamationmark").font(.system(size: 14))
            }
            .foregroundStyle(dark ? Color.white.opacity(0.7) : Color.secondary)
            .padding(4)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("加载失败，点按重试")
        .accessibilityAddTraits(.isButton)
    }
}

struct ReaderGIFBadge: View {
    var body: some View {
        Text("GIF")
            .font(.system(size: 10, weight: .bold))
            .foregroundStyle(.white)
            .padding(.horizontal, 5).padding(.vertical, 2)
            .background(.black.opacity(0.5), in: RoundedRectangle(cornerRadius: 3))
            .accessibilityHidden(true)
    }
}

/// Fills its frame (aspect fill, clipped) with an animated `UIImage`; never sizes itself.
struct ReaderAnimatedImageView: UIViewRepresentable {
    var image: UIImage
    var animates = true

    func makeUIView(context: Context) -> UIImageView {
        let view = UIImageView(image: animates ? image : image.stillFrame)
        view.contentMode = .scaleAspectFill
        view.clipsToBounds = true
        view.isUserInteractionEnabled = false
        view.setContentHuggingPriority(.defaultLow, for: .horizontal)
        view.setContentHuggingPriority(.defaultLow, for: .vertical)
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        view.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        return view
    }

    func updateUIView(_ view: UIImageView, context: Context) {
        let target = animates ? image : image.stillFrame
        if view.image !== target { view.image = target }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UIImageView, context: Context) -> CGSize? {
        CGSize(width: proposal.width ?? 0, height: proposal.height ?? 0)
    }
}

// MARK: - Full-screen viewer

struct ReaderImageViewer: View {
    var images: [ReaderImage]
    @State var index: Int
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Only the current page and its neighbours keep a decoded bitmap; others reload from the cache.
    @State private var loaded: [Int: UIImage] = [:]
    /// Pages that can't take a drag-down (zoomed in, or a long picture that scrolls vertically).
    @State private var locks: [Int: Bool] = [:]
    @State private var chromeHidden = false
    @State private var savedMessage: String?
    @State private var drag: CGSize = .zero
    @State private var dragActive: Bool?

    init(images: [ReaderImage], index: Int) {
        self.images = images
        _index = State(initialValue: index)
    }

    private var dragProgress: CGFloat { min(1, max(0, drag.height) / 300) }

    var body: some View {
        ZStack {
            // Intentionally fixed: the viewer stays black in both appearances (only lightened while dragging).
            Color.black.opacity(1 - 0.5 * dragProgress).ignoresSafeArea()
            TabView(selection: $index) {
                ForEach(Array(images.enumerated()), id: \.offset) { offset, picture in
                    ReaderZoomPage(url: picture.url, isNear: abs(offset - index) <= 1) { image in
                        if abs(offset - index) <= 1 { loaded[offset] = image }
                    } onTap: {
                        withAnimation(.easeInOut(duration: 0.15)) { chromeHidden.toggle() }
                    } onZoomLock: { locked in
                        locks[offset] = locked
                    } onShareAnimated: {
                        shareAnimated(picture.url)
                    }
                    .tag(offset)
                    .ignoresSafeArea()
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .ignoresSafeArea()
            .offset(drag)
            .scaleEffect(reduceMotion ? 1 : 1 - 0.12 * dragProgress)
            .simultaneousGesture(dismissDrag)

            VStack(spacing: 0) {
                HStack {
                    Button { dismiss() } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 16, weight: .semibold))
                            .frame(width: 44, height: 44)
                    }
                    .accessibilityLabel("关闭")
                    Spacer()
                    if images.count > 1 {
                        Text("\(index + 1) / \(images.count)")
                            .font(.system(size: 13).monospacedDigit())
                    }
                    Spacer()
                    if let image = loaded[index] {
                        Menu {
                            if image.isAnimated {
                                Button {
                                    shareAnimated(images[index].url)
                                } label: {
                                    Label("分享", systemImage: "square.and.arrow.up")
                                }
                            } else {
                                ShareLink(item: Image(uiImage: image.stillFrame), preview: SharePreview("图片", image: Image(uiImage: image.stillFrame))) {
                                    Label("分享", systemImage: "square.and.arrow.up")
                                }
                            }
                            Button {
                                let url = images[index].url
                                Task { savedMessage = await save(image, from: url) }
                            } label: {
                                Label("保存到相册", systemImage: "square.and.arrow.down")
                            }
                        } label: {
                            Image(systemName: "square.and.arrow.up")
                                .font(.system(size: 16, weight: .regular))
                                .frame(width: 44, height: 44)
                        }
                        .accessibilityLabel("分享或保存图片")
                    } else {
                        Color.clear.frame(width: 44, height: 44)
                    }
                }
                .padding(.horizontal, 6)
                .foregroundStyle(.white)
                .background(LinearGradient(colors: [.black.opacity(0.5), .clear], startPoint: .top, endPoint: .bottom))
                Spacer()
                if let caption = images[safe: index]?.caption {
                    Text(caption)
                        .font(.system(size: 13))
                        .foregroundStyle(.white.opacity(0.9))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 18)
                        .padding(.top, 24)
                        .padding(.bottom, 16)
                        .frame(maxWidth: .infinity)
                        .background(LinearGradient(colors: [.clear, .black.opacity(0.55)], startPoint: .top, endPoint: .bottom))
                }
            }
            .opacity((chromeHidden ? 0 : 1) * (1 - dragProgress))
            .allowsHitTesting(!chromeHidden)

            if let savedMessage {
                Text(savedMessage)
                    .font(.system(size: 13))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .background(.black.opacity(0.7), in: Capsule())
                    .task {
                        try? await Task.sleep(for: .seconds(1.4))
                        self.savedMessage = nil
                    }
            }
        }
        .preferredColorScheme(.dark)
        .statusBarHidden(chromeHidden)
        .onChange(of: savedMessage) { _, message in
            if let message { AccessibilityNotification.Announcement(message).post() }
        }
        .onChange(of: index) {
            loaded = loaded.filter { abs($0.key - index) <= 1 }
        }
        .onDisappear { ReaderImageLoader.purgeShareTemp() }
    }

    /// Drag down to dismiss while the picture is not zoomed: follows the finger, fades the chrome,
    /// closes past ~120 pt or on a fast flick, otherwise springs back.
    private var dismissDrag: some Gesture {
        DragGesture(minimumDistance: 12)
            .onChanged { value in
                if dragActive == nil {
                    let t = value.translation
                    dragActive = !(locks[index] ?? false) && t.height > 0 && abs(t.height) > abs(t.width) * 1.2
                }
                guard dragActive == true else { return }
                drag = CGSize(width: value.translation.width, height: max(0, value.translation.height))
            }
            .onEnded { value in
                defer { dragActive = nil }
                guard dragActive == true else { return }
                let flick = value.predictedEndTranslation.height > 160 && value.translation.height > 24
                if value.translation.height > 100 || flick {
                    dismiss()
                } else {
                    withAnimation(Motion.anim(Motion.snappy, reduceMotion: reduceMotion)) { drag = .zero }
                }
            }
    }

    private func shareAnimated(_ url: URL) {
        Task {
            guard let file = await ReaderGIFFile.prepare(url) else { savedMessage = "分享失败"; return }
            ReaderSharePresenter.present([file])
        }
    }

    /// Saved from the original bytes so Photos keeps full resolution (and animation); the decoded
    /// bitmap is only a fallback when the bytes can't be fetched.
    private func save(_ image: UIImage, from url: URL) async -> String {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else { return "没有相册权限，请在系统设置中允许" }
        let data = await ReaderImageLoader.data(for: url)
        do {
            try await PHPhotoLibrary.shared().performChanges {
                if let data {
                    PHAssetCreationRequest.forAsset().addResource(with: .photo, data: data, options: nil)
                } else {
                    PHAssetChangeRequest.creationRequestForAsset(from: image.stillFrame)
                }
            }
            return "已保存到相册"
        } catch {
            return "保存失败"
        }
    }
}

/// Writes a picture's original bytes to a temp file named like the source (`v2-…_b.gif`), only when
/// the user shares it. The folder is deleted when the viewer closes (and at launch).
enum ReaderGIFFile {
    static var folder: URL { FileManager.default.temporaryDirectory.appendingPathComponent("ReaderShare", isDirectory: true) }

    static func prepare(_ url: URL) async -> URL? {
        guard let data = await ReaderImageLoader.data(for: url) else { return nil }
        let folder = folder
        let name = url.lastPathComponent.isEmpty ? "image.gif" : url.lastPathComponent
        let file = folder.appendingPathComponent(name)
        return await Task.detached(priority: .utility) {
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            do {
                try data.write(to: file, options: .atomic)
                return file
            } catch {
                return nil
            }
        }.value
    }
}

extension ReaderImageLoader {
    /// Deletes the share temp folder off the main thread.
    static func purgeShareTemp() {
        Task.detached(priority: .utility) {
            try? FileManager.default.removeItem(at: ReaderGIFFile.folder)
        }
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}

private struct ReaderPageKey: Hashable {
    var url: URL
    var near: Bool
    var attempt: Int
}

/// One zoomable page, backed by `UIScrollView` for native pinch / double-tap behaviour.
/// Far-away pages (`isNear == false`) drop their bitmap; it comes back from the cache when they are near again.
struct ReaderZoomPage: View {
    var url: URL
    var isNear = true
    var onLoad: (UIImage) -> Void
    var onTap: () -> Void
    var onZoomLock: (Bool) -> Void = { _ in }
    var onShareAnimated: () -> Void = {}
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var image: UIImage?
    @State private var failed = false
    @State private var attempt = 0

    var body: some View {
        ZStack {
            if let image {
                ReaderZoomScrollView(
                    image: image,
                    animates: scenePhase == .active && !reduceMotion,
                    onTap: onTap,
                    onZoomLock: onZoomLock
                )
                    .contextMenu {
                        if image.isAnimated {
                            Button(action: onShareAnimated) {
                                Label("分享", systemImage: "square.and.arrow.up")
                            }
                        } else {
                            ShareLink(item: Image(uiImage: image.stillFrame), preview: SharePreview("图片", image: Image(uiImage: image.stillFrame))) {
                                Label("分享", systemImage: "square.and.arrow.up")
                            }
                        }
                    }
            } else if failed {
                ReaderLoadFailedView(dark: true) { attempt += 1 }
            } else {
                ProgressView().tint(.white)
            }
        }
        .task(id: ReaderPageKey(url: url, near: isNear, attempt: attempt)) {
            guard isNear else {
                image = nil
                failed = false
                return
            }
            failed = false
            if let loaded = await ReaderImageLoader.load(url, maxPixel: 3072) {
                image = loaded
                onLoad(loaded)
            } else if !Task.isCancelled {
                failed = true
            }
        }
        .onDisappear {
            image = nil
        }
    }
}

final class ReaderZoomContainer: UIScrollView {
    var onLayout: (() -> Void)?
    override func layoutSubviews() {
        super.layoutSubviews()
        onLayout?()
    }
}

struct ReaderZoomScrollView: UIViewRepresentable {
    var image: UIImage
    var animates: Bool = true
    var onTap: () -> Void
    var onZoomLock: (Bool) -> Void = { _ in }

    func makeCoordinator() -> Coordinator { Coordinator(onTap: onTap, onZoomLock: onZoomLock) }

    func makeUIView(context: Context) -> UIScrollView {
        let scroll = ReaderZoomContainer()
        scroll.onLayout = { [weak coordinator = context.coordinator] in coordinator?.layoutImage() }
        scroll.delegate = context.coordinator
        scroll.minimumZoomScale = 1
        scroll.maximumZoomScale = 5
        scroll.showsVerticalScrollIndicator = false
        scroll.showsHorizontalScrollIndicator = false
        scroll.contentInsetAdjustmentBehavior = .never
        scroll.backgroundColor = .clear
        scroll.bouncesZoom = true

        context.coordinator.baseImage = image
        let imageView = UIImageView(image: animates ? image : image.stillFrame)
        imageView.contentMode = .scaleAspectFit
        imageView.isUserInteractionEnabled = true
        scroll.addSubview(imageView)
        context.coordinator.imageView = imageView
        context.coordinator.scrollView = scroll

        let double = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.doubleTap(_:)))
        double.numberOfTapsRequired = 2
        scroll.addGestureRecognizer(double)
        let single = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.singleTap))
        single.require(toFail: double)
        scroll.addGestureRecognizer(single)
        return scroll
    }

    func updateUIView(_ scroll: UIScrollView, context: Context) {
        context.coordinator.onTap = onTap
        context.coordinator.onZoomLock = onZoomLock
        let target = animates ? image : image.stillFrame
        if context.coordinator.baseImage !== image {
            context.coordinator.baseImage = image
            context.coordinator.imageView?.image = target
            context.coordinator.lastBounds = .zero
            scroll.zoomScale = 1
            scroll.setNeedsLayout()
        } else if context.coordinator.imageView?.image !== target {
            context.coordinator.imageView?.image = target
        }
    }

    final class Coordinator: NSObject, UIScrollViewDelegate {
        var onTap: () -> Void
        var onZoomLock: (Bool) -> Void
        private var lastLock: Bool?
        var baseImage: UIImage?
        weak var imageView: UIImageView?
        weak var scrollView: UIScrollView?
        var lastBounds: CGSize = .zero

        init(onTap: @escaping () -> Void, onZoomLock: @escaping (Bool) -> Void) {
            self.onTap = onTap
            self.onZoomLock = onZoomLock
        }

        /// Tells the viewer whether a vertical drag belongs to this page (zoomed, or a long picture not at top).
        private func reportLock() {
            guard let scrollView else { return }
            let isLongScrolledAway = scrollView.contentSize.height > scrollView.bounds.height + 1
                && scrollView.contentOffset.y > -scrollView.contentInset.top + 2
            let locked = scrollView.zoomScale > 1.01 || isLongScrolledAway
            guard locked != lastLock else { return }
            lastLock = locked
            DispatchQueue.main.async { [weak self] in self?.onZoomLock(locked) }
        }

        func viewForZooming(in scrollView: UIScrollView) -> UIView? { imageView }

        func scrollViewDidZoom(_ scrollView: UIScrollView) {
            center()
            reportLock()
        }

        func scrollViewDidScroll(_ scrollView: UIScrollView) {
            reportLock()
        }

        /// Fits the image into the scroll view at zoom 1. A long picture (fitted whole it would be a thin
        /// strip) fills the width instead and scrolls vertically from its top.
        func layoutImage() {
            guard let scrollView, let imageView, let image = imageView.image,
                  scrollView.bounds.size != .zero, scrollView.bounds.size != lastBounds else { return }
            lastBounds = scrollView.bounds.size
            scrollView.zoomScale = 1
            let bounds = scrollView.bounds.size
            let fit = min(bounds.width / image.size.width, bounds.height / image.size.height)
            let isLong = image.size.width * fit < bounds.width * 0.6
            let scale = isLong ? bounds.width / image.size.width : fit
            imageView.frame = CGRect(x: 0, y: 0, width: image.size.width * scale, height: image.size.height * scale)
            scrollView.contentSize = imageView.frame.size
            // A long picture starts below the status bar and close button and can scroll clear of the home bar.
            let safe = scrollView.window?.safeAreaInsets ?? .zero
            scrollView.contentInset = isLong ? UIEdgeInsets(top: safe.top + 44, left: 0, bottom: safe.bottom, right: 0) : .zero
            scrollView.contentOffset = CGPoint(x: 0, y: -scrollView.contentInset.top)
            center()
            reportLock()
        }

        private func center() {
            guard let scrollView, let imageView else { return }
            let bounds = scrollView.bounds.size
            var frame = imageView.frame
            frame.origin.x = frame.width < bounds.width ? (bounds.width - frame.width) / 2 : 0
            frame.origin.y = frame.height < bounds.height ? (bounds.height - frame.height) / 2 : 0
            imageView.frame = frame
        }

        @objc func singleTap() { onTap() }

        @objc func doubleTap(_ gesture: UITapGestureRecognizer) {
            guard let scrollView else { return }
            if scrollView.zoomScale > 1.01 {
                scrollView.setZoomScale(1, animated: true)
            } else {
                let point = gesture.location(in: imageView)
                let target: CGFloat = 2.5
                let size = CGSize(width: scrollView.bounds.width / target, height: scrollView.bounds.height / target)
                scrollView.zoom(to: CGRect(x: point.x - size.width / 2, y: point.y - size.height / 2, width: size.width, height: size.height), animated: true)
            }
        }
    }
}
