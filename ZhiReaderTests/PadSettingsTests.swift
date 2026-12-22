import XCTest
@testable import ZhiReader

final class PadSettingsTests: XCTestCase {
    private func makeDefaults() -> (UserDefaults, String) {
        let suite = "PadSettingsTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return (defaults, suite)
    }

    func testPadDefaultsMatchIPadMiniTypography() {
        let (defaults, suite) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        let phone = AppSettings(defaults: defaults, isPad: false)
        let pad = AppSettings(defaults: defaults, isPad: true)

        XCTAssertEqual(phone.readerFontSize, 15)
        XCTAssertEqual(phone.listTitleSize, 15)
        XCTAssertEqual(phone.listBodySize, 12.5)
        XCTAssertEqual(phone.readerFontSizeRange, 13.0...21.0)

        XCTAssertEqual(pad.readerFontSize, 17)
        XCTAssertEqual(pad.listTitleSize, 16)
        XCTAssertEqual(pad.listBodySize, 13.5)
        XCTAssertEqual(pad.padReadingWidth, .standard)
        XCTAssertEqual(pad.readerFontSizeRange, 14.0...24.0)
    }

    func testPadTypographyKeysAreIsolatedFromPhoneKeys() {
        let (defaults, suite) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        let phone = AppSettings(defaults: defaults, isPad: false)
        let pad = AppSettings(defaults: defaults, isPad: true)

        pad.readerFontSize = 20
        pad.readerFont = .kai
        pad.listTitleSize = 18
        pad.listBodySize = 15
        pad.padReadingWidth = .wide

        XCTAssertEqual(defaults.double(forKey: "pad.readerFontSize"), 20)
        XCTAssertEqual(defaults.string(forKey: "pad.readerFont"), FontManager.Family.kai.rawValue)
        XCTAssertEqual(defaults.string(forKey: "pad.readingWidth"), PadReadingWidth.wide.rawValue)
        XCTAssertEqual(defaults.object(forKey: "readerFontSize") as? Double, nil)

        phone.readerFontSize = 14
        XCTAssertEqual(defaults.double(forKey: "readerFontSize"), 14)

        let reloadedPad = AppSettings(defaults: defaults, isPad: true)
        let reloadedPhone = AppSettings(defaults: defaults, isPad: false)
        XCTAssertEqual(reloadedPad.readerFontSize, 20)
        XCTAssertEqual(reloadedPad.readerFont, .kai)
        XCTAssertEqual(reloadedPad.padReadingWidth, .wide)
        XCTAssertEqual(reloadedPhone.readerFontSize, 14)
        XCTAssertEqual(reloadedPhone.readerFont, .song)
    }

    func testSharedPreferencesStayUnifiedAcrossProfiles() {
        let (defaults, suite) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        let pad = AppSettings(defaults: defaults, isPad: true)
        pad.appearance = .dark
        pad.readerLightTheme = .sepia
        pad.filter.minVotes = 50

        let phone = AppSettings(defaults: defaults, isPad: false)
        XCTAssertEqual(phone.appearance, .dark)
        XCTAssertEqual(phone.readerLightTheme, .sepia)
        XCTAssertEqual(phone.filter.minVotes, 50)
    }
}
