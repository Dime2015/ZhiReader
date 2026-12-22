import XCTest
@testable import ZhiReader

final class NotificationReadBaselineTests: XCTestCase {
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        defaults = UserDefaults(suiteName: "NotificationReadBaselineTests")
        defaults.removePersistentDomain(forName: "NotificationReadBaselineTests")
    }

    func testStuckCounterIsHiddenAfterMarkingRead() {
        XCTAssertEqual(NotificationReadBaseline.apply([.follow: 99, .like: 3], defaults: defaults)[.follow], 99)
        NotificationReadBaseline.markRead([.follow], defaults: defaults)
        let shown = NotificationReadBaseline.apply([.follow: 99, .like: 3], defaults: defaults)
        XCTAssertEqual(shown[.follow], 0)
        XCTAssertEqual(shown[.like], 3)
    }

    func testNewItemsOnTopOfBaselineStillShow() {
        _ = NotificationReadBaseline.apply([.follow: 40], defaults: defaults)
        NotificationReadBaseline.markRead([.follow], defaults: defaults)
        XCTAssertEqual(NotificationReadBaseline.apply([.follow: 42], defaults: defaults)[.follow], 2)
    }

    func testBaselineDropsWhenServerActuallyClears() {
        _ = NotificationReadBaseline.apply([.comment: 5], defaults: defaults)
        NotificationReadBaseline.markRead([.comment], defaults: defaults)
        XCTAssertEqual(NotificationReadBaseline.apply([.comment: 0], defaults: defaults)[.comment], 0)
        XCTAssertEqual(NotificationReadBaseline.apply([.comment: 1], defaults: defaults)[.comment], 1)
    }

    func testServerDecreaseAfterReadAllLowersBaselineInsteadOfShowingFullCount() {
        _ = NotificationReadBaseline.apply([.follow: 150], defaults: defaults)
        NotificationReadBaseline.markRead([.follow], defaults: defaults)
        XCTAssertEqual(NotificationReadBaseline.apply([.follow: 150], defaults: defaults)[.follow], 0)
        XCTAssertEqual(NotificationReadBaseline.apply([.follow: 151], defaults: defaults)[.follow], 1)
        NotificationReadBaseline.markRead([.follow], defaults: defaults)
        // readall cleared the one real item; the stuck 150 must not come back.
        XCTAssertEqual(NotificationReadBaseline.apply([.follow: 150], defaults: defaults)[.follow], 0)
        XCTAssertEqual(NotificationReadBaseline.apply([.follow: 152], defaults: defaults)[.follow], 2)
    }
}
