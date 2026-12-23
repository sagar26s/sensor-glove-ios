import UIKit
import UserNotifications

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = NotificationManager.shared
        // Creating AppModel.shared here also creates the CBCentralManager in time for state restoration.
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil { AppModel.shared.start() }
        return true
    }
}
