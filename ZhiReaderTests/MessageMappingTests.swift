import XCTest
@testable import ZhiReader

final class MessageMappingTests: XCTestCase {
    private func json(_ s: String) -> JSONValue { JSONValue(jsonString: s) }

    /// Redacted real item from the reference client's sample folder (an official inbox message).
    private let realItem = #"""
{"id":"message_2072245226962433179","unique_id":"message_thread_7812224000","type":"aggregate_notification","noti_type":"message","noti_subtype":"message","card_type":"noti_invite_card","line_type":"","action_name":"MESSAGE","setting_name":"","head":{"author":{"badge":[],"badge_v2":{"title":"","merged_badges":[],"detail_badges":[],"icon":"","night_icon":""},"widget":{"url":"","night_mode_url":""},"url_token":"redacted-person-token-001","id":"redacted-person-001","headline":"脱敏简介","name":"脱敏用户001","avatar_url":"https://pic.example/redacted-avatar-001.jpg","is_following":false},"avatar_urls":["https://picx.zhimg.com/v2-a3216f46cc5cfead1f50fb548f252ba8_720w.jpg?source=7bf9d13e"],"target_link":"https://www.zhihu.com/inbox/-10040?title=%E7%9F%A5%E4%B9%8E%E5%9C%88%E5%AD%90%E5%8A%A9%E6%89%8B&source_type=message_list","avatar_url":"https://picx.zhimg.com/v2-a3216f46cc5cfead1f50fb548f252ba8_720w.jpg?source=7bf9d13e"},"content":{"title":"脱敏用户001","sub_title":"","text":"「推优创意 」邀请你加入「SolidWorks论坛」圈子，点击链接一起参与讨论吧：进入圈子 。","sub_text":"","abstract_text":"","is_deleted":false,"is_sub_deleted":false,"target_link":"https://www.zhihu.com/inbox/-10040?title=%E7%9F%A5%E4%B9%8E%E5%9C%88%E5%AD%90%E5%8A%A9%E6%89%8B&source_type=message_list","sub_target_link":"","sub_icon":"","has_video":false},"target_source":{"top_text":"","sub_text":"","text":"「推优创意 」邀请你加入「SolidWorks论坛」圈子，点击链接一起参与讨论吧：进入圈子 。","full_text":"","target_link":"https://www.zhihu.com/inbox/-10040?title=%E7%9F%A5%E4%B9%8E%E5%9C%88%E5%AD%90%E5%8A%A9%E6%89%8B&source_type=message_list","is_deleted":false,"has_video":false,"extra":null,"object_id":"","sub_text_is_link":false},"extra_action":{"data":{"id":2072245226962433179,"is_sender":false}},"push_info":{"title":"","body":"","target_link":""},"sub_notification":{"data":[],"content":{"type":"","title":"","avatar_urls":null,"target_link":"","total_count":0}},"detail_title":"","is_read":true,"is_top":false,"unread_count":0,"weaken_unread":false,"action_info":{"has_extra_actions":true,"is_top":false,"can_top":true,"can_delete":true,"mute_status":false,"can_mute":true,"is_silent":false,"can_silent":true,"can_jump_profile":true,"can_black":true,"can_report":true,"is_black":false,"version":1},"is_parent_card":true,"card_group":"","extra":{"button_type":0,"button_text":"","button_target_link":"","campaign_id":"","is_show_follow_button":false,"follow_button_type":0},"co_creation":null,"plugin_data":"","business_transmit_data":null,"version":"","created":1786841762,"created_str":"1786841762","attach_info":"YoIBCJvp4ITggYbhHBABIAooCDIHTUVTU0FHRTgAShcIARITMjA3MjI0NTIyNjk2MjQzMzE3OUoXCAISEzIwNzIyNDUyMjY5NjI0MzMxNzlKFwgDEhMyMDcyMjQ1MjI2OTYyNDMzMTc5ShQIBBIQbm90aV9pbnZpdGVfY2FyZEoECAUSAA==","business_info":""}
"""#

    // MARK: Real sample

    func testRealSampleBecomesOfficialConversation() throws {
        let center = MessageMapper.messageCenter(json("{\"data\": [\(realItem)]}"))
        let conversation = try XCTUnwrap(center.conversations.first)
        XCTAssertEqual(center.conversations.count, 1)
        XCTAssertEqual(conversation.id, "message_thread_7812224000")
        XCTAssertEqual(conversation.peerID, "-10040")
        XCTAssertEqual(conversation.kind, .official)
        XCTAssertEqual(conversation.peer.name, "脱敏用户001")
        XCTAssertEqual(conversation.peer.urlToken, "redacted-person-token-001")
        XCTAssertEqual(conversation.lastMessage, "「推优创意 」邀请你加入「SolidWorks论坛」圈子，点击链接一起参与讨论吧：进入圈子 。")
        XCTAssertEqual(conversation.unreadCount, 0)
        XCTAssertEqual(conversation.date, Date(timeIntervalSince1970: 1786841762))
        XCTAssertEqual(conversation.peer.avatarURL?.host, "picx.zhimg.com")
        XCTAssertEqual(conversation.link?.path, "/inbox/-10040")
    }

    func testInboxLinkParsing() {
        let parsed = MessageMapper.inbox(fromLink: "https://www.zhihu.com/inbox/-10040?title=%E7%9F%A5%E4%B9%8E%E5%9C%88%E5%AD%90%E5%8A%A9%E6%89%8B&source_type=message_list")
        XCTAssertEqual(parsed?.id, "-10040")
        XCTAssertEqual(parsed?.title, "知乎圈子助手")
        XCTAssertNil(MessageMapper.inbox(fromLink: "https://www.zhihu.com/people/abc"))
    }

    // MARK: Message center

    func testUnreadCountsFromHeadAndColumnHead() {
        let center = MessageMapper.messageCenter(json(#"""
        {"head": [{"detail_title": "评论转发@", "unread_count": 3}, {"detail_title": "赞同喜欢", "unread_count": 12},
                  {"detail_title": "收藏了我", "unread_count": 0}, {"detail_title": "关注订阅", "unread_count": 1}],
         "column_head": [{"id": "invite", "title": "邀请回答", "unread_count": 2, "target_link": "https://www.zhihu.com/compose_answer_tab"}],
         "data": [{"type": "empty", "empty_info": {"text": "暂无"}}], "paging": {"is_end": true}}
        """#))
        XCTAssertEqual(center.unread[.comment], 3)
        XCTAssertEqual(center.unread[.like], 12)
        XCTAssertEqual(center.unread[.favorite], 0)
        XCTAssertEqual(center.unread[.follow], 1)
        XCTAssertEqual(center.unread[.invite], 2)
        XCTAssertTrue(center.conversations.isEmpty)
    }

    func testCategoryEntryCardsAreNotConversations() {
        let center = MessageMapper.messageCenter(json(#"""
        {"data": [{"unique_id": "e1", "type": "entry", "card_type": "noti_entry", "unread_count": 4,
                   "content": {"target_link": "https://api.zhihu.com/notifications/v3/timeline/entry/like"}}]}
        """#))
        XCTAssertTrue(center.conversations.isEmpty)
        XCTAssertEqual(center.unread[.like], 4)
    }

    // MARK: Classification

    private func item(name: String, text: String = "你好", cardType: String = "noti_message", link: String? = nil,
                      extra: String = "", authorExtra: String = "", authorID: String? = "u1") -> JSONValue {
        let linkField = link.map { "\"target_link\": \"\($0)\"," } ?? ""
        let idField = authorID.map { "\"id\": \"\($0)\"," } ?? ""
        return json("""
        {"unique_id": "x-\(name)", "type": "aggregate_notification", "card_type": "\(cardType)", "is_read": false, "unread_count": 2, "created": 1786841762,
         "head": {\(linkField) "author": {\(idField) "name": "\(name)" \(authorID == nil ? "" : ", \"url_token\": \"tok\"") \(authorExtra)}},
         "content": {"title": "\(name)", "text": "\(text)", \(linkField) "sub_title": ""},
         "extra": {"campaign_id": "\(extra)"}}
        """)
    }

    func testPlainPersonIsUser() throws {
        let c = try XCTUnwrap(MessageMapper.conversation(item(name: "临川", text: "找到了，书名我放在评论区了。", link: "https://www.zhihu.com/inbox/9a8b7c6d5e4f3a2b1c0d9e8f7a6b5c4d?title=%E4%B8%B4%E5%B7%9D")))
        XCTAssertEqual(c.kind, .user)
        XCTAssertEqual(c.peerID, "9a8b7c6d5e4f3a2b1c0d9e8f7a6b5c4d")
        XCTAssertEqual(c.unreadCount, 2)
    }

    func testNegativeInboxIsOfficial() throws {
        let c = try XCTUnwrap(MessageMapper.conversation(item(name: "某机构", link: "https://www.zhihu.com/inbox/-10001?title=x")))
        XCTAssertEqual(c.kind, .official)
    }

    func testKnownOfficialNameWithoutInboxIsOfficial() throws {
        let c = try XCTUnwrap(MessageMapper.conversation(item(name: "知乎小管家", text: "你的回答已被收录进精华", link: "https://www.zhihu.com/inbox/12345")))
        XCTAssertEqual(c.kind, .official)
    }

    func testOrganisationAuthorIsOfficial() throws {
        let c = try XCTUnwrap(MessageMapper.conversation(item(name: "某某品牌", link: "https://www.zhihu.com/inbox/777", authorExtra: ", \"message_user_type\": \"organization\"")))
        XCTAssertEqual(c.kind, .official)
    }

    func testSystemNoticeByNameAndByType() throws {
        let byName = try XCTUnwrap(MessageMapper.conversation(item(name: "系统通知", text: "你的账号在新设备上登录", link: "https://www.zhihu.com/inbox/-10010")))
        XCTAssertEqual(byName.kind, .system)
        let byType = try XCTUnwrap(MessageMapper.conversation(item(name: "安全提醒", cardType: "noti_system_card", link: "https://www.zhihu.com/inbox/-10011")))
        XCTAssertEqual(byType.kind, .system)
        // No thread and no sender at all: a bare notice.
        let bare = try XCTUnwrap(MessageMapper.conversation(item(name: "公告", authorID: nil)))
        XCTAssertEqual(bare.kind, .system)
    }

    func testMarketingByCampaignTypeAndKeyword() throws {
        let campaign = try XCTUnwrap(MessageMapper.conversation(item(name: "知乎盐选", link: "https://www.zhihu.com/inbox/-10050", extra: "c-123")))
        XCTAssertEqual(campaign.kind, .marketing)
        let typed = try XCTUnwrap(MessageMapper.conversation(item(name: "某活动", cardType: "noti_activity_card", link: "https://www.zhihu.com/inbox/-10051")))
        XCTAssertEqual(typed.kind, .marketing)
        let keyword = try XCTUnwrap(MessageMapper.conversation(item(name: "知乎读书", text: "限时福利，立即领取会员红包", link: "https://www.zhihu.com/inbox/-10052")))
        XCTAssertEqual(keyword.kind, .marketing)
        // A core service account is never demoted to marketing by wording alone.
        let service = try XCTUnwrap(MessageMapper.conversation(item(name: "知乎圈子助手", text: "邀请你参加活动", link: "https://www.zhihu.com/inbox/-10040")))
        XCTAssertEqual(service.kind, .official)
        // People are never marketing, whatever they write.
        let friend = try XCTUnwrap(MessageMapper.conversation(item(name: "阿简", text: "周末有活动，要不要一起去", link: "https://www.zhihu.com/inbox/42")))
        XCTAssertEqual(friend.kind, .user)
    }

    // MARK: Timeline events

    func testAggregatedLikeEvent() throws {
        let event = try XCTUnwrap(MessageMapper.event(json(#"""
        {"unique_id": "like-1", "type": "aggregate_notification", "is_read": false, "unread_count": 1, "created": 1786841762,
         "head": {"author": {"id": "a1", "name": "纸上谈兵", "url_token": "zsh", "avatar_url": "https://pic.example/a_s.jpg"},
                  "avatar_urls": ["https://pic.example/a.jpg", "https://pic.example/b.jpg", "https://pic.example/c.jpg"]},
         "content": {"title": "纸上谈兵、Moss 等 12 人", "sub_title": "赞同了你的回答", "text": "", "target_link": "https://www.zhihu.com/question/421464371/answer/1955932881370223981"},
         "target_source": {"text": "为什么有的书越读越快？", "target_link": "https://www.zhihu.com/question/421464371/answer/1955932881370223981"}}
        """#), category: .like))
        XCTAssertEqual(event.id, "like-1")
        XCTAssertEqual(event.actorCount, 12)
        XCTAssertEqual(event.actors.map(\.name), ["纸上谈兵", "Moss"])
        XCTAssertEqual(event.actors[0].urlToken, "zsh")
        XCTAssertEqual(event.actors[1].urlToken, "")
        XCTAssertEqual(event.action, "赞同了你的回答")
        XCTAssertNil(event.quote)
        XCTAssertTrue(event.isUnread)
        XCTAssertEqual(event.date, Date(timeIntervalSince1970: 1786841762))
        let target = try XCTUnwrap(event.target)
        XCTAssertEqual(target.ref, ContentRef(kind: .answer, id: "1955932881370223981"))
        XCTAssertEqual(target.key, "answer-1955932881370223981")
        XCTAssertEqual(target.title, "为什么有的书越读越快？")
        XCTAssertEqual(target.kindLabel, "回答")
    }

    func testCommentEventCarriesQuote() throws {
        let event = try XCTUnwrap(MessageMapper.event(json(#"""
        {"unique_id": "c-1", "is_read": true, "created": 1786841000,
         "head": {"author": {"id": "k", "name": "Kernel", "url_token": "kernel"}},
         "content": {"title": "Kernel", "sub_title": "评论了你的回答：", "abstract_text": "<p>补充一下：大意其实两边差不多。</p>",
                     "target_link": "zhihu://comment/list/answer/19559?anchor_comment_id=555"},
         "target_source": {"text": "个人开发者如何给自己做一个顺手的工具？"}}
        """#), category: .comment))
        XCTAssertEqual(event.action, "评论了你的回答")
        XCTAssertEqual(event.quote, "补充一下：大意其实两边差不多。")
        XCTAssertEqual(event.actorCount, 1)
        XCTAssertFalse(event.isUnread)
        XCTAssertEqual(event.target?.ref, ContentRef(kind: .answer, id: "19559"))
        XCTAssertEqual(event.target?.kindLabel, "回答")
        XCTAssertEqual(event.target?.title, "个人开发者如何给自己做一个顺手的工具？")
    }

    func testLikeOnCommentTargetsTheComment() throws {
        let event = try XCTUnwrap(MessageMapper.event(json(#"""
        {"unique_id": "lc-1", "is_read": false, "created": 1786800000,
         "head": {"author": {"id": "k", "name": "Kernel", "url_token": "kernel"}},
         "content": {"title": "Kernel", "sub_title": "喜欢了你的评论", "sub_text": "补充一下：我说的记得更多主要是细节和结构",
                     "target_link": "zhihu://comment/list/answer/19559?anchor_comment_id=555"}}
        """#), category: .like))
        XCTAssertEqual(event.target?.kindLabel, "评论")
        XCTAssertEqual(event.target?.title, "补充一下：我说的记得更多主要是细节和结构")
        XCTAssertEqual(event.target?.key, "comment-555")
        XCTAssertEqual(event.target?.ref?.kind, .answer)
        XCTAssertNil(event.quote)
    }

    func testFollowEventHasNoTargetAndInviteTargetsQuestion() throws {
        let follow = try XCTUnwrap(MessageMapper.event(json(#"""
        {"unique_id": "f-1", "is_read": false, "created": 1786800000,
         "head": {"author": {"id": "p1", "name": "北山七", "url_token": "beishan7", "avatar_url": "https://pic.example/p.jpg"}},
         "content": {"title": "北山七", "sub_title": "关注了你", "target_link": "https://www.zhihu.com/people/beishan7"}}
        """#), category: .follow))
        XCTAssertNil(follow.target)
        XCTAssertEqual(follow.actors.first?.urlToken, "beishan7")
        XCTAssertEqual(follow.action, "关注了你")

        let invite = try XCTUnwrap(MessageMapper.event(json(#"""
        {"unique_id": "i-1", "is_read": false, "created": 1786800000,
         "head": {"author": {"id": "p2", "name": "半页纸", "url_token": "banyezhi"}},
         "content": {"title": "半页纸", "sub_title": "邀请你回答"},
         "target": {"id": "593275984", "title": "程序员未来是不是会大量失业？", "type": "question", "url": "https://www.zhihu.com/question/593275984"}}
        """#), category: .invite))
        XCTAssertEqual(invite.target?.ref, ContentRef(kind: .question, id: "593275984"))
        XCTAssertEqual(invite.target?.kindLabel, "问题")
        XCTAssertEqual(invite.target?.title, "程序员未来是不是会大量失业？")
        XCTAssertEqual(invite.action, "邀请你回答")
    }

    func testActorTitleParsing() {
        XCTAssertEqual(MessageMapper.parseActorTitle("A、B等12人").names, ["A", "B"])
        XCTAssertEqual(MessageMapper.parseActorTitle("A、B等12人").count, 12)
        XCTAssertEqual(MessageMapper.parseActorTitle("A 等 3 位").count, 3)
        XCTAssertEqual(MessageMapper.parseActorTitle("Solo").names, ["Solo"])
        XCTAssertNil(MessageMapper.parseActorTitle("Solo").count)
    }

    func testEventsPageDropsEmptyItems() {
        let page = MessageMapper.eventsPage(json(#"""
        {"data": [{"type": "empty"}, {"unique_id": "x", "content": {"title": "A", "sub_title": "赞同了你的回答"}}],
         "paging": {"is_end": false, "next": "http://api.zhihu.com/notifications/v3/timeline/entry/like?limit=20&offset=20"}}
        """#), category: .like)
        XCTAssertEqual(page.items.count, 1)
        XCTAssertEqual(page.next?.scheme, "https")
        XCTAssertFalse(page.isEnd)
    }

    // MARK: Private messages

    func testPrivateMessagesDirectionAndText() {
        let page = MessageMapper.messagesPage(json(#"""
        {"data": [
          {"id": "2", "type": "message", "content_type": 0, "content": "收到，谢谢。", "created_time": 1786841800,
           "sender": {"id": "me", "name": "我"}, "receiver": {"id": "peer-1", "name": "临川"}},
          {"id": "1", "type": "message", "content_type": 0, "content": "<p>找到了</p>", "created_time": 1786841700,
           "sender": {"id": "peer-1", "name": "临川"}, "receiver": {"id": "me"}},
          {"id": "0", "type": "message", "content_type": 7, "content": "", "created_time": 1786841600,
           "sender": {"id": "peer-1"}, "receiver": {"id": "me"}, "plugin": {"plugin_type": "card", "excerpt": "分享了一个回答"}}],
         "paging": {"is_end": true, "next": ""}}
        """#), peerID: "peer-1")
        XCTAssertEqual(page.items.map(\.id), ["2", "1", "0"])
        XCTAssertEqual(page.items.map(\.isMine), [true, false, false])
        XCTAssertEqual(page.items[1].text, "找到了")
        XCTAssertEqual(page.items[2].text, "分享了一个回答")
        XCTAssertEqual(page.items[0].date, Date(timeIntervalSince1970: 1786841800))
        XCTAssertTrue(page.isEnd)
    }

    // MARK: Send-body cipher

    func testMessageBodyEncryptionMatchesReferenceVectors() {
        XCTAssertEqual(ZhihuMessageBodyEncryptor.encrypt("hello"), "14RJeQ+vLOS4ihOY/LtYCg==")
        let form = "receiver_id=peer-id&content=%E6%B5%8B%E8%AF%95+%26+%E6%B6%88%E6%81%AF&content_type=0&source_type=message_list"
        XCTAssertEqual(
            ZhihuMessageBodyEncryptor.encrypt(form),
            "iysSOrmMn/PKkw/O3kD3zj8Zek4IHXEc68IeyNqGB11qQkNt9MTqRTLNSVgELiW3TEqBuzSn0sFSH+2mf9H1JNqm4Wpvdlz4c+5Zh4dD65OLN4k32e2ArRDBoLJMj48abfwSVd0Daz9a4aMjncI6cA=="
        )
        XCTAssertEqual(
            "receiver_id=peer-id&content=\(ZhihuURL.encode("测试 & 消息", spaceAsPlus: true))&content_type=0&source_type=message_list",
            form
        )
    }

    func testInviteCountIgnoresUnrelatedColumn() {
        let center = json(#"{"head":[],"column_head":[{"id":"other","title":"活动","target_link":"https://www.zhihu.com/x","unread_count":7}]}"#)
        XCTAssertEqual(MessageMapper.unreadCounts(center)[.invite], 0)
        let withInvite = json(#"{"head":[],"column_head":[{"id":"other","title":"活动","unread_count":7},{"id":"a","title":"邀请回答","unread_count":3}]}"#)
        XCTAssertEqual(MessageMapper.unreadCounts(withInvite)[.invite], 3)
    }

    func testUnreadCountComesFromTheListRows() throws {
        let rows = [
            #"{"unique_id": "a", "is_read": false, "unread_count": 3, "created": 1786800000, "content": {"title": "甲", "sub_title": "关注了你"}}"#,
            #"{"unique_id": "b", "is_read": false, "created": 1786800000, "content": {"title": "乙", "sub_title": "关注了你"}}"#,
            #"{"unique_id": "c", "is_read": true, "unread_count": 0, "created": 1786700000, "content": {"title": "丙", "sub_title": "关注了你"}}"#,
        ]
        let events = try rows.map { try XCTUnwrap(MessageMapper.event(json($0), category: .follow)) }
        XCTAssertEqual(MessageMapper.unreadCount(in: events), 4)
        XCTAssertEqual(MessageMapper.unreadCount(in: [events[2]]), 0)
    }
}
