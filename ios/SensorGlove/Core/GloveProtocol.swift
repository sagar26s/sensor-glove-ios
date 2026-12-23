import Foundation
import CoreBluetooth

enum GloveUUIDs {
    static let service = CBUUID(string: "E7450001-7C7D-4347-B16C-30016B22A55A")
    static let state = CBUUID(string: "E7450002-7C7D-4347-B16C-30016B22A55A")
    static let event = CBUUID(string: "E7450003-7C7D-4347-B16C-30016B22A55A")
    static let command = CBUUID(string: "E7450004-7C7D-4347-B16C-30016B22A55A")
    static let info = CBUUID(string: "E7450005-7C7D-4347-B16C-30016B22A55A")
}

enum ProtocolError: Error, Equatable {
    case wrongLength(expected: Int, got: Int)
    case unsupportedVersion(UInt8)
    case invalidValue(field: String)
}

/// Binary protocol v1 (little-endian). See docs/pipeline/INTERFACES.md §1.
enum GloveProtocol {
    private static let version: UInt8 = 1
    private static let stateLength = 20
    private static let eventLength = 14

    static func decodeState(_ data: Data) throws -> GloveState {
        let b = [UInt8](data)
        guard b.count == stateLength else {
            throw ProtocolError.wrongLength(expected: stateLength, got: b.count)
        }
        guard b[0] == version else { throw ProtocolError.unsupportedVersion(b[0]) }
        guard let calState = CalState(rawValue: b[2]) else {
            throw ProtocolError.invalidValue(field: "calState")
        }
        guard let gesture = GestureCandidate(rawValue: b[3]) else {
            throw ProtocolError.invalidValue(field: "gesture")
        }
        let flags = b[1]
        return GloveState(
            version: b[0],
            calOpenDone: flags & 0x01 != 0,
            calFistDone: flags & 0x02 != 0,
            emergencyActive: flags & 0x04 != 0,
            thumbBent: flags & 0x08 != 0,
            indexBent: flags & 0x10 != 0,
            thumbWeak: flags & 0x20 != 0,
            indexWeak: flags & 0x40 != 0,
            useReference: flags & 0x80 != 0,
            calState: calState,
            gesture: gesture,
            holdPct: b[4],
            calPct: b[5],
            thumbScoreMilli: Int16(bitPattern: u16(b, 6)),
            indexScoreMilli: Int16(bitPattern: u16(b, 8)),
            thumbOhms: ohms(u16(b, 10)),
            indexOhms: ohms(u16(b, 12)),
            bootId: u16(b, 14),
            lastEventSeq: u32(b, 16)
        )
    }

    static func decodeEvent(_ data: Data) throws -> GloveEvent {
        let b = [UInt8](data)
        guard b.count == eventLength else {
            throw ProtocolError.wrongLength(expected: eventLength, got: b.count)
        }
        guard b[0] == version else { throw ProtocolError.unsupportedVersion(b[0]) }
        return GloveEvent(
            version: b[0],
            code: b[1],
            kind: EventKind(rawValue: b[1]),
            replay: b[2] & 0x01 != 0,
            bootId: u16(b, 4),
            seq: u32(b, 6),
            ageMs: u32(b, 10)
        )
    }

    static func decodeCommand(_ data: Data) -> GloveCommand? {
        let b = [UInt8](data)
        guard let op = b.first else { return nil }
        switch (op, b.count) {
        case (0x01, 1): return .calibrateFull
        case (0x02, 1): return .reZero
        case (0x03, 1): return .acknowledgeEmergency
        case (0x04, 5): return .replay(afterSeq: u32(b, 1))
        default: return nil
        }
    }

    private static func u16(_ b: [UInt8], _ i: Int) -> UInt16 {
        UInt16(b[i]) | (UInt16(b[i + 1]) << 8)
    }

    private static func u32(_ b: [UInt8], _ i: Int) -> UInt32 {
        UInt32(u16(b, i)) | (UInt32(u16(b, i + 2)) << 16)
    }

    private static func ohms(_ raw: UInt16) -> Int? {
        raw == 0xFFFF ? nil : Int(raw) * 10
    }
}
