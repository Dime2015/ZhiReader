import XCTest
@testable import ZhiReader

final class NormalizedImageURLTests: XCTestCase {
    func testEmptyStringDoesNotCrash() {
        XCTAssertEqual(LiveZhihuService.normalizedImageURL(""), "")
        XCTAssertEqual(LiveZhihuService.normalizedImageURL("   "), "")
    }

    func testAddsSchemeAndExtension() {
        XCTAssertEqual(LiveZhihuService.normalizedImageURL("//picx.zhimg.com/v2-abc?x=1"), "https://picx.zhimg.com/v2-abc.jpg?x=1")
        XCTAssertEqual(LiveZhihuService.normalizedImageURL("https://picx.zhimg.com/v2-abc.png"), "https://picx.zhimg.com/v2-abc.png")
    }
}
