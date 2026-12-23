import Foundation
import UserNotifications

/// Posts the app's local notifications and answers the notification centre.
/// Not actor-isolated: reach `AppModel` only through a `@MainActor` task.
final class NotificationManager: NSObject, GloveNotifying, UNUserNotificationCenterDelegate {
    static let shared = NotificationManager()

    private var appActive = false
    private var emergencyActive = false
    private let alarm = AlarmSoundPlayer()

    private var center: UNUserNotificationCenter {
        UNUserNotificationCenter.current()
    }

    /// No side effects: nothing is requested or registered here.
    override init() {
        super.init()
    }

    func requestAuthorization() {
        center.requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
    }

    func registerCategories() {
        let acknowledge = UNNotificationAction(identifier: NotificationContentFactory.acknowledgeAction,
                                               title: "Acknowledge",
                                               options: [.foreground])
        let message = UNNotificationCategory(identifier: NotificationContentFactory.messageCategory,
                                             actions: [],
                                             intentIdentifiers: [],
                                             options: [])
        let emergency = UNNotificationCategory(identifier: NotificationContentFactory.emergencyCategory,
                                               actions: [acknowledge],
                                               intentIdentifiers: [],
                                               options: [])
        let status = UNNotificationCategory(identifier: NotificationContentFactory.statusCategory,
                                            actions: [],
                                            intentIdentifiers: [],
                                            options: [])
        center.setNotificationCategories([message, emergency, status])
    }

    func postMessage(_ entry: LogEntry) {
        add(NotificationContentFactory.message(entry))
    }

    func startEmergencyAlerts(_ entry: LogEntry, repeatSeconds: Int) {
        if emergencyActive { return }
        emergencyActive = true
        for request in NotificationContentFactory.emergencyRequests(entry, repeatSeconds: repeatSeconds) {
            add(request)
        }
        if appActive { alarm.start() }
    }

    func stopEmergencyAlerts() {
        // Always remove: requests from an earlier launch may still be scheduled.
        let ids = NotificationContentFactory.emergencyIds
        center.removePendingNotificationRequests(withIdentifiers: ids)
        center.removeDeliveredNotifications(withIdentifiers: ids)
        alarm.stop()
        emergencyActive = false
    }

    func setAppActive(_ active: Bool, emergencyActive: Bool) {
        appActive = active
        if active && emergencyActive {
            alarm.start()
        } else {
            alarm.stop()
        }
    }

    func scheduleDisconnectAlert(after seconds: TimeInterval) {
        add(NotificationContentFactory.disconnect(after: seconds))
    }

    func cancelDisconnectAlert() {
        let ids = [NotificationContentFactory.disconnectId]
        center.removePendingNotificationRequests(withIdentifiers: ids)
        center.removeDeliveredNotifications(withIdentifiers: ids)
    }

    func postTest(emergency: Bool) {
        add(NotificationContentFactory.test(emergency: emergency))
    }

    private func add(_ request: UNNotificationRequest) {
        center.add(request, withCompletionHandler: nil)
    }

    // MARK: - UNUserNotificationCenterDelegate

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        // The in-app loop is the sound for a real emergency.
        if notification.request.identifier.hasPrefix(NotificationContentFactory.emergencyIdPrefix) {
            completionHandler([.banner, .list])
        } else {
            completionHandler([.banner, .list, .sound])
        }
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        if response.actionIdentifier == NotificationContentFactory.acknowledgeAction {
            Task { @MainActor in
                AppModel.shared.acknowledgeEmergency()
                completionHandler()
            }
        } else {
            completionHandler()
        }
    }
}
