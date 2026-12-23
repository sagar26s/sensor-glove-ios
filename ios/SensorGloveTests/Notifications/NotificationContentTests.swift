import UserNotifications
import XCTest
@testable import SensorGlove

final class NotificationContentTests: XCTestCase {
    private func entry(kind: LogKind = .message,
                       code: UInt8 = 1,
                       text: String = "I need water",
                       receivedLate: Bool = false) -> LogEntry {
        LogEntry(id: UUID(), date: Date(), kind: kind, code: code, text: text,
                 bootId: 1, seq: 1, receivedLate: receivedLate)
    }

    private func interval(_ request: UNNotificationRequest) -> TimeInterval? {
        (request.trigger as? UNTimeIntervalNotificationTrigger)?.timeInterval
    }

    func testMessageRequest() {
        let item = entry()
        let request = NotificationContentFactory.message(item)

        XCTAssertEqual(request.identifier, "glove.msg.\(item.id.uuidString)")
        XCTAssertEqual(request.content.title, "Glove message")
        XCTAssertEqual(request.content.body, "I need water")
        XCTAssertEqual(request.content.categoryIdentifier, "GLOVE_MESSAGE")
        XCTAssertEqual(request.content.threadIdentifier, "glove.messages")
        XCTAssertEqual(request.content.interruptionLevel, .active)
        XCTAssertNotNil(request.content.sound)
        XCTAssertNil(request.trigger)
    }

    func testLateMessageBodyIsMarked() {
        let request = NotificationContentFactory.message(entry(receivedLate: true))

        XCTAssertEqual(request.content.body, "I need water (received late)")
    }

    func testEmergencyRequests() {
        let item = entry(kind: .emergency, code: 4, text: "EMERGENCY - come now")

        for repeatSeconds in [30, 60] {
            let requests = NotificationContentFactory.emergencyRequests(item, repeatSeconds: repeatSeconds)

            XCTAssertEqual(requests.count, 20)
            XCTAssertEqual(requests.map { $0.identifier }, (0..<20).map { "glove.emg.\($0)" })
            XCTAssertNil(requests.first?.trigger)
            for (k, request) in requests.enumerated() {
                if k > 0 {
                    XCTAssertEqual(interval(request), Double(k * repeatSeconds))
                    XCTAssertEqual(request.trigger?.repeats, false)
                }
                XCTAssertEqual(request.content.title, "EMERGENCY")
                XCTAssertEqual(request.content.body, "The wearer needs help now. Open to acknowledge.")
                XCTAssertEqual(request.content.categoryIdentifier, "GLOVE_EMERGENCY")
                XCTAssertEqual(request.content.threadIdentifier, "glove.emergency")
                XCTAssertEqual(request.content.interruptionLevel, .timeSensitive)
                XCTAssertNotNil(request.content.sound)
            }
        }
    }

    func testDisconnectRequest() {
        let request = NotificationContentFactory.disconnect(after: 30)

        XCTAssertEqual(request.identifier, "glove.disconnect")
        XCTAssertEqual(request.content.title, "Glove disconnected")
        XCTAssertEqual(request.content.categoryIdentifier, "GLOVE_STATUS")
        XCTAssertNotNil(request.content.sound)
        XCTAssertEqual(interval(request), 30)
    }

    func testTestMessageRequest() {
        let request = NotificationContentFactory.test(emergency: false)

        XCTAssertEqual(request.identifier, "glove.test.msg")
        XCTAssertEqual(request.content.body, "Test message from SensorGlove")
        XCTAssertEqual(request.content.categoryIdentifier, "GLOVE_MESSAGE")
        XCTAssertNotNil(request.content.sound)
        XCTAssertEqual(interval(request), 3)
    }

    func testTestEmergencyRequest() {
        let request = NotificationContentFactory.test(emergency: true)

        XCTAssertEqual(request.identifier, "glove.test.emg")
        XCTAssertEqual(request.content.title, "EMERGENCY")
        XCTAssertEqual(request.content.body, "Test emergency alert")
        XCTAssertEqual(request.content.categoryIdentifier, "GLOVE_STATUS")
        XCTAssertEqual(request.content.interruptionLevel, .timeSensitive)
        XCTAssertNotNil(request.content.sound)
        XCTAssertEqual(interval(request), 3)
    }

    func testSoundFilesAreInTheAppBundle() {
        XCTAssertEqual(NotificationContentFactory.messageSoundFile, "glove_message.wav")
        XCTAssertEqual(NotificationContentFactory.emergencySoundFile, "glove_emergency.wav")
        XCTAssertNotNil(Bundle.main.url(forResource: "glove_message", withExtension: "wav"))
        XCTAssertNotNil(Bundle.main.url(forResource: "glove_emergency", withExtension: "wav"))
    }
}
