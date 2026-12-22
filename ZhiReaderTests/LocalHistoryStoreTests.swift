import XCTest
@testable import ZhiReader

@MainActor
final class LocalHistoryStoreTests: XCTestCase {
    /// A fresh temporary file location, removed after the test.
    private func makeFileURL() -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("LocalHistoryStoreTests-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        return directory.appendingPathComponent("history.json")
    }

    private func entry(_ id: String) -> HistoryItem {
        HistoryItem(ref: ContentRef(kind: .answer, id: id), title: "标题 \(id)", authorName: "作者", readAt: Date(timeIntervalSince1970: 1_700_000_000))
    }

    func testRecordIsDebouncedAndFlushPersists() {
        let fileURL = makeFileURL()
        let store = LocalHistoryStore(url: fileURL, writeDelay: 60)
        store.record(entry("1"))
        store.record(entry("2"))
        store.record(entry("1"))
        XCTAssertEqual(store.items.map(\.ref.id), ["1", "2"])
        XCTAssertFalse(FileManager.default.fileExists(atPath: fileURL.path), "nothing is written before the debounce fires")

        store.flush()
        let reloaded = LocalHistoryStore(url: fileURL)
        XCTAssertEqual(reloaded.items.map(\.ref.id), ["1", "2"])
    }

    func testUnreadableFileIsMovedAsideNotOverwritten() throws {
        let fileURL = makeFileURL()
        let garbage = Data("{ broken".utf8)
        try garbage.write(to: fileURL)
        let store = LocalHistoryStore(url: fileURL, writeDelay: 60)
        XCTAssertTrue(store.items.isEmpty)
        XCTAssertEqual(try Data(contentsOf: fileURL.appendingPathExtension("bak")), garbage)

        store.record(entry("1"))
        store.flush()
        XCTAssertEqual(try Data(contentsOf: fileURL.appendingPathExtension("bak")), garbage)
        XCTAssertEqual(LocalHistoryStore(url: fileURL).items.map(\.ref.id), ["1"])
    }

    func testClearAllRemovesFileAndPendingWrite() {
        let fileURL = makeFileURL()
        let store = LocalHistoryStore(url: fileURL, writeDelay: 60)
        store.record(entry("1"))
        store.flush()
        store.record(entry("2"))
        store.clearAll()
        XCTAssertTrue(store.items.isEmpty)
        store.flush() // nothing pending any more; also waits for the queued delete
        XCTAssertFalse(FileManager.default.fileExists(atPath: fileURL.path))
    }

    func testCappedAtMaxItems() {
        let fileURL = makeFileURL()
        let store = LocalHistoryStore(url: fileURL, writeDelay: 60)
        for i in 0..<(LocalHistoryStore.maxItems + 5) { store.record(entry("\(i)")) }
        XCTAssertEqual(store.items.count, LocalHistoryStore.maxItems)
        XCTAssertEqual(store.items.first?.ref.id, "\(LocalHistoryStore.maxItems + 4)")
    }
}
