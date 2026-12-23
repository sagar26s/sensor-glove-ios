import Foundation
import XCTest
@testable import SensorGlove

final class EventProcessorTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_766_000_000)

    private func event(_ seq: UInt32, bootId: UInt16 = 7, replay: Bool = false) throws -> GloveEvent {
        try GloveProtocol.decodeEvent(Payload.event(code: 1, seq: seq, bootId: bootId, replay: replay))
    }

    private func state(lastSeq: UInt32, bootId: UInt16 = 7) throws -> GloveState {
        try GloveProtocol.decodeState(Payload.state(bootId: bootId, lastSeq: lastSeq))
    }

    @MainActor func testInOrderAcceptance() throws {
        var p = EventProcessor(bootId: 7, highestContiguous: 0)
        for seq in UInt32(1)...3 {
            let r = p.accept(try event(seq), now: t0)
            XCTAssertTrue(r.accepted)
            XCTAssertNil(r.replayRequest)
        }
        XCTAssertEqual(p.highestContiguous, 3)
        XCTAssertTrue(p.seenAbove.isEmpty)
    }

    @MainActor func testDuplicateIgnored() throws {
        var p = EventProcessor(bootId: 7, highestContiguous: 0)
        _ = p.accept(try event(1), now: t0)
        XCTAssertFalse(p.accept(try event(1), now: t0).accepted)
    }

    @MainActor func testReplayedDuplicatesIgnored() throws {
        var p = EventProcessor(bootId: 7, highestContiguous: 2)
        _ = p.accept(try event(5), now: t0)
        XCTAssertFalse(p.accept(try event(2, replay: true), now: t0).accepted)
        XCTAssertFalse(p.accept(try event(5, replay: true), now: t0).accepted)
        XCTAssertTrue(p.accept(try event(3, replay: true), now: t0).accepted)
        XCTAssertTrue(p.accept(try event(4, replay: true), now: t0).accepted)
        XCTAssertEqual(p.highestContiguous, 5)
        XCTAssertTrue(p.seenAbove.isEmpty)
    }

    @MainActor func testGapRequestsReplayAtMostOncePerFiveSeconds() throws {
        var p = EventProcessor(bootId: 7, highestContiguous: 1)
        XCTAssertEqual(p.accept(try event(3), now: t0).replayRequest, 1)
        XCTAssertNil(p.accept(try event(4), now: t0.addingTimeInterval(4.9)).replayRequest)
        XCTAssertEqual(p.accept(try event(5), now: t0.addingTimeInterval(5.0)).replayRequest, 1)
    }

    @MainActor func testNewBootIdResets() throws {
        var p = EventProcessor(bootId: 7, highestContiguous: 10)
        let r = p.accept(try event(1, bootId: 8), now: t0)
        XCTAssertTrue(r.accepted)
        XCTAssertEqual(p.bootId, 8)
        XCTAssertEqual(p.highestContiguous, 1)

        let first = p.onFirstState(try state(lastSeq: 2, bootId: 9))
        XCTAssertEqual(p.bootId, 9)
        XCTAssertEqual(first.replayAfter, 0)
        XCTAssertEqual(first.missed, 0)
    }

    @MainActor func testFirstStateAheadRequestsReplay() throws {
        var p = EventProcessor(bootId: 7, highestContiguous: 3)
        let r = p.onFirstState(try state(lastSeq: 6))
        XCTAssertEqual(r.replayAfter, 3)
        XCTAssertEqual(r.missed, 0)
    }

    @MainActor func testFirstStateUpToDateRequestsNothing() throws {
        var p = EventProcessor(bootId: 7, highestContiguous: 6)
        let r = p.onFirstState(try state(lastSeq: 6))
        XCTAssertNil(r.replayAfter)
        XCTAssertEqual(r.missed, 0)
    }

    @MainActor func testRingLossCountsMissed() throws {
        var p = EventProcessor(bootId: 7, highestContiguous: 3)
        _ = p.accept(try event(5), now: t0)
        let r = p.onFirstState(try state(lastSeq: 30))
        // oldest = 10; 4...10 are gone except 5, which was already seen.
        XCTAssertEqual(r.missed, 6)
        XCTAssertEqual(r.replayAfter, 10)
        XCTAssertEqual(p.highestContiguous, 10)
    }
}
