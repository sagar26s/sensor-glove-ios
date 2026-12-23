import Foundation
import XCTest
@testable import SensorGlove

final class MockLink: GloveLink {
    weak var delegate: GloveLinkDelegate?
    var state: LinkState = .idle
    var sent: [GloveCommand] = []
    var liveUpdates: [Bool] = []
    var startCount = 0
    var forgetCount = 0

    func start() { startCount += 1 }

    @discardableResult func send(_ command: GloveCommand) -> Bool {
        guard state == .ready else { return false }
        sent.append(command)
        return true
    }

    func setLiveUpdates(_ enabled: Bool) { liveUpdates.append(enabled) }

    func forgetDevice() { forgetCount += 1 }
}

final class MockNotifier: GloveNotifying {
    var messages: [LogEntry] = []
    var emergencies: [(entry: LogEntry, repeatSeconds: Int)] = []
    var stopCount = 0
    var appActive: [(active: Bool, emergencyActive: Bool)] = []
    var scheduledDisconnects: [TimeInterval] = []
    var cancelDisconnectCount = 0

    func requestAuthorization() {}
    func registerCategories() {}
    func postMessage(_ entry: LogEntry) { messages.append(entry) }
    func startEmergencyAlerts(_ entry: LogEntry, repeatSeconds: Int) {
        emergencies.append((entry: entry, repeatSeconds: repeatSeconds))
    }
    func stopEmergencyAlerts() { stopCount += 1 }
    func setAppActive(_ active: Bool, emergencyActive: Bool) {
        appActive.append((active: active, emergencyActive: emergencyActive))
    }
    func scheduleDisconnectAlert(after seconds: TimeInterval) { scheduledDisconnects.append(seconds) }
    func cancelDisconnectAlert() { cancelDisconnectCount += 1 }
    func postTest(emergency: Bool) {}
}

/// Builds protocol v1 payloads for tests.
enum Payload {
    static func event(code: UInt8, seq: UInt32, bootId: UInt16 = 7,
                      replay: Bool = false, ageMs: UInt32 = 0) -> Data {
        var bytes: [UInt8] = [1, code, replay ? 1 : 0, 0]
        bytes += le16(bootId)
        bytes += le32(seq)
        bytes += le32(ageMs)
        return Data(bytes)
    }

    static func state(emergency: Bool = false, bootId: UInt16 = 7, lastSeq: UInt32 = 0) -> Data {
        var bytes: [UInt8] = [1, emergency ? 0x07 : 0x03, 0, 0, 0, 0]
        bytes += [0, 0, 0, 0]
        bytes += le16(750)
        bytes += le16(780)
        bytes += le16(bootId)
        bytes += le32(lastSeq)
        return Data(bytes)
    }

    private static func le16(_ v: UInt16) -> [UInt8] {
        [UInt8(truncatingIfNeeded: v), UInt8(truncatingIfNeeded: v >> 8)]
    }

    private static func le32(_ v: UInt32) -> [UInt8] {
        le16(UInt16(truncatingIfNeeded: v)) + le16(UInt16(truncatingIfNeeded: v >> 16))
    }
}
