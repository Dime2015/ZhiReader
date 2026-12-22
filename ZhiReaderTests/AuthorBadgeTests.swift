import XCTest
@testable import ZhiReader

final class AuthorBadgeTests: XCTestCase {
    private func json(_ s: String) throws -> JSONValue { try JSONValue(data: Data(s.utf8)) }

    func testBadgeV2TitleIconsAndVip() throws {
        let author = ZhihuMapper.author(try json("""
        {"id":"1","url_token":"neko","name":"Neko Fox","headline":"h",
         "badge_v2":{"title":"电脑硬件等 2 个话题下的优秀答主","icon":"//pic.zhimg.com/a.png","night_icon":"http://pic.zhimg.com/b.png",
                     "merged_badges":[{"type":"best","title":"优秀答主","description":"电脑硬件"}]},
         "vip_info":{"is_vip":true,"vip_icon":{"url":"https://pic.zhimg.com/v.png","night_mode_url":"https://pic.zhimg.com/vn.png"}}}
        """))!
        XCTAssertEqual(author.badgeTitle, "电脑硬件等 2 个话题下的优秀答主")
        XCTAssertEqual(author.badgeIconURL?.absoluteString, "https://pic.zhimg.com/a.png")
        XCTAssertEqual(author.badgeNightIconURL?.absoluteString, "https://pic.zhimg.com/b.png")
        XCTAssertEqual(author.vipIconURL?.absoluteString, "https://pic.zhimg.com/v.png")
        XCTAssertEqual(author.vipNightIconURL?.absoluteString, "https://pic.zhimg.com/vn.png")
    }

    func testFallsBackToBadgeDescriptionAndSkipsNonVip() throws {
        let author = ZhihuMapper.author(try json("""
        {"id":"2","url_token":"x","name":"甲","badge_v2":{"title":"","detail_badges":[{"title":"认证","description":"已认证的个人","icon":"https://pic.zhimg.com/c.png"}]},
         "vip_info":{"is_vip":false,"vip_icon":{"url":"https://pic.zhimg.com/v.png"}}}
        """))!
        XCTAssertEqual(author.badgeTitle, "已认证的个人")
        XCTAssertEqual(author.badgeIconURL?.absoluteString, "https://pic.zhimg.com/c.png")
        XCTAssertNil(author.vipIconURL)
    }

    func testPlainAuthorHasNoBadge() throws {
        let author = ZhihuMapper.author(try json(#"{"id":"3","url_token":"y","name":"乙"}"#))!
        XCTAssertNil(author.badgeTitle)
        XCTAssertNil(author.badgeIconURL)
    }
}
