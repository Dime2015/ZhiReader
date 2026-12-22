import XCTest
@testable import ZhiReader

@MainActor
final class SessionLogoutTests: XCTestCase {
    private func makeDefaults() -> (UserDefaults, String) {
        let suite = "SessionLogoutTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return (defaults, suite)
    }

    func testBaselineResetForgetsBaselines() {
        let (defaults, suite) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let category = NotificationCategory.allCases[0]
        _ = NotificationReadBaseline.apply([category: 99], defaults: defaults)
        NotificationReadBaseline.markRead([category], defaults: defaults)
        XCTAssertEqual(NotificationReadBaseline.apply([category: 99], defaults: defaults)[category], 0)
        NotificationReadBaseline.reset(defaults: defaults)
        XCTAssertEqual(NotificationReadBaseline.apply([category: 99], defaults: defaults)[category], 99)
    }

    func testReaderThemeIsStoredPerAppearance() {
        let (defaults, suite) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = AppSettings(defaults: defaults)
        XCTAssertEqual(settings.readerTheme(dark: false), .white)
        XCTAssertEqual(settings.readerTheme(dark: true), .black)

        settings.readerTheme = .sepia
        settings.readerTheme = .gray
        XCTAssertEqual(settings.readerTheme(dark: false), .sepia)
        XCTAssertEqual(settings.readerTheme(dark: true), .gray)

        let reloaded = AppSettings(defaults: defaults)
        XCTAssertEqual(reloaded.readerLightTheme, .sepia)
        XCTAssertEqual(reloaded.readerDarkTheme, .gray)
    }

    func testReaderThemeCannotMismatchAppearance() {
        let (defaults, suite) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = AppSettings(defaults: defaults)
        settings.readerDarkTheme = .white
        settings.readerLightTheme = .black
        XCTAssertEqual(settings.readerDarkTheme, .black)
        XCTAssertEqual(settings.readerLightTheme, .white)
        XCTAssertTrue(settings.readerTheme(dark: true).isDark)
        XCTAssertFalse(settings.readerTheme(dark: false).isDark)

        // Stored values of the wrong kind are ignored too.
        defaults.set("white", forKey: "readerDarkTheme")
        defaults.set("gray", forKey: "readerLightTheme")
        let reloaded = AppSettings(defaults: defaults)
        XCTAssertEqual(reloaded.readerDarkTheme, .black)
        XCTAssertEqual(reloaded.readerLightTheme, .white)
    }

    func testOldSingleReaderThemeMigrates() {
        let (defaults, suite) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set("sepia", forKey: "readerTheme")
        let settings = AppSettings(defaults: defaults)
        XCTAssertEqual(settings.readerLightTheme, .sepia)
        XCTAssertEqual(settings.readerDarkTheme, .black)
        XCTAssertNil(defaults.string(forKey: "readerTheme"))
    }
}
