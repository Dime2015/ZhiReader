import XCTest
@testable import ZhiReader

final class ZseSignerTests: XCTestCase {
    func testMD5Vectors() {
        XCTAssertEqual(ZseSigner.md5Hex(""), "d41d8cd98f00b204e9800998ecf8427e")
        XCTAssertEqual(ZseSigner.md5Hex("abc"), "900150983cd24fb0d6963f7d28e17f72")
        XCTAssertEqual(ZseSigner.md5Hex("hello"), "5d41402abc4b2a76b9719d911017c592")
    }

    func testEncryptVectors() {
        XCTAssertEqual(ZseV4.encrypt("hello"), "+6xPvLM9SJjT+GToL9YAivj/")
        XCTAssertEqual(
            ZseV4.encrypt("d41d8cd98f00b204e9800998ecf8427e"),
            "g42bkn3/XHQ70vNVLNM=AirV7v6/A1=QXxJ9aplTqsIGsolqWgBgQhtit3mOGykS"
        )
    }

    func testGetMe() {
        let url = URL(string: "https://www.zhihu.com/api/v4/me")!
        XCTAssertEqual(ZseSigner.signSource(url: url, dc0: "token", body: nil), "101_3_3.0+/api/v4/me+token")
        XCTAssertEqual(ZseSigner.md5Hex("101_3_3.0+/api/v4/me+token"), "b90563c5bd3db201c9d7e663569b1164")
        XCTAssertEqual(ZseSigner.zse96(url: url, dc0: "token", body: nil),
                       "2.0_F8/7KowGzlmasG8ngOUM2K20KwpAQSQdcAoxx=MvGUflQ2xQw1K9=XrkuH2ohSk2")
    }

    func testPostWithBody() {
        let url = URL(string: "https://www.zhihu.com/api/v4/me")!
        XCTAssertEqual(ZseSigner.zse96(url: url, dc0: "token", body: #"{"hello":"world"}"#),
                       "2.0_0grUSe+gqzIeODknIL9XmOXkz/UvcvSq+9GKW54Z=2YLlz5YZsgI7Sjr734z+1oU")
    }

    func testQueryIsPartOfSignature() {
        let url = URL(string: "https://www.zhihu.com/api/v4/members/token/answers?sort_by=voteups&include=data%5B*%5D.excerpt")!
        XCTAssertEqual(ZseSigner.pathname(of: url), "/api/v4/members/token/answers?sort_by=voteups&include=data%5B*%5D.excerpt")
        XCTAssertEqual(ZseSigner.zse96(url: url, dc0: "dc0-value", body: nil),
                       "2.0_5XJ=GnoTJuLd5syIGwenC3XuKk1SAinDcUmL0VSHMUus73VxjHfmZNQ2ZfNKsytr")
    }

    func testVoteVectorWithQuotedDc0() {
        let url = URL(string: "https://www.zhihu.com/api/v4/answers/1936787046304842491/voters")!
        XCTAssertEqual(ZseSigner.zse96(url: url, dc0: "\"AAAAexampleDc0=|1700000000\"", body: #"{"type":"up"}"#),
                       "2.0_8qHxRNXWccZSvKdWIpFhTKO42FjF4eRup672HYcfIHwZhGzWCRWA7Ad6WeTC=paC")
    }

    func testApplySetsHeadersOnlyWithDc0() {
        var request = URLRequest(url: URL(string: "https://www.zhihu.com/api/v4/me")!)
        ZseSigner.apply(to: &request, dc0: nil, body: nil)
        XCTAssertNil(request.value(forHTTPHeaderField: "x-zse-96"))
        ZseSigner.apply(to: &request, dc0: "token", body: nil)
        XCTAssertEqual(request.value(forHTTPHeaderField: "x-zse-93"), "101_3_3.0")
        XCTAssertEqual(request.value(forHTTPHeaderField: "x-requested-with"), "fetch")
        XCTAssertTrue(request.value(forHTTPHeaderField: "x-zse-96")?.hasPrefix("2.0_") == true)
    }

    func testURLBuilderEncodesLikeTheSigner() {
        let url = ZhihuURL.make("https://api.zhihu.com/topstory/recommend", query: [("include", "data[*].content,excerpt")])
        XCTAssertEqual(url.absoluteString, "https://api.zhihu.com/topstory/recommend?include=data%5B*%5D.content%2Cexcerpt")
        XCTAssertEqual(ZhihuURL.settingInclude(url, "a,b").absoluteString, "https://api.zhihu.com/topstory/recommend?include=a%2Cb")
    }
}
