import Foundation
import Combine
import UIKit

/// The single object the UI and the AppDelegate talk to (INTERFACES §3.4).
@MainActor final class AppModel: ObservableObject, GloveLinkDelegate {
    static let shared = AppModel(
        link: GloveBLEManager(),
        notifier: NotificationManager.shared,
        log: MessageLogStore(),
        settings: SettingsStore()
    )

    @Published private(set) var linkState: LinkState
    @Published private(set) var glove: GloveState? = nil
    @Published private(set) var emergencyActive: Bool = false
    @Published private(set) var emergencyEntry: LogEntry? = nil
    @Published private(set) var lastMessage: LogEntry? = nil
    @Published private(set) var firmwareInfo: String? = nil
    @Published private(set) var lastError: String? = nil

    let log: MessageLogStore
    let settings: SettingsStore

    /// Events older than this are logged without a notification or alarm.
    private static let freshAgeMs: UInt32 = 600_000

    private let link: GloveLink
    private let notifier: GloveNotifying
    private var processor: EventProcessor
    private var awaitingFirstState = false
    private var pendingAck = false
    private var suppressStateEmergency = false
    private var lastSeenState: GloveState?
    /// Newest event the user's last acknowledge covers; an older EMERGENCY must not re-raise.
    private var acknowledgedThrough: (bootId: UInt16, seq: UInt32)?
    /// Newest event the running alarm already stands for; nil when unknown or no alarm runs.
    private var alarmCovers: (bootId: UInt16, seq: UInt32)?
    private var isAppActive: Bool?

    init(link: GloveLink, notifier: GloveNotifying, log: MessageLogStore, settings: SettingsStore) {
        self.link = link
        self.notifier = notifier
        self.log = log
        self.settings = settings
        self.processor = EventProcessor(
            bootId: settings.processorBootId,
            highestContiguous: settings.processorHighestContiguous
        )
        self.linkState = link.state
        link.delegate = self

        lastMessage = log.entries.first { $0.kind == .message || $0.kind == .emergency }
        // No notifier calls here: the scheduled repeats are still in iOS.
        if let saved = settings.activeEmergency {
            emergencyEntry = saved
            emergencyActive = true
            if let bootId = saved.bootId, let seq = saved.seq {
                alarmCovers = (bootId: bootId, seq: seq)
            }
        }
    }

    // MARK: - Actions

    func start() {
        guard ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil else { return }
        notifier.registerCategories()
        notifier.requestAuthorization()
        // Relaunched by Bluetooth restoration: no screen, so no 10 Hz STATE stream.
        if UIApplication.shared.applicationState == .background && isAppActive != true {
            link.setLiveUpdates(false)
        }
        link.start()
    }

    func calibrateFull() {
        sendIfReady(.calibrateFull)
    }

    func reZero() {
        sendIfReady(.reZero)
    }

    func acknowledgeEmergency() {
        rememberAcknowledged()
        suppressStateEmergency = true
        notifier.stopEmergencyAlerts()
        emergencyActive = false
        setEmergencyEntry(nil)
        alarmCovers = nil
        if linkState == .ready && link.send(.acknowledgeEmergency) {
            pendingAck = false
        } else {
            pendingAck = true
        }
    }

    func forgetGlove() {
        link.forgetDevice()
        notifier.cancelDisconnectAlert()
        glove = nil
        firmwareInfo = nil
    }

    func scenePhaseChanged(isActive: Bool) {
        guard isAppActive != isActive else { return }
        isAppActive = isActive
        link.setLiveUpdates(isActive)
        notifier.setAppActive(isActive, emergencyActive: emergencyActive)
    }

    func clearError() {
        lastError = nil
    }

    // MARK: - GloveLinkDelegate

    func linkDidChangeState(_ state: LinkState) {
        let previous = linkState
        linkState = state

        if state == .ready && previous != .ready {
            glove = nil
            awaitingFirstState = true
            notifier.cancelDisconnectAlert()
        } else if previous == .ready && state != .ready && state != .scanning && settings.disconnectAlert {
            notifier.scheduleDisconnectAlert(after: 30)
        }
    }

    func linkDidReceiveState(_ data: Data) {
        guard let state = try? GloveProtocol.decodeState(data) else { return }
        glove = state
        lastSeenState = state

        let isFirst = awaitingFirstState && linkState == .ready
        if isFirst {
            awaitingFirstState = false
            // Before the replay request and before this STATE can raise the alarm.
            settleAcknowledge(with: state)
            synchronize(with: state)
        }

        if state.emergencyActive {
            if !emergencyActive {
                if !suppressStateEmergency {
                    raiseEmergency(from: state)
                }
            } else if isFirst, let alarmBoot = emergencyEntry?.bootId, alarmBoot != state.bootId {
                // The glove rebooted and has a new emergency: alert for it.
                raiseEmergency(from: state)
            } else if isFirst || alarmCovers == nil, emergencyEntry?.bootId == state.bootId {
                // The running alarm now stands for everything the glove has logged so far,
                // so that a replayed older ACK cannot stop it.
                cover(through: state)
            }
        } else {
            suppressStateEmergency = false
            if emergencyActive {
                if endsAlarm(state) {
                    clearEmergency()
                }
            } else if isFirst {
                // Repeats scheduled by an earlier app process may still be pending.
                notifier.stopEmergencyAlerts()
            }
        }
    }

    func linkDidReceiveEvent(_ data: Data) {
        guard let event = try? GloveProtocol.decodeEvent(data) else { return }
        let now = Date()
        let result = processor.accept(event, now: now)
        if result.accepted {
            handle(event, now: now)
        }
        saveProcessorState()
        if let afterSeq = result.replayRequest, linkState == .ready {
            link.send(.replay(afterSeq: afterSeq))
        }
    }

    func linkDidReadInfo(_ info: String) {
        firmwareInfo = info
    }

    // MARK: - Private

    private func sendIfReady(_ command: GloveCommand) {
        guard linkState == .ready, link.send(command) else {
            lastError = "Glove not connected"
            return
        }
    }

    /// D21: a stored or unconfirmed ACK is sent only if it still targets the glove's emergency.
    private func settleAcknowledge(with state: GloveState) {
        guard pendingAck || suppressStateEmergency else { return }
        pendingAck = false
        guard state.emergencyActive else {
            suppressStateEmergency = false
            return
        }
        if let mark = acknowledgedThrough,
           mark.bootId == state.bootId, state.lastEventSeq <= mark.seq {
            suppressStateEmergency = true
            link.send(.acknowledgeEmergency)
        } else {
            suppressStateEmergency = false
        }
    }

    private func synchronize(with state: GloveState) {
        let result = processor.onFirstState(state)
        if result.missed > 0 {
            log.append(LogEntry(
                id: UUID(),
                date: Date(),
                kind: .system,
                code: nil,
                text: "\(result.missed) message(s) were missed while disconnected",
                bootId: state.bootId,
                seq: nil,
                receivedLate: false
            ))
        }
        saveProcessorState()
        if let afterSeq = result.replayAfter {
            link.send(.replay(afterSeq: afterSeq))
        }
    }

    private func handle(_ event: GloveEvent, now: Date) {
        let kind: LogKind
        switch event.kind {
        case .some(.emergency):
            kind = .emergency
        case .some(.emergencyAck):
            kind = .acknowledged
        case .some(.water), .some(.washroom), .some(.pain), nil:
            kind = .message
        }

        let entry = LogEntry(
            id: UUID(),
            date: now.addingTimeInterval(-Double(event.ageMs) / 1000.0),
            kind: kind,
            code: event.code,
            text: event.text,
            bootId: event.bootId,
            seq: event.seq,
            receivedLate: event.replay
        )
        log.append(entry)

        if kind == .message || kind == .emergency {
            if let current = lastMessage, current.date > entry.date {
                // A late replay: keep the newer message on screen.
            } else {
                lastMessage = entry
            }
        }

        let fresh = event.ageMs <= AppModel.freshAgeMs
        switch kind {
        case .message:
            if fresh && settings.messageAlerts {
                notifier.postMessage(entry)
            }
        case .emergency:
            guard fresh, !isAlreadyAcknowledged(event) else { break }
            if endedBeforeSync(event) {
                notifier.postMessage(entry)
                break
            }
            suppressStateEmergency = false
            pendingAck = false
            if emergencyActive, let covered = alarmCovers,
               covered.bootId == event.bootId, event.seq <= covered.seq {
                // The same emergency: no new alert, but keep the real entry.
                if (emergencyEntry?.seq ?? 0) < event.seq {
                    setEmergencyEntry(entry)
                }
            } else {
                raiseEmergency(entry, covers: (bootId: event.bootId, seq: event.seq))
            }
        case .acknowledged:
            // An ACK of an older emergency must not stop the running alarm.
            if emergencyActive, let covered = alarmCovers,
               covered.bootId == event.bootId, event.seq <= covered.seq {
                break
            }
            if emergencyActive {
                clearEmergency()
            } else {
                // Repeats scheduled by an earlier app process may still be pending.
                notifier.stopEmergencyAlerts()
            }
        case .system:
            break
        }
    }

    /// A replayed emergency that the glove had already ended when we reconnected.
    private func endedBeforeSync(_ event: GloveEvent) -> Bool {
        guard event.replay, let state = lastSeenState, state.bootId == event.bootId else { return false }
        return !state.emergencyActive && state.lastEventSeq >= event.seq
    }

    /// Raises the alarm from the STATE flag alone, with a synthesized entry that is not logged.
    private func raiseEmergency(from state: GloveState) {
        let entry = LogEntry(
            id: UUID(),
            date: Date(),
            kind: .emergency,
            code: EventKind.emergency.rawValue,
            text: EventKind.emergency.text,
            bootId: state.bootId,
            seq: nil,
            receivedLate: false
        )
        raiseEmergency(entry, covers: (bootId: state.bootId, seq: state.lastEventSeq))
    }

    /// Moves the alarm's coverage up to the STATE's newest event, never down (the read may be stale).
    private func cover(through state: GloveState) {
        var seq = state.lastEventSeq
        if let covered = alarmCovers, covered.bootId == state.bootId {
            seq = max(seq, covered.seq)
        }
        alarmCovers = (bootId: state.bootId, seq: seq)
    }

    /// A rebooted glove, or a STATE read taken before the alarm's event, must not stop the alarm.
    private func endsAlarm(_ state: GloveState) -> Bool {
        if let alarmBoot = emergencyEntry?.bootId, alarmBoot != state.bootId { return false }
        if let covered = alarmCovers, covered.bootId == state.bootId,
           state.lastEventSeq < covered.seq { return false }
        return true
    }

    private func setEmergencyEntry(_ entry: LogEntry?) {
        emergencyEntry = entry
        settings.activeEmergency = entry
    }

    /// Also used for a new emergency while one is running: it restarts the alert series.
    private func raiseEmergency(_ entry: LogEntry, covers: (bootId: UInt16, seq: UInt32)) {
        alarmCovers = covers
        setEmergencyEntry(entry)
        emergencyActive = true
        notifier.startEmergencyAlerts(entry, repeatSeconds: settings.emergencyRepeatSeconds)
    }

    private func clearEmergency() {
        emergencyActive = false
        setEmergencyEntry(nil)
        alarmCovers = nil
        notifier.stopEmergencyAlerts()
    }

    private func rememberAcknowledged() {
        guard let bootId = emergencyEntry?.bootId ?? lastSeenState?.bootId ?? processor.bootId else { return }
        var seq: UInt32 = 0
        if let state = lastSeenState, state.bootId == bootId {
            seq = max(seq, state.lastEventSeq)
        }
        if processor.bootId == bootId {
            seq = max(seq, processor.highestContiguous)
        }
        if let entry = emergencyEntry, entry.bootId == bootId {
            seq = max(seq, entry.seq ?? 0)
        }
        acknowledgedThrough = (bootId: bootId, seq: seq)
    }

    private func isAlreadyAcknowledged(_ event: GloveEvent) -> Bool {
        guard let mark = acknowledgedThrough else { return false }
        return mark.bootId == event.bootId && event.seq <= mark.seq
    }

    private func saveProcessorState() {
        if settings.processorBootId != processor.bootId {
            settings.processorBootId = processor.bootId
        }
        if settings.processorHighestContiguous != processor.highestContiguous {
            settings.processorHighestContiguous = processor.highestContiguous
        }
    }
}
