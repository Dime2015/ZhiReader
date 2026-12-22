import XCTest
@testable import ZhiReader

final class FeatureCountAndProgressTests: XCTestCase {
    func testCountFormatBoundaries() {
        XCTAssertEqual(CountFormat.string(0), "0")
        XCTAssertEqual(CountFormat.string(999), "999")
        XCTAssertEqual(CountFormat.string(3402), "3,402")
        XCTAssertEqual(CountFormat.string(9999), "9,999")
        XCTAssertEqual(CountFormat.string(10_000), "1 万")
        XCTAssertEqual(CountFormat.string(10_500), "1.1 万")
        XCTAssertEqual(CountFormat.string(12_345), "1.2 万")
        XCTAssertEqual(CountFormat.string(99_999_999), "1 亿")
        XCTAssertEqual(CountFormat.string(100_000_000), "1 亿")
        XCTAssertEqual(CountFormat.string(230_000_000), "2.3 亿")
        XCTAssertEqual(CountFormat.string(-3402), "-3,402")
    }

    func testHistoryItemAndMeFormatUseCountFormat() {
        XCTAssertEqual(HistoryItem.grouped(10_500), "1.1 万")
        XCTAssertEqual(MeFormat.count(10_500), "1.1 万")
        XCTAssertEqual(MeFormat.count(nil), "–")
    }

    func testHistoryProgressFinished() {
        // Long piece: only the percentage counts.
        XCTAssertFalse(HistoryProgress.isFinished(progress: 0.9, blockCount: 100, firstVisibleIndex: 89))
        XCTAssertTrue(HistoryProgress.isFinished(progress: 0.95, blockCount: 100, firstVisibleIndex: 94))
        // Short piece: the last 6 blocks on screen is enough.
        XCTAssertTrue(HistoryProgress.isFinished(progress: 0.5, blockCount: 12, firstVisibleIndex: 6))
        XCTAssertFalse(HistoryProgress.isFinished(progress: 0.4, blockCount: 12, firstVisibleIndex: 5))
        // 13 blocks is no longer "short".
        XCTAssertFalse(HistoryProgress.isFinished(progress: 0.54, blockCount: 13, firstVisibleIndex: 6))
        XCTAssertFalse(HistoryProgress.isFinished(progress: 0.1, blockCount: nil, firstVisibleIndex: nil))
    }

    func testHistoryProgressFraction() {
        XCTAssertEqual(HistoryProgress.fraction(firstVisibleIndex: 6, blockCount: 12), 1)
        XCTAssertEqual(HistoryProgress.fraction(firstVisibleIndex: 49, blockCount: 100), 0.5, accuracy: 0.0001)
        XCTAssertEqual(HistoryProgress.fraction(firstVisibleIndex: 99, blockCount: 100), 1)
        XCTAssertEqual(HistoryProgress.fraction(firstVisibleIndex: 0, blockCount: 0), 0)
    }
}
