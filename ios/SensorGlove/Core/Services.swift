import Foundation

@MainActor protocol GloveLinkDelegate: AnyObject {
    func linkDidChangeState(_ state: LinkState)
    func linkDidReceiveState(_ data: Data)
    func linkDidReceiveEvent(_ data: Data)
    func linkDidReadInfo(_ info: String)
}

protocol GloveLink: AnyObject {
    var delegate: GloveLinkDelegate? { get set }
    var state: LinkState { get }
    func start()
    @discardableResult func send(_ command: GloveCommand) -> Bool
    func setLiveUpdates(_ enabled: Bool)
    func forgetDevice()
}

protocol GloveNotifying: AnyObject {
    func requestAuthorization()
    func registerCategories()
    func postMessage(_ entry: LogEntry)
    func startEmergencyAlerts(_ entry: LogEntry, repeatSeconds: Int)
    func stopEmergencyAlerts()
    func setAppActive(_ active: Bool, emergencyActive: Bool)
    func scheduleDisconnectAlert(after seconds: TimeInterval)
    func cancelDisconnectAlert()
    func postTest(emergency: Bool)
}
