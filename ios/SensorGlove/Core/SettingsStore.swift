import Foundation
import Combine

final class SettingsStore: ObservableObject {
    private enum Key {
        static let messageAlerts = "settings.messageAlerts"
        static let disconnectAlert = "settings.disconnectAlert"
        static let emergencyRepeatSeconds = "settings.emergencyRepeatSeconds"
        static let processorBootId = "processor.bootId"
        static let processorHighestContiguous = "processor.highestContiguous"
        static let activeEmergency = "emergency.active"
    }

    private let defaults: UserDefaults

    @Published var messageAlerts: Bool {
        didSet { defaults.set(messageAlerts, forKey: Key.messageAlerts) }
    }

    @Published var disconnectAlert: Bool {
        didSet { defaults.set(disconnectAlert, forKey: Key.disconnectAlert) }
    }

    /// Allowed values: 30 or 60. Anything else becomes 30.
    @Published var emergencyRepeatSeconds: Int {
        didSet {
            if emergencyRepeatSeconds != 30 && emergencyRepeatSeconds != 60 {
                emergencyRepeatSeconds = 30
            }
            defaults.set(emergencyRepeatSeconds, forKey: Key.emergencyRepeatSeconds)
        }
    }

    @Published var processorBootId: UInt16? {
        didSet {
            if let value = processorBootId {
                defaults.set(Int(value), forKey: Key.processorBootId)
            } else {
                defaults.removeObject(forKey: Key.processorBootId)
            }
        }
    }

    @Published var processorHighestContiguous: UInt32 {
        didSet { defaults.set(Int(processorHighestContiguous), forKey: Key.processorHighestContiguous) }
    }

    /// The unacknowledged emergency, so the alarm survives an app relaunch.
    var activeEmergency: LogEntry? {
        get {
            guard let data = defaults.data(forKey: Key.activeEmergency) else { return nil }
            return try? JSONDecoder().decode(LogEntry.self, from: data)
        }
        set {
            if let entry = newValue, let data = try? JSONEncoder().encode(entry) {
                defaults.set(data, forKey: Key.activeEmergency)
            } else {
                defaults.removeObject(forKey: Key.activeEmergency)
            }
        }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.messageAlerts = defaults.object(forKey: Key.messageAlerts) as? Bool ?? true
        self.disconnectAlert = defaults.object(forKey: Key.disconnectAlert) as? Bool ?? true
        let repeatSeconds = defaults.integer(forKey: Key.emergencyRepeatSeconds)
        self.emergencyRepeatSeconds = repeatSeconds == 60 ? 60 : 30
        self.processorHighestContiguous =
            UInt32(exactly: defaults.integer(forKey: Key.processorHighestContiguous)) ?? 0
        // Optional wrapped property: assigned last, after every other stored property.
        let storedBootId = defaults.object(forKey: Key.processorBootId) as? Int
        self.processorBootId = storedBootId.flatMap { UInt16(exactly: $0) }
    }

    func clearProcessorState() {
        processorBootId = nil
        processorHighestContiguous = 0
    }
}
