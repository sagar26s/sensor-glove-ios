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

    private func emergencyRequests(repeatSeconds: Int) -> [UNNotificationRequest] {
        let item = entry(kind: .emergency, code: 4, text: "EMERGENCY - come now")
        return NotificationContentFactory.emergencyRequests(item, repeatSeconds: repeatSeconds)
    }

    private func assertEmergencyContent(_ requests: [UNNotificationRequest]) {
        for request in requests {
            XCTAssertEqual(request.content.title, "EMERGENCY")
            XCTAssertEqual(request.content.body, "The wearer needs help now. Open to acknowledge.")
            XCTAssertEqual(request.content.categoryIdentifier, "GLOVE_EMERGENCY")
            XCTAssertEqual(request.content.threadIdentifier, "glove.emergency")
            XCTAssertEqual(request.content.interruptionLevel, .timeSensitive)
            XCTAssertNotNil(request.content.sound)
        }
    }

    func testEmergencyRequestsEvery30Seconds() {
        let requests = emergencyRequests(repeatSeconds: 30)

        XCTAssertEqual(requests.count, 21)
        let expected = (0..<20).map { "glove.emg.\($0)" } + ["glove.emg.r"]
        XCTAssertEqual(requests.map { $0.identifier }, expected)
        guard requests.count == 21 else { return }
        XCTAssertNil(requests[0].trigger)
        for k in 1...19 {
            XCTAssertEqual(interval(requests[k]), Double(60 * k - 30))
            XCTAssertEqual(requests[k].trigger?.repeats, false)
        }
        XCTAssertEqual(interval(requests[20]), 60)
        XCTAssertEqual(requests[20].trigger?.repeats, true)
        assertEmergencyContent(requests)
    }

    func testEmergencyRequestsEvery60Seconds() {
        let requests = emergencyRequests(repeatSeconds: 60)

        XCTAssertEqual(requests.map { $0.identifier }, ["glove.emg.0", "glove.emg.r"])
        guard requests.count == 2 else { return }
        XCTAssertNil(requests[0].trigger)
        XCTAssertEqual(interval(requests[1]), 60)
        XCTAssertEqual(requests[1].trigger?.repeats, true)
        assertEmergencyContent(requests)
    }

    func testEmergencyIdsCoverEveryRequest() {
        let ids = NotificationContentFactory.emergencyIds

        XCTAssertEqual(ids.count, 21)
        XCTAssertEqual(Set(ids).count, 21)
        for repeatSeconds in [30, 60] {
            for request in emergencyRequests(repeatSeconds: repeatSeconds) {
                XCTAssertTrue(ids.contains(request.identifier))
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

    func testEmergencyIsNotSoundedTwiceWhileTheAlarmPlays() {
        for identifier in NotificationContentFactory.emergencyIds {
            let options = NotificationContentFactory.presentationOptions(identifier: identifier,
                                                                         alarmPlaying: true)
            XCTAssertEqual(options, [.banner, .list])
        }
    }

    func testEmergencySoundsWhenTheAlarmIsNotPlaying() {
        for identifier in NotificationContentFactory.emergencyIds {
            let options = NotificationContentFactory.presentationOptions(identifier: identifier,
                                                                         alarmPlaying: false)
            XCTAssertEqual(options, [.banner, .list, .sound])
        }
    }

    func testOtherNotificationsAlwaysSound() {
        let identifiers = ["glove.test.emg", "glove.test.msg", "glove.msg.1", "glove.disconnect"]
        for identifier in identifiers {
            for alarmPlaying in [true, false] {
                let options = NotificationContentFactory.presentationOptions(identifier: identifier,
                                                                             alarmPlaying: alarmPlaying)
                XCTAssertEqual(options, [.banner, .list, .sound])
            }
        }
    }

    func testSoundFilesAreInTheAppBundle() {
        XCTAssertEqual(NotificationContentFactory.messageSoundFile, "glove_message.wav")
        XCTAssertEqual(NotificationContentFactory.emergencySoundFile, "glove_emergency.wav")
        XCTAssertNotNil(Bundle.main.url(forResource: "glove_message", withExtension: "wav"))
        XCTAssertNotNil(Bundle.main.url(forResource: "glove_emergency", withExtension: "wav"))
    }
}
