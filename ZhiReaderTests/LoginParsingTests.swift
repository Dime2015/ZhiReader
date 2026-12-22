import XCTest
@testable import ZhiReader

final class LoginParsingTests: XCTestCase {
    func testParsesCookieHeader() {
        let cookies = LoginCookieParser.parse("Cookie: z_c0=abc; d_c0=\"dev|1\";\n_xsrf=x")
        XCTAssertEqual(cookies, ["z_c0": "abc", "d_c0": "\"dev|1\"", "_xsrf": "x"])
    }

    func testDropsSetCookieAttributes() {
        let cookies = LoginCookieParser.parse("z_c0=abc; Path=/; Domain=.zhihu.com; Expires=Wed, 21 Oct 2026 07:28:00 GMT; Max-Age=3600; Secure; HttpOnly; SameSite=Lax")
        XCTAssertEqual(cookies, ["z_c0": "abc"])
    }

    func testKeepsValueWithEqualsSign() {
        XCTAssertEqual(LoginCookieParser.parse("z_c0=2|1:0|10:abc==")["z_c0"], "2|1:0|10:abc==")
    }

    func testEmptyValuesIgnored() {
        XCTAssertNil(LoginCookieParser.parse("z_c0=; d_c0=x")["z_c0"])
    }

    func testValidationMessage() {
        XCTAssertEqual(LoginCookieParser.validationMessage(for: ZhihuError.notLoggedIn), "Cookie 无效或已过期，请重新复制后再试。")
        XCTAssertTrue(LoginCookieParser.validationMessage(for: ZhihuError.http(500, "服务器错误")).contains("服务器错误"))
    }

    private func cookie(_ name: String, _ value: String, domain: String, path: String = "/") -> HTTPCookie {
        HTTPCookie(properties: [.name: name, .value: value, .domain: domain, .path: path])!
    }

    func testFlattenPrefersRootZhihuDomainAndPath() {
        let cookies = [
            cookie("_xsrf", "page", domain: "www.zhihu.com", path: "/signin"),
            cookie("_xsrf", "root", domain: ".zhihu.com"),
            cookie("_xsrf", "host", domain: "www.zhihu.com"),
            cookie("d_c0", "dev", domain: "www.zhihu.com", path: "/api"),
            cookie("z_c0", "token", domain: ".zhihu.com"),
            cookie("other", "x", domain: ".example.com"),
        ]
        XCTAssertEqual(LoginWebModel.flattenZhihuCookies(cookies), ["_xsrf": "root", "d_c0": "dev", "z_c0": "token"])
        XCTAssertEqual(LoginWebModel.flattenZhihuCookies(Array(cookies.reversed())), ["_xsrf": "root", "d_c0": "dev", "z_c0": "token"])
    }
}
