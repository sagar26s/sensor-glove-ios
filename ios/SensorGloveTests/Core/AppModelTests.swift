import Foundation
import XCTest
@testable import SensorGlove

final class AppModelTests: XCTestCase {
    private func tempDefaults() -> UserDefaults {
        UserDefaults(suiteName: "test-\(UUID().uuidString)")!
    }

    private func tempLogURL() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("model-\(UUID().uuidString).json")
    }

    @MainActor private func makeModel(defaults: UserDefaults? = nil,
                                      logURL: URL? = nil) -> (AppModel, MockLink, MockNotifier) {
        let link = MockLink()
        let notifier = MockNotifier()
        let model = AppModel(link: link, notifier: notifier,
                             log: MessageLogStore(fileURL: logURL ?? tempLogURL()),
                             settings: SettingsStore(defaults: defaults ?? tempDefaults()))
        return (model, link, notifier)
    }

    @MainActor private func change(_ state: LinkState, _ model: AppModel, _ link: MockLink) {
        link.state = state
        model.linkDidChangeState(state)
    }

    @MainActor func testMessagePostsNotification() {
        let (model, link, notifier) = makeModel()
        change(.ready, model, link)
        model.linkDidReceiveEvent(Payload.event(code: 1, seq: 1))
        XCTAssertEqual(notifier.messages.map { $0.text }, ["I need water"])
        XCTAssertEqual(model.lastMessage?.text, "I need water")
        XCTAssertEqual(model.log.entries.count, 1)
    }

    @MainActor func testOldReplayIsLoggedWithoutNotification() {
        let (model, link, notifier) = makeModel()
        change(.ready, model, link)
        model.linkDidReceiveEvent(Payload.event(code: 1, seq: 1, replay: true, ageMs: 600_001))
        XCTAssertTrue(notifier.messages.isEmpty)
        XCTAssertEqual(model.log.entries.first?.receivedLate, true)
    }

    @MainActor func testMessageAlertsOff() {
        let (model, link, notifier) = makeModel()
        model.settings.messageAlerts = false
        change(.ready, model, link)
        model.linkDidReceiveEvent(Payload.event(code: 2, seq: 1))
        XCTAssertTrue(notifier.messages.isEmpty)
        XCTAssertEqual(model.log.entries.count, 1)
    }

    @MainActor func testEmergencyEventStartsAlertsOnce() {
        let (model, link, notifier) = makeModel()
        change(.ready, model, link)
        model.linkDidReceiveEvent(Payload.event(code: 4, seq: 1))
        model.linkDidReceiveState(Payload.state(emergency: true, lastSeq: 1))
        model.linkDidReceiveState(Payload.state(emergency: true, lastSeq: 1))
        XCTAssertTrue(model.emergencyActive)
        XCTAssertEqual(notifier.emergencies.count, 1)
        XCTAssertEqual(model.emergencyEntry?.seq, 1)
    }

    // Extra case (b).
    @MainActor func testEmergencyUsesRepeatSetting() {
        let (model, link, notifier) = makeModel()
        model.settings.emergencyRepeatSeconds = 60
        change(.ready, model, link)
        model.linkDidReceiveEvent(Payload.event(code: 4, seq: 1))
        XCTAssertEqual(notifier.emergencies.first?.repeatSeconds, model.settings.emergencyRepeatSeconds)
        XCTAssertEqual(notifier.emergencies.first?.repeatSeconds, 60)
    }

    // Extra case (c).
    @MainActor func testStateRaisedAlarmIsNotLogged() {
        let (model, link, notifier) = makeModel()
        change(.ready, model, link)
        model.linkDidReceiveState(Payload.state(emergency: true))
        XCTAssertTrue(model.emergencyActive)
        XCTAssertEqual(notifier.emergencies.count, 1)
        XCTAssertEqual(model.emergencyEntry?.kind, .emergency)
        XCTAssertNil(model.emergencyEntry?.seq)
        XCTAssertTrue(model.log.entries.isEmpty)
    }

    @MainActor func testStateFlagClearStopsAlerts() {
        let (model, link, notifier) = makeModel()
        change(.ready, model, link)
        model.linkDidReceiveState(Payload.state())
        model.linkDidReceiveState(Payload.state(emergency: true))
        let stopsBefore = notifier.stopCount
        model.linkDidReceiveState(Payload.state())
        XCTAssertFalse(model.emergencyActive)
        XCTAssertNil(model.emergencyEntry)
        XCTAssertEqual(notifier.stopCount, stopsBefore + 1)
    }

    @MainActor func testAckEventStopsAlertsAndIsLogged() {
        let (model, link, notifier) = makeModel()
        change(.ready, model, link)
        model.linkDidReceiveEvent(Payload.event(code: 4, seq: 1))
        model.linkDidReceiveEvent(Payload.event(code: 5, seq: 2))
        XCTAssertFalse(model.emergencyActive)
        XCTAssertEqual(notifier.stopCount, 1)
        XCTAssertEqual(model.log.entries.filter { $0.kind == .acknowledged }.count, 1)
    }

    @MainActor func testAcknowledgeWhenReadySendsCommand() {
        let (model, link, notifier) = makeModel()
        change(.ready, model, link)
        model.linkDidReceiveEvent(Payload.event(code: 4, seq: 1))
        model.acknowledgeEmergency()
        XCTAssertFalse(model.emergencyActive)
        XCTAssertEqual(notifier.stopCount, 1)
        XCTAssertEqual(link.sent, [.acknowledgeEmergency])
    }

    @MainActor func testAcknowledgeWhileDisconnectedIsSentOnNextReady() {
        let (model, link, notifier) = makeModel()
        change(.ready, model, link)
        model.linkDidReceiveState(Payload.state(emergency: true, lastSeq: 1))
        link.sent = [] // drop the replay request made by the first STATE
        change(.disconnected, model, link)
        model.acknowledgeEmergency()
        XCTAssertTrue(link.sent.isEmpty)
        XCTAssertNil(model.lastError)
        change(.ready, model, link)
        XCTAssertTrue(link.sent.isEmpty)
        model.linkDidReceiveState(Payload.state(emergency: true, lastSeq: 1))
        XCTAssertEqual(link.sent, [.acknowledgeEmergency, .replay(afterSeq: 0)])
        XCTAssertFalse(model.emergencyActive)
        XCTAssertEqual(notifier.emergencies.count, 1)
    }

    // Extra case (a).
    @MainActor func testStateFlagSuppressedAfterAckUntilSeenClear() {
        let (model, link, notifier) = makeModel()
        change(.ready, model, link)
        model.linkDidReceiveState(Payload.state(emergency: true))
        model.acknowledgeEmergency()
        model.linkDidReceiveState(Payload.state(emergency: true))
        XCTAssertFalse(model.emergencyActive)
        model.linkDidReceiveState(Payload.state())
        model.linkDidReceiveState(Payload.state(emergency: true))
        XCTAssertTrue(model.emergencyActive)
        XCTAssertEqual(notifier.emergencies.count, 2)
    }

    @MainActor func testNewEmergencyAfterAckRaisesAgain() {
        let (model, link, notifier) = makeModel()
        change(.ready, model, link)
        model.linkDidReceiveEvent(Payload.event(code: 4, seq: 1))
        model.acknowledgeEmergency()
        model.linkDidReceiveEvent(Payload.event(code: 4, seq: 2))
        XCTAssertTrue(model.emergencyActive)
        XCTAssertEqual(notifier.emergencies.count, 2)
    }

    @MainActor func testAcknowledgedEmergencyReplayDoesNotRaise() {
        let (model, link, notifier) = makeModel()
        change(.ready, model, link)
        model.linkDidReceiveState(Payload.state(emergency: true, lastSeq: 1))
        model.acknowledgeEmergency()
        model.linkDidReceiveEvent(Payload.event(code: 4, seq: 1, replay: true, ageMs: 2_000))
        XCTAssertFalse(model.emergencyActive)
        XCTAssertEqual(notifier.emergencies.count, 1)
        XCTAssertEqual(model.log.entries.count, 1)
    }

    @MainActor func testDisconnectAlertScheduledAndCancelled() {
        let (model, link, notifier) = makeModel()
        change(.ready, model, link)
        let cancelsBefore = notifier.cancelDisconnectCount
        change(.disconnected, model, link)
        XCTAssertEqual(notifier.scheduledDisconnects, [30])
        change(.ready, model, link)
        XCTAssertEqual(notifier.cancelDisconnectCount, cancelsBefore + 1)
    }

    @MainActor func testCommandsWhenNotReadySetError() {
        let (model, link, _) = makeModel()
        model.calibrateFull()
        XCTAssertEqual(model.lastError, "Glove not connected")
        XCTAssertTrue(link.sent.isEmpty)
    }

    // Extra case (d).
    @MainActor func testClearError() {
        let (model, _, _) = makeModel()
        model.reZero()
        XCTAssertNotNil(model.lastError)
        model.clearError()
        XCTAssertNil(model.lastError)
    }

    @MainActor func testFirstStateRequestsReplayAndLogsRingLoss() {
        let (model, link, _) = makeModel()
        change(.ready, model, link)
        model.linkDidReceiveState(Payload.state(lastSeq: 25))
        model.linkDidReceiveState(Payload.state(lastSeq: 25))
        XCTAssertEqual(link.sent, [.replay(afterSeq: 5)])
        XCTAssertEqual(model.log.entries.map { $0.text },
                       ["5 message(s) were missed while disconnected"])
        XCTAssertEqual(model.settings.processorHighestContiguous, 5)
    }

    /// Alarm raised by STATE, link lost, then acknowledged: the ACK is stored.
    @MainActor private func makeStoredAck() -> (AppModel, MockLink, MockNotifier) {
        let (model, link, notifier) = makeModel()
        change(.ready, model, link)
        model.linkDidReceiveState(Payload.state(emergency: true, lastSeq: 1))
        change(.disconnected, model, link)
        model.acknowledgeEmergency()
        link.sent = []
        change(.ready, model, link)
        return (model, link, notifier)
    }

    @MainActor func testStoredAckIsNotSentWhenGloveHasNewerEvent() {
        let (model, link, notifier) = makeStoredAck()
        model.linkDidReceiveState(Payload.state(emergency: true, lastSeq: 2))
        XCTAssertFalse(link.sent.contains(.acknowledgeEmergency))
        XCTAssertTrue(model.emergencyActive)
        XCTAssertEqual(notifier.emergencies.count, 2)
    }

    @MainActor func testStoredAckIsNotSentAfterGloveReboot() {
        let (model, link, notifier) = makeStoredAck()
        model.linkDidReceiveState(Payload.state(emergency: true, bootId: 8, lastSeq: 1))
        XCTAssertFalse(link.sent.contains(.acknowledgeEmergency))
        XCTAssertTrue(model.emergencyActive)
        XCTAssertEqual(notifier.emergencies.count, 2)
    }

    @MainActor func testAckLostBeforeDisconnectIsSentAgain() {
        let (model, link, notifier) = makeModel()
        change(.ready, model, link)
        model.linkDidReceiveState(Payload.state(emergency: true, lastSeq: 1))
        model.acknowledgeEmergency()
        change(.disconnected, model, link)
        link.sent = []
        change(.ready, model, link)
        model.linkDidReceiveState(Payload.state(emergency: true, lastSeq: 1))
        XCTAssertEqual(link.sent, [.acknowledgeEmergency, .replay(afterSeq: 0)])
        XCTAssertFalse(model.emergencyActive)
        XCTAssertEqual(notifier.emergencies.count, 1)
    }

    @MainActor func testSecondEmergencyAlertsAgain() {
        let (model, link, notifier) = makeModel()
        change(.ready, model, link)
        model.linkDidReceiveEvent(Payload.event(code: 4, seq: 1))
        model.linkDidReceiveEvent(Payload.event(code: 4, seq: 2))
        XCTAssertEqual(notifier.emergencies.count, 2)
        XCTAssertEqual(model.emergencyEntry?.seq, 2)
    }

    @MainActor func testEventAfterStateIsTheSameEmergency() {
        let (model, link, notifier) = makeModel()
        change(.ready, model, link)
        model.linkDidReceiveState(Payload.state(emergency: true, lastSeq: 1))
        model.linkDidReceiveEvent(Payload.event(code: 4, seq: 1))
        XCTAssertEqual(notifier.emergencies.count, 1)
        XCTAssertEqual(model.emergencyEntry?.seq, 1)
    }

    @MainActor func testReplayedOlderAckKeepsNewerAlarm() {
        let (model, link, notifier) = makeModel()
        change(.ready, model, link)
        model.linkDidReceiveState(Payload.state(emergency: true, lastSeq: 3))
        model.linkDidReceiveEvent(Payload.event(code: 4, seq: 1, replay: true, ageMs: 2_000))
        model.linkDidReceiveEvent(Payload.event(code: 5, seq: 2, replay: true, ageMs: 1_000))
        model.linkDidReceiveEvent(Payload.event(code: 4, seq: 3, replay: true, ageMs: 700_000))
        XCTAssertTrue(model.emergencyActive)
        XCTAssertEqual(notifier.emergencies.count, 1)
    }

    @MainActor func testEmergencyEndedBeforeReconnectIsOnlyAMessage() {
        let (model, link, notifier) = makeModel()
        change(.ready, model, link)
        model.linkDidReceiveState(Payload.state(lastSeq: 2))
        model.linkDidReceiveEvent(Payload.event(code: 4, seq: 1, replay: true, ageMs: 2_000))
        model.linkDidReceiveEvent(Payload.event(code: 5, seq: 2, replay: true, ageMs: 1_000))
        XCTAssertFalse(model.emergencyActive)
        XCTAssertTrue(notifier.emergencies.isEmpty)
        XCTAssertEqual(notifier.messages.count, 1)
        XCTAssertEqual(model.log.entries.count, 2)
    }

    @MainActor func testGloveRebootDoesNotClearAlarm() {
        let (model, link, _) = makeModel()
        change(.ready, model, link)
        model.linkDidReceiveEvent(Payload.event(code: 4, seq: 1))
        model.linkDidReceiveState(Payload.state(bootId: 8))
        XCTAssertTrue(model.emergencyActive)
    }

    @MainActor func testAlarmSurvivesRelaunchUntilCleared() {
        let defaults = tempDefaults()
        let (first, firstLink, _) = makeModel(defaults: defaults)
        change(.ready, first, firstLink)
        first.linkDidReceiveEvent(Payload.event(code: 4, seq: 1))

        let (second, secondLink, notifier) = makeModel(defaults: defaults)
        XCTAssertTrue(second.emergencyActive)
        XCTAssertEqual(second.emergencyEntry?.id, first.emergencyEntry?.id)
        XCTAssertTrue(notifier.emergencies.isEmpty)
        change(.ready, second, secondLink)
        second.linkDidReceiveState(Payload.state(lastSeq: 1))
        XCTAssertFalse(second.emergencyActive)

        let (third, _, _) = makeModel(defaults: defaults)
        XCTAssertFalse(third.emergencyActive)
        XCTAssertNil(third.emergencyEntry)
    }

    @MainActor func testStaleClearStateDoesNotStopAlarm() {
        let (model, link, _) = makeModel()
        change(.ready, model, link)
        model.linkDidReceiveEvent(Payload.event(code: 4, seq: 5))
        model.linkDidReceiveState(Payload.state(lastSeq: 4))
        XCTAssertTrue(model.emergencyActive)
        model.linkDidReceiveState(Payload.state(lastSeq: 5))
        XCTAssertFalse(model.emergencyActive)
    }

    @MainActor func testRestoredStateRaisedAlarmIgnoresOlderReplayedAck() {
        let defaults = tempDefaults()
        let (first, firstLink, _) = makeModel(defaults: defaults)
        change(.ready, first, firstLink)
        first.linkDidReceiveState(Payload.state(emergency: true, lastSeq: 3))

        let (second, secondLink, _) = makeModel(defaults: defaults)
        XCTAssertTrue(second.emergencyActive)
        change(.ready, second, secondLink)
        second.linkDidReceiveState(Payload.state(emergency: true, lastSeq: 3))
        second.linkDidReceiveEvent(Payload.event(code: 5, seq: 2, replay: true, ageMs: 1_000))
        XCTAssertTrue(second.emergencyActive)
        XCTAssertEqual(second.log.entries.first?.kind, .acknowledged)
    }

    /// TEST_REPORT S1: emergency 1, link lost, ACK 2 at the glove, emergency 3, late reconnect.
    @MainActor func testOldReplayedAckKeepsLiveEmergencyAfterLongDisconnect() {
        let (model, link, notifier) = makeModel()
        change(.ready, model, link)
        model.linkDidReceiveEvent(Payload.event(code: 4, seq: 1))
        change(.disconnected, model, link)
        change(.ready, model, link)
        model.linkDidReceiveState(Payload.state(emergency: true, lastSeq: 3))
        model.linkDidReceiveEvent(Payload.event(code: 5, seq: 2, replay: true, ageMs: 800_000))
        model.linkDidReceiveEvent(Payload.event(code: 4, seq: 3, replay: true, ageMs: 700_000))
        XCTAssertTrue(model.emergencyActive)
        XCTAssertEqual(notifier.stopCount, 0)
        XCTAssertEqual(notifier.emergencies.count, 1)
    }

    /// The same order, but iOS ended the app during the disconnect (rule 9).
    @MainActor func testOldReplayedAckKeepsRestoredAlarm() {
        let defaults = tempDefaults()
        let (first, firstLink, _) = makeModel(defaults: defaults)
        change(.ready, first, firstLink)
        first.linkDidReceiveEvent(Payload.event(code: 4, seq: 1))

        let (second, secondLink, notifier) = makeModel(defaults: defaults)
        change(.ready, second, secondLink)
        second.linkDidReceiveState(Payload.state(emergency: true, lastSeq: 3))
        second.linkDidReceiveEvent(Payload.event(code: 5, seq: 2, replay: true, ageMs: 800_000))
        second.linkDidReceiveEvent(Payload.event(code: 4, seq: 3, replay: true, ageMs: 700_000))
        XCTAssertTrue(second.emergencyActive)
        XCTAssertEqual(notifier.stopCount, 0)
    }

    @MainActor func testEmergencyOnRebootedGloveRaisesNewAlarm() {
        let (model, link, notifier) = makeModel()
        change(.ready, model, link)
        model.linkDidReceiveEvent(Payload.event(code: 4, seq: 1))
        change(.disconnected, model, link)
        change(.ready, model, link)
        model.linkDidReceiveState(Payload.state(emergency: true, bootId: 8, lastSeq: 3))
        XCTAssertEqual(notifier.emergencies.count, 2)
        XCTAssertEqual(model.emergencyEntry?.bootId, 8)
        model.linkDidReceiveEvent(Payload.event(code: 5, seq: 2, bootId: 8, replay: true, ageMs: 800_000))
        XCTAssertTrue(model.emergencyActive)
    }

    @MainActor func testBluetoothOffSchedulesDisconnectAlertButForgetDoesNot() {
        let (model, link, notifier) = makeModel()
        change(.ready, model, link)
        change(.scanning, model, link)
        XCTAssertTrue(notifier.scheduledDisconnects.isEmpty)
        change(.ready, model, link)
        change(.poweredOff, model, link)
        XCTAssertEqual(notifier.scheduledDisconnects, [30])
    }

    @MainActor func testLastMessageIsRestoredFromLog() {
        let url = tempLogURL()
        let (first, link, _) = makeModel(logURL: url)
        change(.ready, first, link)
        first.linkDidReceiveEvent(Payload.event(code: 1, seq: 1))

        let (second, _, _) = makeModel(logURL: url)
        XCTAssertEqual(second.lastMessage?.id, first.lastMessage?.id)
        XCTAssertEqual(second.lastMessage?.text, "I need water")
    }

    @MainActor func testScenePhaseIsIdempotent() {
        let (model, link, notifier) = makeModel()
        model.scenePhaseChanged(isActive: true)
        model.scenePhaseChanged(isActive: true)
        model.scenePhaseChanged(isActive: false)
        XCTAssertEqual(link.liveUpdates, [true, false])
        XCTAssertEqual(notifier.appActive.map { $0.active }, [true, false])
    }
}
