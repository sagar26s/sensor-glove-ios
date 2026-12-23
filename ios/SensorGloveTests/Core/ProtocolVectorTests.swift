import Foundation
import XCTest
@testable import SensorGlove

final class ProtocolVectorTests: XCTestCase {
    private func vectors(_ key: String) throws -> [[String: Any]] {
        let url = try XCTUnwrap(Bundle(for: ProtocolVectorTests.self)
            .url(forResource: "test_vectors", withExtension: "json"))
        let json = try JSONSerialization.jsonObject(with: Data(contentsOf: url))
        let root = try XCTUnwrap(json as? [String: Any])
        return try XCTUnwrap(root[key] as? [[String: Any]])
    }

    private func data(_ hex: String) -> Data {
        var bytes: [UInt8] = []
        var index = hex.startIndex
        while index < hex.endIndex {
            let next = hex.index(index, offsetBy: 2)
            bytes.append(UInt8(hex[index..<next], radix: 16)!)
            index = next
        }
        return Data(bytes)
    }

    private func int(_ d: [String: Any], _ key: String) throws -> Int {
        try XCTUnwrap(d[key] as? Int, key)
    }

    private func bool(_ d: [String: Any], _ key: String) throws -> Bool {
        try XCTUnwrap(d[key] as? Bool, key)
    }

    /// JSON null (NSNull) becomes nil.
    private func optionalInt(_ d: [String: Any], _ key: String) -> Int? {
        d[key] as? Int
    }

    @MainActor func testStateVectorsDecode() throws {
        let list = try vectors("state")
        XCTAssertEqual(list.count, 5)
        for vector in list {
            let name = vector["name"] as? String ?? "?"
            let hex = try XCTUnwrap(vector["hex"] as? String)
            let d = try XCTUnwrap(vector["decoded"] as? [String: Any])
            let s = try GloveProtocol.decodeState(data(hex))
            XCTAssertEqual(Int(s.version), try int(d, "version"), name)
            XCTAssertEqual(s.calOpenDone, try bool(d, "calOpenDone"), name)
            XCTAssertEqual(s.calFistDone, try bool(d, "calFistDone"), name)
            XCTAssertEqual(s.emergencyActive, try bool(d, "emergencyActive"), name)
            XCTAssertEqual(s.thumbBent, try bool(d, "thumbBent"), name)
            XCTAssertEqual(s.indexBent, try bool(d, "indexBent"), name)
            XCTAssertEqual(s.thumbWeak, try bool(d, "thumbWeak"), name)
            XCTAssertEqual(s.indexWeak, try bool(d, "indexWeak"), name)
            XCTAssertEqual(s.useReference, try bool(d, "useReference"), name)
            XCTAssertEqual(Int(s.calState.rawValue), try int(d, "calState"), name)
            XCTAssertEqual(Int(s.gesture.rawValue), try int(d, "gesture"), name)
            XCTAssertEqual(Int(s.holdPct), try int(d, "holdPct"), name)
            XCTAssertEqual(Int(s.calPct), try int(d, "calPct"), name)
            XCTAssertEqual(Int(s.thumbScoreMilli), try int(d, "thumbScoreMilli"), name)
            XCTAssertEqual(Int(s.indexScoreMilli), try int(d, "indexScoreMilli"), name)
            XCTAssertEqual(s.thumbOhms, optionalInt(d, "thumbOhms"), name)
            XCTAssertEqual(s.indexOhms, optionalInt(d, "indexOhms"), name)
            XCTAssertEqual(Int(s.bootId), try int(d, "bootId"), name)
            XCTAssertEqual(Int(s.lastEventSeq), try int(d, "lastEventSeq"), name)
        }
    }

    @MainActor func testEventVectorsDecode() throws {
        let list = try vectors("event")
        XCTAssertEqual(list.count, 6)
        for vector in list {
            let name = vector["name"] as? String ?? "?"
            let hex = try XCTUnwrap(vector["hex"] as? String)
            let d = try XCTUnwrap(vector["decoded"] as? [String: Any])
            let e = try GloveProtocol.decodeEvent(data(hex))
            XCTAssertEqual(Int(e.version), try int(d, "version"), name)
            XCTAssertEqual(Int(e.code), try int(d, "code"), name)
            XCTAssertEqual(e.replay, try bool(d, "replay"), name)
            XCTAssertEqual(Int(e.bootId), try int(d, "bootId"), name)
            XCTAssertEqual(Int(e.seq), try int(d, "seq"), name)
            XCTAssertEqual(Int(e.ageMs), try int(d, "ageMs"), name)
            XCTAssertEqual(e.kind, EventKind(rawValue: e.code), name)
        }
    }

    @MainActor func testEventTexts() throws {
        XCTAssertEqual(EventKind.water.text, "I need water")
        XCTAssertEqual(EventKind.washroom.text, "I need to use the washroom")
        XCTAssertEqual(EventKind.pain.text, "I am in pain")
        XCTAssertEqual(EventKind.emergency.text, "EMERGENCY - come now")
        XCTAssertEqual(EventKind.emergencyAck.text, "Emergency acknowledged")
        let unknown = try GloveProtocol.decodeEvent(Payload.event(code: 9, seq: 1))
        XCTAssertNil(unknown.kind)
        XCTAssertEqual(unknown.text, "Unknown message (code 9)")
    }

    @MainActor func testCommandVectorsEncodeAndRoundTrip() throws {
        let list = try vectors("command")
        XCTAssertEqual(list.count, 6)
        for vector in list {
            let name = vector["name"] as? String ?? "?"
            let hex = try XCTUnwrap(vector["hex"] as? String)
            let command: GloveCommand
            switch try int(vector, "op") {
            case 1: command = .calibrateFull
            case 2: command = .reZero
            case 3: command = .acknowledgeEmergency
            default:
                let after = try XCTUnwrap(optionalInt(vector, "afterSeq"), name)
                command = .replay(afterSeq: UInt32(after))
            }
            XCTAssertEqual(command.data, data(hex), name)
            XCTAssertEqual(GloveProtocol.decodeCommand(data(hex)), command, name)
        }
    }

    @MainActor func testInvalidVectorsAreRejected() throws {
        let list = try vectors("invalid")
        XCTAssertEqual(list.count, 15)
        for vector in list {
            let name = vector["name"] as? String ?? "?"
            let hex = try XCTUnwrap(vector["hex"] as? String)
            switch vector["kind"] as? String {
            case "command":
                XCTAssertNil(GloveProtocol.decodeCommand(data(hex)), name)
            case "state":
                XCTAssertThrowsError(try GloveProtocol.decodeState(data(hex)), name)
            case "event":
                XCTAssertThrowsError(try GloveProtocol.decodeEvent(data(hex)), name)
            default:
                XCTFail("unknown vector kind: \(name)")
            }
        }
    }
}
