import Foundation
import UserNotifications

/// Posts the app's local notifications and answers the notification centre.
/// Not actor-isolated: reach `AppModel` only through a `@MainActor` task.
final class NotificationManager: NSObject, GloveNotifying, UNUserNotificationCenterDelegate {
    static let shared = NotificationManager()

    private var appActive = false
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
        // Calling this again restarts the series: a request with the same identifier
        // replaces the pending one and alerts again.
        let requests = NotificationContentFactory.emergencyRequests(entry, repeatSeconds: repeatSeconds)
        // Drop only the ids this series does not reuse (30 s mode changed to 60 s).
        // Removal is asynchronous, so it must not cover ids that are added below.
        let used = Set(requests.map { $0.identifier })
        let unused = NotificationContentFactory.emergencyIds.filter { !used.contains($0) }
        center.removePendingNotificationRequests(withIdentifiers: unused)
        for request in requests {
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
        let identifier = notification.request.identifier
        // The alarm player belongs to the main thread. Hopping there also means a start()
        // made together with this notification has finished before the player is asked.
        Task { @MainActor in
            completionHandler(NotificationContentFactory.presentationOptions(identifier: identifier,
                                                                            alarmPlaying: self.alarm.isPlaying))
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
