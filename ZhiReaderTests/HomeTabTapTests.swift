import XCTest
@testable import ZhiReader

final class HomeTabTapTests: XCTestCase {
    func testSingleTapScrollsThenRefreshes() {
        let tap = HomeListCommand(id: 1, action: .tabTap(double: false))
        XCTAssertTrue(tap.resolve(atTop: false) == (true, false))
        XCTAssertTrue(tap.resolve(atTop: true) == (false, true))
    }

    func testDoubleTapDoesBoth() {
        let tap = HomeListCommand(id: 1, action: .tabTap(double: true))
        XCTAssertTrue(tap.resolve(atTop: false) == (true, true))
        XCTAssertTrue(HomeListCommand(id: 1, action: .top).resolve(atTop: false) == (true, false))
    }

    func testDoubleTapWindowAndVisibility() {
        let signal = HomeTabSignal()
        let t0 = Date()
        signal.reselect(now: t0)
        XCTAssertEqual(signal.tap.id, 0, "ignored while a pushed page covers the feed")
        signal.feedVisible = true
        signal.reselect(now: t0)
        XCTAssertEqual(signal.tap.action, .tabTap(double: false))
        signal.reselect(now: t0.addingTimeInterval(0.3))
        XCTAssertEqual(signal.tap.action, .tabTap(double: true))
        signal.reselect(now: t0.addingTimeInterval(0.5))
        XCTAssertEqual(signal.tap.action, .tabTap(double: false), "a third quick tap starts over")
        signal.reselect(now: t0.addingTimeInterval(2))
        XCTAssertEqual(signal.tap.action, .tabTap(double: false))
    }
}
