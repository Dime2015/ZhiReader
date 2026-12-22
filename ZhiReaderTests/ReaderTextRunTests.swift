import SwiftUI
import XCTest
@testable import ZhiReader

@MainActor
final class ReaderTextRunTests: XCTestCase {
    private func p(_ text: String) -> ReaderBlock { .paragraph([.text(text, ReaderTextStyle())]) }
    private var typo: ReaderTypography { ReaderTypography(AppSettings.shared) }

    func testTextBlocksFormOneRunAndNonTextBlocksSplitIt() {
        let image = ReaderImage(url: URL(string: "https://example.com/a.png")!, width: nil, height: nil, caption: nil)
        let blocks: [ReaderBlock] = [
            .heading(level: 2, [.text("标题", ReaderTextStyle())]), p("一"), p("二"),
            .image(image), p("三"), .rule, .listItem(ordered: false, number: 1, depth: 0, [.text("项", ReaderTextStyle())]),
            .code("x"), p("四"),
        ]
        let items = ReaderLayoutItem.items(for: blocks)
        XCTAssertEqual(items.map(\.start), [0, 3, 4, 5, 6, 7, 8])
        guard case .run(let first) = items[0] else { return XCTFail("expected a run") }
        XCTAssertEqual(first.segments.map(\.blockIndex), [0, 1, 2])
        if case .block = items[1] {} else { XCTFail("image ends a run") }
        XCTAssertEqual(ReaderLayoutItem.start(containing: 2, in: items), 0)
        XCTAssertEqual(ReaderLayoutItem.start(containing: 7, in: items), 7)
    }

    func testQuoteOfTextStaysInRunButQuoteWithImageDoesNot() {
        let image = ReaderImage(url: URL(string: "https://example.com/a.png")!, width: nil, height: nil, caption: nil)
        let blocks: [ReaderBlock] = [p("前"), .quote([p("引一"), p("引二")]), p("后"), .quote([p("引"), .image(image)])]
        let items = ReaderLayoutItem.items(for: blocks)
        XCTAssertEqual(items.count, 2)
        guard case .run(let run) = items[0] else { return XCTFail("expected a run") }
        XCTAssertEqual(run.segments.map(\.blockIndex), [0, 1, 1, 2])
        XCTAssertEqual(run.segments.map(\.quotePath.count), [0, 1, 1, 0])
        XCTAssertEqual(items[1].start, 3)
    }

    func testBuildJoinsParagraphsWithSingleNewline() {
        let blocks: [ReaderBlock] = [
            p("甲"), .listItem(ordered: true, number: 2, depth: 0, [.text("乙", ReaderTextStyle())]),
            .quote([p("丙")]),
        ]
        guard case .run(let run) = ReaderLayoutItem.items(for: blocks)[0] else { return XCTFail("expected a run") }
        let build = ReaderRunBuilder.build(run, typo: typo, inQuote: false)
        XCTAssertEqual(build.text.string, "甲\n2.\t乙\n丙")
        XCTAssertEqual(build.segmentLocations, [0, 2, 7])
        XCTAssertEqual(build.segmentBlocks, [0, 1, 2])
        XCTAssertEqual(build.quotes.count, 1)
        XCTAssertEqual(build.quotes[0].range, NSRange(location: 7, length: 1))
    }

    func testInlineLineBreakDoesNotOpenParagraphGap() {
        let runs: [ReaderInline] = [.text("上", ReaderTextStyle()), .lineBreak, .text("下", ReaderTextStyle())]
        let blocks: [ReaderBlock] = [.paragraph(runs), p("后")]
        guard case .run(let run) = ReaderLayoutItem.items(for: blocks)[0] else { return XCTFail("expected a run") }
        let text = ReaderRunBuilder.build(run, typo: typo, inQuote: false).text
        let first = text.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle
        let last = text.attribute(.paragraphStyle, at: 2, effectiveRange: nil) as? NSParagraphStyle
        XCTAssertEqual(first?.paragraphSpacing, 0)
        XCTAssertGreaterThan(last?.paragraphSpacing ?? 0, 0)
    }

    func testLongTextIsSplitIntoRunsAtBlockBoundaries() {
        // 30 short paragraphs: runs of at most `runBlockLimit` blocks.
        let short = (0..<30).map { p("段\($0)") }
        let shortItems = ReaderLayoutItem.items(for: short)
        XCTAssertEqual(shortItems.map(\.start), [0, 12, 24])
        // 10 paragraphs of 1,000 characters: a run ends before passing `runCharacterLimit`.
        let long = (0..<10).map { _ in p(String(repeating: "字", count: 1_000)) }
        let longItems = ReaderLayoutItem.items(for: long)
        XCTAssertEqual(longItems.map(\.start), [0, 3, 6, 9])
        // A single paragraph longer than the limit stays whole.
        let huge = [p(String(repeating: "字", count: 5_000)), p("后")]
        XCTAssertEqual(ReaderLayoutItem.items(for: huge).map(\.start), [0, 1])
        // Every block is in exactly one run, in order, and the reading-position lookup still finds it.
        for items in [shortItems, longItems] {
            var indexes: [Int] = []
            for item in items { if case .run(let run) = item { indexes += run.segments.map(\.blockIndex) } }
            XCTAssertEqual(indexes, Array(0..<indexes.count))
        }
        XCTAssertEqual(ReaderLayoutItem.start(containing: 13, in: shortItems), 12)
        XCTAssertEqual(ReaderLayoutItem.start(containing: 5, in: longItems), 3)
    }

    func testQuoteIsNeverSplitAcrossRuns() {
        let quote = ReaderBlock.quote((0..<20).map { p("引\($0)") })
        let items = ReaderLayoutItem.items(for: [p("前"), quote, p("后")])
        // The quote's 20 segments share one block index, so they stay together in one run.
        guard case .run(let run) = items[0] else { return XCTFail("expected a run") }
        XCTAssertEqual(run.segments.count, 22)
        XCTAssertEqual(items.count, 1)
    }
}
