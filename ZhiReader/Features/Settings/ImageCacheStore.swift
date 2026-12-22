import Foundation

/// Remote images (avatars, thumbnails via `AsyncImage`, reader images via `ReaderImageLoader`)
/// are loaded with `URLSession.shared`, so they live in `URLCache.shared`'s disk cache.
/// This gives that cache a useful size, reports it and clears it.
enum ImageCacheStore {
    static let memoryCapacity = 32 * 1024 * 1024
    static let diskCapacity = 300 * 1024 * 1024

    /// The system default (10 MB on disk) evicts almost immediately for an image-heavy reader.
    /// Runs once however often it is called (static initialisers run exactly once).
    static func configure() { _ = applied }

    private static let applied: Void = {
        let cache = URLCache.shared
        if cache.memoryCapacity < memoryCapacity { cache.memoryCapacity = memoryCapacity }
        if cache.diskCapacity < diskCapacity { cache.diskCapacity = diskCapacity }
    }()

    /// Bytes currently stored on disk.
    static var diskUsage: Int { URLCache.shared.currentDiskUsage }

    static func clear() {
        URLCache.shared.removeAllCachedResponses()
        ReaderImageLoader.clearMemoryCache()
    }

    /// "12.3 MB", "0 MB".
    static func format(_ bytes: Int) -> String {
        let megabytes = Double(bytes) / 1_000_000
        if bytes <= 0 { return "0 MB" }
        if megabytes < 0.1 { return "<0.1 MB" }
        if megabytes >= 100 { return String(format: "%.0f MB", megabytes) }
        return String(format: "%.1f MB", megabytes)
    }
}
