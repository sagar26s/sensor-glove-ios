import Foundation
import XCTest
@testable import SensorGlove

final class AppModelTests: XCTestCase {
    @MainActor private func makeModel() -> (AppModel, MockLink, MockNotifier) {
        let link = MockLink()
        let notifier = MockNotifier()
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("model-\(UUID().uuidString).json")
        let defaults = UserDefaults(suiteName: "test-\(UUID().uuidString)")!
        let model = AppModel(link: link, notifier: notifier,
                             log: MessageLogStore(fileURL: url),
                             settings: SettingsStore(defaults: defaults))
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
        XCTAssertEqual(link.sent, [.acknowledgeEmergency])
        model.linkDidReceiveState(Payload.state(emergency: true, lastSeq: 1))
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

    @MainActor func testScenePhaseIsIdempotent() {
        let (model, link, notifier) = makeModel()
        model.scenePhaseChanged(isActive: true)
        model.scenePhaseChanged(isActive: true)
        model.scenePhaseChanged(isActive: false)
        XCTAssertEqual(link.liveUpdates, [true, false])
        XCTAssertEqual(notifier.appActive.map { $0.active }, [true, false])
    }
}
