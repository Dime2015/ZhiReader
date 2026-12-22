import SwiftUI
import UIKit

/// User preferences persisted in UserDefaults. Shared via `.environment(AppSettings.shared)`.
///
/// Each property writes only its own key when it changes (the filter only when it actually changed).
/// On iPad (`isPad == true`), typography keys use the `"pad."` prefix so iPad font sizes and column
/// width never overwrite iPhone settings.
@Observable
final class AppSettings {
    static let shared = AppSettings(
        defaults: .standard,
        isPad: UIDevice.current.userInterfaceIdiom == .pad
    )

    /// Raw bytes of a stored filter that could not be decoded are kept here instead of being lost.
    static let filterBackupKey = "filter.backup"

    let isPad: Bool
    private var typoPrefix: String { isPad ? "pad." : "" }

    // Appearance (shared across device profiles)
    var appearance: AppearanceMode { didSet { defaults.set(appearance.rawValue, forKey: "appearance") } }

    /// Reader background while the app is light (白 or 米) and while it is dark (黑 or 灰). Kept apart so
    /// the reader always matches the app appearance: a white page in dark mode can't be configured.
    var readerLightTheme: ReaderTheme {
        didSet {
            if readerLightTheme.isDark { readerLightTheme = oldValue; return }
            defaults.set(readerLightTheme.rawValue, forKey: "readerLightTheme")
        }
    }
    var readerDarkTheme: ReaderTheme {
        didSet {
            if !readerDarkTheme.isDark { readerDarkTheme = oldValue; return }
            defaults.set(readerDarkTheme.rawValue, forKey: "readerDarkTheme")
        }
    }

    /// The effective reader theme: the light choice in light mode, the dark choice in dark mode.
    /// Setting it stores the theme under the appearance it belongs to.
    var readerTheme: ReaderTheme {
        get { readerTheme(dark: AppChrome.shared.isDarkAppearance) }
        set { if newValue.isDark { readerDarkTheme = newValue } else { readerLightTheme = newValue } }
    }

    func readerTheme(dark: Bool) -> ReaderTheme { dark ? readerDarkTheme : readerLightTheme }

    // Reader typography (device-isolated on iPad via `pad.` prefix)
    var readerFont: FontManager.Family { didSet { defaults.set(readerFont.rawValue, forKey: "\(typoPrefix)readerFont") } }
    var readerFontSize: Double { didSet { defaults.set(readerFontSize, forKey: "\(typoPrefix)readerFontSize") } }
    /// Line height multiple: 1.55 紧凑 / 1.75 标准 / 2.0 宽松.
    var readerLineSpacing: Double { didSet { defaults.set(readerLineSpacing, forKey: "\(typoPrefix)readerLineSpacing") } }
    var padReadingWidth: PadReadingWidth { didSet { defaults.set(padReadingWidth.rawValue, forKey: "pad.readingWidth") } }
    var showThumbnails: Bool { didSet { defaults.set(showThumbnails, forKey: "showThumbnails") } }
    /// Where http(s) links open: inside the app (SFSafariViewController) or in the system browser.
    var linkOpenMode: LinkOpenMode { didSet { defaults.set(linkOpenMode.rawValue, forKey: "linkOpenMode") } }
    /// Keep the screen awake while an active foreground reader view is open. Defaults to false.
    var keepScreenAwakeWhileReading: Bool { didSet { defaults.set(keepScreenAwakeWhileReading, forKey: "keepScreenAwakeWhileReading") } }

    // List typography (feeds, channel bar, screen titles; device-isolated on iPad)
    var listTitleFont: FontManager.Family { didSet { defaults.set(listTitleFont.rawValue, forKey: "\(typoPrefix)listTitleFont") } }
    var listTitleSize: Double { didSet { defaults.set(listTitleSize, forKey: "\(typoPrefix)listTitleSize") } }
    var listBodyFont: FontManager.Family { didSet { defaults.set(listBodyFont.rawValue, forKey: "\(typoPrefix)listBodyFont") } }
    var listBodySize: Double { didSet { defaults.set(listBodySize, forKey: "\(typoPrefix)listBodySize") } }

    var readerFontSizeRange: ClosedRange<Double> { isPad ? 14.0...24.0 : 13.0...21.0 }
    var listTitleSizeRange: ClosedRange<Double> { isPad ? 14.0...22.0 : 13.0...19.0 }
    var listBodySizeRange: ClosedRange<Double> { isPad ? 12.0...18.0 : 11.0...16.0 }

    // Reading history
    /// Report what is read to Zhihu's cloud history (`read_history/add`). Off keeps history on this device only.
    var syncReadHistory: Bool { didSet { defaults.set(syncReadHistory, forKey: "syncReadHistory") } }

    // Filtering
    var filter: ContentFilter { didSet { saveFilterIfChanged() } }
    @ObservationIgnored private(set) var compiledFilter: CompiledFilter

    private let defaults: UserDefaults
    /// The filter as last written (or loaded), so unrelated writes don't re-encode it.
    @ObservationIgnored private var savedFilter: ContentFilter?

    /// `shared` uses `.standard`; tests pass their own suite.
    init(defaults: UserDefaults, isPad: Bool = false) {
        self.defaults = defaults
        self.isPad = isPad
        let prefix = isPad ? "pad." : ""

        appearance = AppearanceMode(rawValue: defaults.string(forKey: "appearance") ?? "") ?? .system
        var light = defaults.string(forKey: "readerLightTheme").flatMap(ReaderTheme.init(rawValue:))
        var dark = defaults.string(forKey: "readerDarkTheme").flatMap(ReaderTheme.init(rawValue:))
        // The short-lived single "readerTheme" choice: keep it under the appearance it belongs to.
        if let old = defaults.string(forKey: "readerTheme").flatMap(ReaderTheme.init(rawValue:)) {
            if old.isDark { dark = dark ?? old } else { light = light ?? old }
            defaults.removeObject(forKey: "readerTheme")
        }
        readerLightTheme = light.flatMap { $0.isDark ? nil : $0 } ?? .white
        readerDarkTheme = dark.flatMap { $0.isDark ? $0 : nil } ?? .black

        readerFont = FontManager.Family(rawValue: defaults.string(forKey: "\(prefix)readerFont") ?? "") ?? .song
        let size = defaults.double(forKey: "\(prefix)readerFontSize")
        readerFontSize = size == 0 ? (isPad ? 17 : 15) : size
        let spacing = defaults.double(forKey: "\(prefix)readerLineSpacing")
        readerLineSpacing = spacing == 0 ? 1.75 : spacing
        padReadingWidth = PadReadingWidth(rawValue: defaults.string(forKey: "pad.readingWidth") ?? "") ?? .standard
        showThumbnails = defaults.object(forKey: "showThumbnails") as? Bool ?? true
        linkOpenMode = LinkOpenMode(rawValue: defaults.string(forKey: "linkOpenMode") ?? "") ?? .inApp
        keepScreenAwakeWhileReading = defaults.object(forKey: "keepScreenAwakeWhileReading") as? Bool ?? false
        syncReadHistory = defaults.object(forKey: "syncReadHistory") as? Bool ?? true
        listTitleFont = FontManager.Family(rawValue: defaults.string(forKey: "\(prefix)listTitleFont") ?? "") ?? .song
        let titleSize = defaults.double(forKey: "\(prefix)listTitleSize")
        listTitleSize = titleSize == 0 ? (isPad ? 16 : 15) : titleSize
        listBodyFont = FontManager.Family(rawValue: defaults.string(forKey: "\(prefix)listBodyFont") ?? "") ?? .sans
        let bodySize = defaults.double(forKey: "\(prefix)listBodySize")
        listBodySize = bodySize == 0 ? (isPad ? 13.5 : 12.5) : bodySize
        let loadedFilter = Self.loadFilter(from: defaults)
        filter = loadedFilter
        savedFilter = loadedFilter
        compiledFilter = CompiledFilter(loadedFilter)
    }

    private func saveFilterIfChanged() {
        compiledFilter = CompiledFilter(filter)
        guard filter != savedFilter, let data = try? JSONEncoder().encode(filter) else { return }
        savedFilter = filter
        defaults.set(data, forKey: "filter")
    }

    /// Decodes the stored filter. Missing fields fall back to defaults (see `ContentFilter.init(from:)`);
    /// if the data can't be decoded at all, it is copied to `filterBackupKey` before starting empty.
    static func loadFilter(from defaults: UserDefaults) -> ContentFilter {
        guard let data = defaults.data(forKey: "filter") else { return ContentFilter() }
        if let decoded = try? JSONDecoder().decode(ContentFilter.self, from: data) { return decoded }
        if defaults.data(forKey: filterBackupKey) == nil {
            defaults.set(data, forKey: filterBackupKey)
        }
        return ContentFilter()
    }
}

/// 浅色 / 深色 / 跟随系统.
enum AppearanceMode: String, CaseIterable, Identifiable {
    case light, dark, system
    var id: String { rawValue }

    var label: String {
        switch self {
        case .light: "浅色"
        case .dark: "深色"
        case .system: "跟随系统"
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .light: .light
        case .dark: .dark
        case .system: nil
        }
    }
}

/// 链接打开方式.
enum LinkOpenMode: String, CaseIterable, Identifiable {
    case inApp, safari
    var id: String { rawValue }

    var label: String {
        switch self {
        case .inApp: "App 内"
        case .safari: "Safari"
        }
    }
}

/// Client-side filtering rules applied to every list before it reaches the UI.
///
/// Decoding is tolerant (`init(from:)` below): a field missing from stored JSON, or one that fails to
/// decode, falls back to its default, so adding a field never wipes the user's lists.
struct ContentFilter: Codable, Hashable {
    var hideAds = true
    var hidePaid = true
    var hideVideo = false
    var hidePromotion = true
    var minVotes = 0
    /// Plain substrings, or regular expressions written as `/pattern/`.
    var keywords: [String] = []
    var blockedUserTokens: [String] = []
    var blockedTopicIDs: [String] = []
    /// Display names of blocked topics (id → name), when known at blocking time.
    var blockedTopicNames: [String: String] = [:]

    enum CodingKeys: String, CodingKey {
        case hideAds, hidePaid, hideVideo, hidePromotion, minVotes, keywords, blockedUserTokens, blockedTopicIDs
        case blockedTopicNames
    }

    func allows(_ item: FeedItem) -> Bool {
        if hideAds && item.isAd { return false }
        if hidePaid && item.isPaid { return false }
        if hidePromotion && item.isPromotion { return false }
        if hideVideo && item.ref.kind == .video { return false }
        if item.ref.kind == .answer && item.voteCount < minVotes { return false }
        if let token = item.author?.urlToken, blockedUserTokens.contains(token) { return false }
        if !blockedTopicIDs.isEmpty && item.topicIDs.contains(where: blockedTopicIDs.contains) { return false }
        guard !keywords.isEmpty else { return true }
        let haystack = item.title + "\n" + item.excerpt
        return !keywords.contains { Self.matches($0, in: haystack) }
    }

    /// Case-insensitive for both plain keywords and `/pattern/` regexes (compiled once, cached).
    static func matches(_ keyword: String, in text: String) -> Bool {
        let trimmed = keyword.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return false }
        if trimmed.count > 2, trimmed.hasPrefix("/"), trimmed.hasSuffix("/") {
            let pattern = String(trimmed.dropFirst().dropLast())
            guard let regex = KeywordRegexCache.shared.regex(for: pattern) else { return false }
            return regex.firstMatch(in: text, options: [], range: NSRange(text.startIndex..., in: text)) != nil
        }
        return text.localizedCaseInsensitiveContains(trimmed)
    }
}

extension ContentFilter {
    init(from decoder: Decoder) throws {
        self.init()
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func value<T: Decodable>(_ key: CodingKeys, _ fallback: T) -> T {
            if let decoded = try? c.decodeIfPresent(T.self, forKey: key) { return decoded }
            return fallback
        }
        hideAds = value(.hideAds, hideAds)
        hidePaid = value(.hidePaid, hidePaid)
        hideVideo = value(.hideVideo, hideVideo)
        hidePromotion = value(.hidePromotion, hidePromotion)
        minVotes = value(.minVotes, minVotes)
        keywords = value(.keywords, keywords)
        blockedUserTokens = value(.blockedUserTokens, blockedUserTokens)
        blockedTopicIDs = value(.blockedTopicIDs, blockedTopicIDs)
        blockedTopicNames = value(.blockedTopicNames, blockedTopicNames)
    }
}

/// Compiled `/pattern/` keywords, shared by every filter check. Invalid patterns are remembered too.
final class KeywordRegexCache: @unchecked Sendable {
    static let shared = KeywordRegexCache()

    private let lock = NSLock()
    private var compiled: [String: NSRegularExpression] = [:]
    private var invalid: Set<String> = []

    func regex(for pattern: String) -> NSRegularExpression? {
        lock.lock()
        defer { lock.unlock() }
        if let regex = compiled[pattern] { return regex }
        if invalid.contains(pattern) { return nil }
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            invalid.insert(pattern)
            return nil
        }
        if compiled.count >= 256 { compiled.removeAll() }
        compiled[pattern] = regex
        return regex
    }
}

/// Precompiled representation of `ContentFilter` using O(1) `Set` lookups and cached regexes.
struct CompiledFilter {
    let hideAds: Bool
    let hidePaid: Bool
    let hidePromotion: Bool
    let hideVideo: Bool
    let minVotes: Int
    let blockedUsers: Set<String>
    let blockedTopics: Set<String>
    let plainKeywords: [String]
    let regexKeywords: [NSRegularExpression]
    let hasKeywords: Bool

    init(_ filter: ContentFilter) {
        hideAds = filter.hideAds
        hidePaid = filter.hidePaid
        hidePromotion = filter.hidePromotion
        hideVideo = filter.hideVideo
        minVotes = filter.minVotes
        blockedUsers = Set(filter.blockedUserTokens)
        blockedTopics = Set(filter.blockedTopicIDs)
        var plain: [String] = []
        var regexes: [NSRegularExpression] = []
        for raw in filter.keywords {
            let trimmed = raw.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { continue }
            if trimmed.count > 2, trimmed.hasPrefix("/"), trimmed.hasSuffix("/") {
                let pattern = String(trimmed.dropFirst().dropLast())
                if let regex = KeywordRegexCache.shared.regex(for: pattern) {
                    regexes.append(regex)
                }
            } else {
                plain.append(trimmed)
            }
        }
        plainKeywords = plain
        regexKeywords = regexes
        hasKeywords = !plain.isEmpty || !regexes.isEmpty
    }

    func allows(_ item: FeedItem) -> Bool {
        if hideAds && item.isAd { return false }
        if hidePaid && item.isPaid { return false }
        if hidePromotion && item.isPromotion { return false }
        if hideVideo && item.ref.kind == .video { return false }
        if item.ref.kind == .answer && item.voteCount < minVotes { return false }
        if !blockedUsers.isEmpty, let token = item.author?.urlToken, blockedUsers.contains(token) { return false }
        if !blockedTopics.isEmpty, item.topicIDs.contains(where: blockedTopics.contains) { return false }
        guard hasKeywords else { return true }
        let haystack = item.title + "\n" + item.excerpt
        for keyword in plainKeywords where haystack.localizedCaseInsensitiveContains(keyword) {
            return false
        }
        if !regexKeywords.isEmpty {
            let range = NSRange(haystack.startIndex..., in: haystack)
            for regex in regexKeywords where regex.firstMatch(in: haystack, options: [], range: range) != nil {
                return false
            }
        }
        return true
    }
}
