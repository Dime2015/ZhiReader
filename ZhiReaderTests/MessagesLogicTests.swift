import XCTest
@testable import ZhiReader

final class MessagesLogicTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func message(_ id: String, _ text: String, mine: Bool = true, at offset: TimeInterval = 0) -> PrivateMessage {
        PrivateMessage(id: id, text: text, isMine: mine, date: now.addingTimeInterval(offset))
    }

    // MARK: Local echo

    func testEchoIsDroppedWhenServerHasTheSameMessage() {
        let echo = message("local-1", "你好", at: 0)
        let server = [message("100", "你好", at: 20)]
        XCTAssertTrue(MessagesLocalEcho.pruned([echo], against: server).isEmpty)
    }

    func testEchoStaysWhenTextSideOrTimeDiffer() {
        let echo = message("local-1", "你好", at: 0)
        XCTAssertEqual(MessagesLocalEcho.pruned([echo], against: [message("1", "你好呀", at: 5)]).count, 1)
        XCTAssertEqual(MessagesLocalEcho.pruned([echo], against: [message("1", "你好", mine: false, at: 5)]).count, 1)
        XCTAssertEqual(MessagesLocalEcho.pruned([echo], against: [message("1", "你好", at: 600)]).count, 1)
    }

    func testEchoMatchIgnoresSurroundingWhitespace() {
        let echo = message("local-1", "你好", at: 0)
        XCTAssertTrue(MessagesLocalEcho.pruned([echo], against: [message("1", " 你好\n", at: 3)]).isEmpty)
    }

    func testEachServerMessageRetiresOneEchoOnly() {
        let echoes = [message("local-2", "ok", at: 30), message("local-1", "ok", at: 0)]
        let kept = MessagesLocalEcho.pruned(echoes, against: [message("9", "ok", at: 10)])
        XCTAssertEqual(kept.count, 1)
        let none = MessagesLocalEcho.pruned(echoes, against: [message("9", "ok", at: 10), message("10", "ok", at: 35)])
        XCTAssertTrue(none.isEmpty)
    }

    func testNonLocalMessagesAreNeverPruned() {
        let real = message("55", "你好", at: 0)
        XCTAssertEqual(MessagesLocalEcho.pruned([real], against: [message("55", "你好", at: 0)]).count, 1)
    }

    // MARK: Links

    func testSameURLTwiceGetsBothOccurrencesLinked() {
        let url = "https://example.com/a"
        let text = "😀 看 \(url) 再看 \(url) 和 \(url)/b"
        let spans = MessagesLinkifier.linkSpans(in: text)
        XCTAssertEqual(spans.map { String(text[$0.range]) }, [url, url, "\(url)/b"])
        XCTAssertEqual(spans.map(\.range.lowerBound), spans.map(\.range.lowerBound).sorted())
        XCTAssertEqual(Set(spans.map(\.range.lowerBound)).count, 3)

        let attributed = MessagesLinkifier.attributed(text, mine: false)
        let linked = attributed.runs.filter { $0.link != nil }.map { String(attributed[$0.range].characters) }
        XCTAssertEqual(linked, [url, url, "\(url)/b"])
        // Text outside the links carries no link.
        let plain = attributed.runs.filter { $0.link == nil }.map { String(attributed[$0.range].characters) }
        XCTAssertTrue(plain.first?.hasPrefix("😀") == true)
    }

    func testOnlyHTTPLinksAreLinked() {
        XCTAssertTrue(MessagesLinkifier.linkSpans(in: "写信到 foo@example.com 吧").isEmpty)
        XCTAssertEqual(MessagesLinkifier.linkSpans(in: "http://example.org/x").count, 1)
        XCTAssertEqual(MessagesLinkifier.attributed("没有链接", mine: true), AttributedString("没有链接"))
    }
}
