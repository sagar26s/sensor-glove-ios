import Foundation

enum CalState: UInt8 { case idle = 0, open = 1, gap = 2, fist = 3 }

enum GestureCandidate: UInt8 { case none = 0, water, washroom, both, pain, emergency }

enum EventKind: UInt8, Codable {
    case water = 1, washroom, pain, emergency, emergencyAck

    var text: String {
        switch self {
        case .water: return "I need water"
        case .washroom: return "I need to use the washroom"
        case .pain: return "I am in pain"
        case .emergency: return "EMERGENCY - come now"
        case .emergencyAck: return "Emergency acknowledged"
        }
    }

    var isEmergency: Bool { self == .emergency }
}

struct GloveState: Equatable {
    var version: UInt8
    var calOpenDone, calFistDone, emergencyActive, thumbBent, indexBent, thumbWeak, indexWeak, useReference: Bool
    var calState: CalState
    var gesture: GestureCandidate
    var holdPct: UInt8
    var calPct: UInt8
    var thumbScoreMilli: Int16
    var indexScoreMilli: Int16
    var thumbOhms: Int?
    var indexOhms: Int?
    var bootId: UInt16
    var lastEventSeq: UInt32

    var holdFraction: Double { Double(holdPct) / 100.0 }
    var calFraction: Double { Double(calPct) / 100.0 }
    var thumbScore: Double { Double(thumbScoreMilli) / 1000.0 }
    var indexScore: Double { Double(indexScoreMilli) / 1000.0 }
    var isCalibrated: Bool { calFistDone }
}

struct GloveEvent: Equatable {
    var version: UInt8
    var code: UInt8
    var kind: EventKind?
    var replay: Bool
    var bootId: UInt16
    var seq: UInt32
    var ageMs: UInt32

    var text: String { kind?.text ?? "Unknown message (code \(code))" }
}

enum GloveCommand: Equatable {
    case calibrateFull, reZero, acknowledgeEmergency, replay(afterSeq: UInt32)

    var data: Data {
        switch self {
        case .calibrateFull:
            return Data([0x01])
        case .reZero:
            return Data([0x02])
        case .acknowledgeEmergency:
            return Data([0x03])
        case .replay(let afterSeq):
            return Data([
                0x04,
                UInt8(truncatingIfNeeded: afterSeq),
                UInt8(truncatingIfNeeded: afterSeq >> 8),
                UInt8(truncatingIfNeeded: afterSeq >> 16),
                UInt8(truncatingIfNeeded: afterSeq >> 24)
            ])
        }
    }
}

enum LinkState: Equatable {
    case unsupported, unauthorized, poweredOff, idle, scanning, connecting, ready, disconnected

    var label: String {
        switch self {
        case .unsupported: return "Bluetooth unavailable"
        case .unauthorized: return "Bluetooth permission needed"
        case .poweredOff: return "Bluetooth is off"
        case .idle: return "Not connected"
        case .scanning: return "Searching for glove…"
        case .connecting: return "Connecting…"
        case .ready: return "Connected"
        case .disconnected: return "Reconnecting…"
        }
    }
}

enum LogKind: String, Codable { case message, emergency, acknowledged, system }

struct LogEntry: Codable, Identifiable, Equatable {
    var id: UUID
    var date: Date
    var kind: LogKind
    var code: UInt8?
    var text: String
    var bootId: UInt16?
    var seq: UInt32?
    var receivedLate: Bool
}
