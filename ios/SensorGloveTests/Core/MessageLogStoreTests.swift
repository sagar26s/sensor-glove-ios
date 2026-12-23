import Foundation
import XCTest
@testable import SensorGlove

final class MessageLogStoreTests: XCTestCase {
    private func tempURL() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("log-\(UUID().uuidString)")
            .appendingPathComponent("message_log.json")
    }

    private func entry(_ offset: TimeInterval, text: String = "I need water") -> LogEntry {
        LogEntry(id: UUID(), date: Date(timeIntervalSince1970: 1_766_000_000 + offset),
                 kind: .message, code: 1, text: text, bootId: 7, seq: 1, receivedLate: false)
    }

    @MainActor func testRoundTripThroughFile() {
        let url = tempURL()
        let store = MessageLogStore(fileURL: url)
        let older = entry(0)
        let newer = entry(10)
        store.append(older)
        store.append(newer)
        XCTAssertEqual(MessageLogStore(fileURL: url).entries, [newer, older])
    }

    @MainActor func testLateEntryLandsInDateOrder() {
        let store = MessageLogStore(fileURL: tempURL())
        let first = entry(0)
        let last = entry(20)
        let late = entry(10)
        store.append(first)
        store.append(last)
        store.append(late)
        XCTAssertEqual(store.entries, [last, late, first])
    }

    @MainActor func testCapDropsOldest() {
        let store = MessageLogStore(fileURL: tempURL())
        for i in 0..<505 {
            store.append(entry(TimeInterval(i)))
        }
        XCTAssertEqual(store.entries.count, 500)
        XCTAssertEqual(store.entries.first?.date, Date(timeIntervalSince1970: 1_766_000_504))
        XCTAssertEqual(store.entries.last?.date, Date(timeIntervalSince1970: 1_766_000_005))
    }

    @MainActor func testClearPersists() {
        let url = tempURL()
        let store = MessageLogStore(fileURL: url)
        store.append(entry(0))
        store.clear()
        XCTAssertTrue(MessageLogStore(fileURL: url).entries.isEmpty)
    }

    @MainActor func testCorruptFileStartsEmpty() throws {
        let url = tempURL()
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: url)
        let store = MessageLogStore(fileURL: url)
        XCTAssertTrue(store.entries.isEmpty)
        store.append(entry(0))
        XCTAssertEqual(MessageLogStore(fileURL: url).entries.count, 1)
    }
}
