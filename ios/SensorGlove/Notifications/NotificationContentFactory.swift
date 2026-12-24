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

    static let emergencyRepeatId = "glove.emg.r"
    /// Requests with a numbered id: the immediate one and 19 one-shot repeats.
    static let emergencyNumberedCount = 20
    /// The shortest interval iOS allows for a repeating trigger.
    static let emergencyRepeatInterval: TimeInterval = 60
    static let testDelay: TimeInterval = 3

    /// Every emergency id: `glove.emg.0` ... `glove.emg.19` and `glove.emg.r`.
    static var emergencyIds: [String] {
        (0..<emergencyNumberedCount).map { "\(emergencyIdPrefix)\($0)" } + [emergencyRepeatId]
    }

    static func message(_ entry: LogEntry) -> UNNotificationRequest {
        let body = entry.receivedLate ? entry.text + " (received late)" : entry.text
        return UNNotificationRequest(identifier: messageIdPrefix + entry.id.uuidString,
                                     content: messageContent(body: body),
                                     trigger: nil)
    }

    /// One request that fires at once and one that repeats every 60 s until it is removed.
    /// When `repeatSeconds` is 30, 19 one-shots at `60 * k - 30` seconds fill the gaps
    /// for about 19 minutes. Order: 0, 1...19, r. iOS keeps at most 64 pending requests.
    /// The text is fixed, so `entry` does not change the content.
    static func emergencyRequests(_ entry: LogEntry, repeatSeconds: Int) -> [UNNotificationRequest] {
        var requests = [emergencyRequest(id: "\(emergencyIdPrefix)0", trigger: nil)]
        if repeatSeconds == 30 {
            for k in 1..<emergencyNumberedCount {
                let delay = emergencyRepeatInterval * Double(k) - 30
                let trigger = UNTimeIntervalNotificationTrigger(timeInterval: delay, repeats: false)
                requests.append(emergencyRequest(id: "\(emergencyIdPrefix)\(k)", trigger: trigger))
            }
        }
        let repeating = UNTimeIntervalNotificationTrigger(timeInterval: emergencyRepeatInterval, repeats: true)
        requests.append(emergencyRequest(id: emergencyRepeatId, trigger: repeating))
        return requests
    }

    private static func emergencyRequest(id: String, trigger: UNNotificationTrigger?) -> UNNotificationRequest {
        let content = emergencyContent(body: "The wearer needs help now. Open to acknowledge.",
                                       category: emergencyCategory)
        return UNNotificationRequest(identifier: id, content: content, trigger: trigger)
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

    /// How to show a notification that arrives while the app is in the foreground.
    /// A real emergency is shown without its sound only while the in-app loop is playing.
    /// The app can be in the foreground but inactive (Control Centre, app switcher,
    /// system dialog), where the loop is stopped and the notification must sound.
    static func presentationOptions(identifier: String,
                                    alarmPlaying: Bool) -> UNNotificationPresentationOptions {
        if alarmPlaying && identifier.hasPrefix(emergencyIdPrefix) {
            return [.banner, .list]
        }
        return [.banner, .list, .sound]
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
