import Foundation
import UserNotifications

/// Builds every notification request the app posts. Pure: no side effects.
enum NotificationContentFactory {
    static let messageSoundFile = "glove_message.wav"
    static let emergencySoundFile = "glove_emergency.wav"

    static let messageCategory = "GLOVE_MESSAGE"
    static let emergencyCategory = "GLOVE_EMERGENCY"
    static let statusCategory = "GLOVE_STATUS"
    static let acknowledgeAction = "ACK_EMERGENCY"

    static let messageThread = "glove.messages"
    static let emergencyThread = "glove.emergency"

    static let messageIdPrefix = "glove.msg."
    static let emergencyIdPrefix = "glove.emg."
    static let disconnectId = "glove.disconnect"
    static let testMessageId = "glove.test.msg"
    static let testEmergencyId = "glove.test.emg"

    static let emergencyCount = 20
    static let testDelay: TimeInterval = 3

    /// `glove.emg.0` ... `glove.emg.19`
    static var emergencyIds: [String] {
        (0..<emergencyCount).map { "\(emergencyIdPrefix)\($0)" }
    }

    static func message(_ entry: LogEntry) -> UNNotificationRequest {
        let body = entry.receivedLate ? entry.text + " (received late)" : entry.text
        return UNNotificationRequest(identifier: messageIdPrefix + entry.id.uuidString,
                                     content: messageContent(body: body),
                                     trigger: nil)
    }

    /// The first request fires at once, the k-th after `k * repeatSeconds`.
    /// The text is fixed, so `entry` does not change the content.
    static func emergencyRequests(_ entry: LogEntry, repeatSeconds: Int) -> [UNNotificationRequest] {
        let interval = max(1, repeatSeconds)
        return emergencyIds.enumerated().map { index, identifier in
            let trigger: UNNotificationTrigger? = index == 0
                ? nil
                : UNTimeIntervalNotificationTrigger(timeInterval: Double(index * interval), repeats: false)
            let content = emergencyContent(body: "The wearer needs help now. Open to acknowledge.",
                                           category: emergencyCategory)
            return UNNotificationRequest(identifier: identifier, content: content, trigger: trigger)
        }
    }

    static func disconnect(after seconds: TimeInterval) -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        content.title = "Glove disconnected"
        content.body = "No connection to the glove for 30 seconds. Messages cannot arrive until it reconnects."
        content.sound = UNNotificationSound.default
        content.categoryIdentifier = statusCategory
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, seconds), repeats: false)
        return UNNotificationRequest(identifier: disconnectId, content: content, trigger: trigger)
    }

    static func test(emergency: Bool) -> UNNotificationRequest {
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: testDelay, repeats: false)
        if emergency {
            // Status category, so the test has no Acknowledge action.
            let content = emergencyContent(body: "Test emergency alert", category: statusCategory)
            return UNNotificationRequest(identifier: testEmergencyId, content: content, trigger: trigger)
        }
        return UNNotificationRequest(identifier: testMessageId,
                                     content: messageContent(body: "Test message from SensorGlove"),
                                     trigger: trigger)
    }

    private static func messageContent(body: String) -> UNMutableNotificationContent {
        let content = UNMutableNotificationContent()
        content.title = "Glove message"
        content.body = body
        content.sound = UNNotificationSound(named: UNNotificationSoundName(messageSoundFile))
        content.categoryIdentifier = messageCategory
        content.threadIdentifier = messageThread
        content.interruptionLevel = .active
        return content
    }

    private static func emergencyContent(body: String, category: String) -> UNMutableNotificationContent {
        let content = UNMutableNotificationContent()
        content.title = "EMERGENCY"
        content.body = body
        content.sound = UNNotificationSound(named: UNNotificationSoundName(emergencySoundFile))
        content.categoryIdentifier = category
        content.threadIdentifier = emergencyThread
        // Set in code only; iOS treats it as .active when the app is not allowed to use it.
        content.interruptionLevel = .timeSensitive
        return content
    }
}
