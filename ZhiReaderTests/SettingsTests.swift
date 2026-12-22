import XCTest
@testable import ZhiReader

final class SettingsTests: XCTestCase {
    func testLinkOpenModeRoundTrip() {
        for mode in LinkOpenMode.allCases {
            XCTAssertEqual(LinkOpenMode(rawValue: mode.rawValue), mode)
        }
        XCTAssertEqual(LinkOpenMode.inApp.label, "App 内")
        XCTAssertEqual(LinkOpenMode.safari.label, "Safari")
    }

    func testOnlyHTTPLinksAreWebURLs() {
        XCTAssertTrue(LinkOpener.isWebURL(URL(string: "https://github.com/zly2006/zhihu-plus-plus")!))
        XCTAssertTrue(LinkOpener.isWebURL(URL(string: "HTTP://example.com")!))
        XCTAssertFalse(LinkOpener.isWebURL(URL(string: "mailto:a@b.com")!))
        XCTAssertFalse(LinkOpener.isWebURL(URL(string: "tel:123")!))
    }

    func testCacheSizeFormatting() {
        XCTAssertEqual(ImageCacheStore.format(0), "0 MB")
        XCTAssertEqual(ImageCacheStore.format(12_345_678), "12.3 MB")
        XCTAssertEqual(ImageCacheStore.format(250_000_000), "250 MB")
        XCTAssertEqual(ImageCacheStore.format(10_000), "<0.1 MB")
    }

    func testAlternateIconNames() {
        XCTAssertNil(AppIconChoice.light.alternateName)
        XCTAssertEqual(AppIconChoice.dark.alternateName, "AppIconDark")
        XCTAssertEqual(AppIconChoice.mono.alternateName, "AppIconMono")
        XCTAssertEqual(AppIconChoice(alternateName: "AppIconMono"), .mono)
        XCTAssertEqual(AppIconChoice(alternateName: nil), .light)
    }

    private func makeDefaults() -> (UserDefaults, String) {
        let suite = "SettingsTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return (defaults, suite)
    }

    func testEachSettingWritesOnlyItsOwnKey() {
        let (defaults, suite) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = AppSettings(defaults: defaults)
        settings.appearance = .dark
        XCTAssertEqual(defaults.string(forKey: "appearance"), "dark")
        XCTAssertNil(defaults.object(forKey: "readerFontSize"))
        XCTAssertNil(defaults.data(forKey: "filter"), "the filter is written only when it changes")

        settings.filter.minVotes = 20
        XCTAssertNotNil(defaults.data(forKey: "filter"))
        let reloaded = AppSettings(defaults: defaults)
        XCTAssertEqual(reloaded.appearance, .dark)
        XCTAssertEqual(reloaded.filter.minVotes, 20)
    }

    func testUndecodableFilterIsBackedUpNotLost() {
        let (defaults, suite) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let garbage = Data("not json".utf8)
        defaults.set(garbage, forKey: "filter")
        let filter = AppSettings.loadFilter(from: defaults)
        XCTAssertEqual(filter, ContentFilter())
        XCTAssertEqual(defaults.data(forKey: AppSettings.filterBackupKey), garbage)
    }

    func testStoredFilterMissingNewKeysStillLoads() {
        let (defaults, suite) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(Data(#"{"keywords":["考研"],"blockedUserTokens":["moss"]}"#.utf8), forKey: "filter")
        let filter = AppSettings.loadFilter(from: defaults)
        XCTAssertEqual(filter.keywords, ["考研"])
        XCTAssertEqual(filter.blockedUserTokens, ["moss"])
        XCTAssertNil(defaults.data(forKey: AppSettings.filterBackupKey))
    }

    func testKeepScreenAwakeWhileReadingDefaultsFalseAndPersists() {
        let (defaults, suite) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = AppSettings(defaults: defaults)
        XCTAssertFalse(settings.keepScreenAwakeWhileReading)
        XCTAssertNil(defaults.object(forKey: "keepScreenAwakeWhileReading"))

        settings.keepScreenAwakeWhileReading = true
        XCTAssertEqual(defaults.object(forKey: "keepScreenAwakeWhileReading") as? Bool, true)
        let reloaded = AppSettings(defaults: defaults)
        XCTAssertTrue(reloaded.keepScreenAwakeWhileReading)
    }
}
