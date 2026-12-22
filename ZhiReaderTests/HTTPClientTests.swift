import XCTest
@testable import ZhiReader

final class HTTPClientTests: XCTestCase {
    func testZhihuHostAllowList() {
        XCTAssertTrue(ZhihuHTTPClient.isZhihuHost("zhihu.com"))
        XCTAssertTrue(ZhihuHTTPClient.isZhihuHost("www.zhihu.com"))
        XCTAssertTrue(ZhihuHTTPClient.isZhihuHost("API.Zhihu.com"))
        XCTAssertFalse(ZhihuHTTPClient.isZhihuHost("evilzhihu.com"))
        XCTAssertFalse(ZhihuHTTPClient.isZhihuHost("zhihu.com.evil.net"))
        XCTAssertFalse(ZhihuHTTPClient.isZhihuHost("pic1.zhimg.com"))
        XCTAssertFalse(ZhihuHTTPClient.isZhihuHost(""))
        XCTAssertFalse(ZhihuHTTPClient.isZhihuHost(nil))
    }

    private func credentialedRequest(_ url: String) -> URLRequest {
        var request = URLRequest(url: URL(string: url)!)
        request.setValue("z_c0=secret; d_c0=device", forHTTPHeaderField: "Cookie")
        request.setValue("xsrf", forHTTPHeaderField: "x-xsrftoken")
        request.setValue("sig", forHTTPHeaderField: "x-zse-96")
        request.setValue("Bearer t", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        return request
    }

    func testRedirectWithinZhihuKeepsCredentials() {
        let result = ZhihuHTTPClient.sanitizedRedirect(credentialedRequest("https://api.zhihu.com/next"))
        XCTAssertEqual(result.value(forHTTPHeaderField: "Cookie"), "z_c0=secret; d_c0=device")
        XCTAssertEqual(result.value(forHTTPHeaderField: "x-xsrftoken"), "xsrf")
    }

    func testRedirectOffZhihuStripsCredentials() {
        for url in ["https://pic1.zhimg.com/a.jpg", "https://example.com/", "http://www.zhihu.com/insecure"] {
            let result = ZhihuHTTPClient.sanitizedRedirect(credentialedRequest(url))
            XCTAssertNil(result.value(forHTTPHeaderField: "Cookie"), url)
            XCTAssertNil(result.value(forHTTPHeaderField: "x-xsrftoken"), url)
            XCTAssertNil(result.value(forHTTPHeaderField: "x-zse-96"), url)
            XCTAssertNil(result.value(forHTTPHeaderField: "Authorization"), url)
            XCTAssertEqual(result.value(forHTTPHeaderField: "Accept"), "application/json", url)
        }
    }

    func testRiskControlPageNeedsZhihuHostAndMarker() {
        let captcha = Data("<html><body>请完成验证 captcha</body></html>".utf8)
        let portal = Data("<html><body>Please log in to the Wi-Fi</body></html>".utf8)
        let zhihu = URL(string: "https://www.zhihu.com/api/v4/me")!
        XCTAssertTrue(ZhihuHTTPClient.isRiskControlPage(captcha, url: zhihu))
        XCTAssertTrue(ZhihuHTTPClient.isRiskControlPage(portal, url: URL(string: "https://www.zhihu.com/account/unhuman?type=unhuman")!))
        XCTAssertFalse(ZhihuHTTPClient.isRiskControlPage(portal, url: zhihu))
        XCTAssertFalse(ZhihuHTTPClient.isRiskControlPage(captcha, url: URL(string: "http://captive.example.net/login")!))
    }

    func testErrorPayloadOnSuccessStatus() throws {
        let failure = try JSONValue(data: Data(#"{"error":{"message":"内容不存在","code":4041}}"#.utf8))
        guard case .http(200, let message)? = ZhihuHTTPClient.errorPayload(in: failure, statusCode: 200) else {
            return XCTFail("expected an http error")
        }
        XCTAssertEqual(message, "内容不存在")

        let ticket = try JSONValue(data: Data(#"{"error":{"code":100,"message":"ERR_TICKET_NOT_EXIST"}}"#.utf8))
        guard case .notLoggedIn? = ZhihuHTTPClient.errorPayload(in: ticket, statusCode: 200) else {
            return XCTFail("expected notLoggedIn")
        }
    }

    func testErrorPayloadIgnoresNormalBodies() throws {
        let withData = try JSONValue(data: Data(#"{"data":[],"error":{"message":"x"}}"#.utf8))
        XCTAssertNil(ZhihuHTTPClient.errorPayload(in: withData, statusCode: 200))
        let stringError = try JSONValue(data: Data(#"{"error":"none"}"#.utf8))
        XCTAssertNil(ZhihuHTTPClient.errorPayload(in: stringError, statusCode: 200))
        let emptyError = try JSONValue(data: Data(#"{"error":{}}"#.utf8))
        XCTAssertNil(ZhihuHTTPClient.errorPayload(in: emptyError, statusCode: 200))
        let list = try JSONValue(data: Data(#"[1,2]"#.utf8))
        XCTAssertNil(ZhihuHTTPClient.errorPayload(in: list, statusCode: 200))
        XCTAssertNil(ZhihuHTTPClient.errorPayload(in: JSONValue(nil), statusCode: 204))
    }

    func testSessionMergingSkipsNoOps() {
        XCTAssertNil(ZhihuSession.merging([:], into: ["a": "1"]))
        XCTAssertNil(ZhihuSession.merging(["a": "1"], into: ["a": "1", "b": "2"]))
        XCTAssertEqual(ZhihuSession.merging(["a": "3"], into: ["a": "1", "b": "2"]), ["a": "3", "b": "2"])
        XCTAssertEqual(ZhihuSession.merging(["c": "4"], into: [:]), ["c": "4"])
    }
}
