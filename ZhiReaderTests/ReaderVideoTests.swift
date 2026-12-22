import XCTest
@testable import ZhiReader

final class ReaderVideoTests: XCTestCase {
    func testVideoBoxBecomesVideoBlock() {
        let html = #"<p>前文</p><a class="video-box" href="https://link.zhihu.com/?target=https%3A//www.zhihu.com/video/2095203879550034241" target="_blank" data-video-id="" data-video-playable="true" data-name="银行人手里的训狗器" data-poster="https://pic1.zhimg.com/v2-p.jpg" data-lens-id="2095203879550034241"><img class="thumbnail" src="https://pic1.zhimg.com/v2-p.jpg"><span class="content"><span class="title">银行人手里的训狗器</span></span></a><p>后文</p>"#
        let blocks = ReaderHTMLParser.parse(html)
        guard let video = blocks.first(where: { if case .video = $0 { true } else { false } }),
              case .video(let id, let title, let poster) = video else { return XCTFail("no video block: \(blocks)") }
        XCTAssertEqual(id, "2095203879550034241")
        XCTAssertEqual(title, "银行人手里的训狗器")
        XCTAssertEqual(poster?.absoluteString, "https://pic1.zhimg.com/v2-p.jpg")
    }

    func testVideoIDFromHrefWhenNoLensID() {
        XCTAssertEqual(ReaderHTMLParser.videoID(["href": "https://link.zhihu.com/?target=https%3A//www.zhihu.com/video/123456"]), "123456")
        XCTAssertNil(ReaderHTMLParser.videoID(["href": "https://www.zhihu.com/question/1"]))
    }

    func testBestPlayURLPicksHighestBitrate() throws {
        let json = try JSONValue(data: Data(#"{"video_play":{"playlist":{"mp4":[{"bitrate":500,"url":["https://v/low.mp4"]},{"bitrate":1500,"url":["https://v/high.mp4"]}]}}}"#.utf8))
        XCTAssertEqual(LiveZhihuService.bestPlayURL(json)?.absoluteString, "https://v/high.mp4")
        let lens = try JSONValue(data: Data(#"{"playlist":{"HD":{"play_url":"https://v/hd.mp4"}}}"#.utf8))
        XCTAssertEqual(LiveZhihuService.bestPlayURL(lens)?.absoluteString, "https://v/hd.mp4")
    }
}
