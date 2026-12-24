import SwiftUI
import UIKit
import XCTest
@testable import SensorGlove

/// Renders the main screens with mock data for visual review (INTERFACES §4.2).
/// Skipped unless `SCREENSHOT_DIR` is set.
final class ScreenshotTests: XCTestCase {
    /// STATE vector: calibrated, index bent, gesture water, boot 0xBEEF, seq 2.
    private static let connectedState = "0113000135000c006a03ef02ed02efbe02000000"
    /// STATE vector: calibration GAP, 40 %.
    private static let calibratingState = "01010200002800000000ee020c03a5a505000000"
    /// STATE vector: idle, not calibrated.
    private static let uncalibratedState = "01000000000000000000ee020c03341200000000"
    /// STATE vector: calibrated, both bent, gesture both, hold 60 %.
    private static let bothState = "011b00033c0052038403ee020c03efbe02000000"
    private static let boot: UInt16 = 0xBEEF

    @MainActor func testRenderScreens() throws {
        let path = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"] ?? ""
        try XCTSkipIf(path.isEmpty, "SCREENSHOT_DIR not set")
        let folder = URL(fileURLWithPath: path, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

        let (model, link) = makeModel()
        connect(model, link)
        model.linkDidReceiveState(data(Self.connectedState))
        feedHistory(model)
        try render("live-connected", RootView(initialTab: .live).environmentObject(model), folder)
        try render("messages", RootView(initialTab: .messages).environmentObject(model), folder)
        try render("settings", RootView(initialTab: .settings).environmentObject(model), folder)

        change(.disconnected, model, link)
        try render("live-disconnected", RootView(initialTab: .live).environmentObject(model), folder)

        let extraStates = [("live-uncalibrated", Self.uncalibratedState), ("live-both", Self.bothState)]
        for (name, hex) in extraStates {
            let (extra, extraLink) = makeModel()
            connect(extra, extraLink)
            extra.linkDidReceiveState(data(hex))
            try render(name, RootView(initialTab: .live).environmentObject(extra), folder)
        }

        let (calibrating, calibrationLink) = makeModel()
        connect(calibrating, calibrationLink)
        calibrating.linkDidReceiveState(data(Self.calibratingState))
        try render("calibration", CalibrationView(mode: .full).environmentObject(calibrating), folder)

        let (alarmed, alarmLink) = makeModel()
        connect(alarmed, alarmLink)
        alarmed.linkDidReceiveEvent(Payload.event(code: 4, seq: 1, ageMs: 42_000))
        XCTAssertTrue(alarmed.emergencyActive)
        try render("alarm", RootView().environmentObject(alarmed), folder)
    }

    // MARK: - Fixtures

    @MainActor private func makeModel() -> (AppModel, MockLink) {
        let link = MockLink()
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("shot-\(UUID().uuidString).json")
        let defaults = UserDefaults(suiteName: "shot-\(UUID().uuidString)")!
        let model = AppModel(link: link, notifier: MockNotifier(),
                             log: MessageLogStore(fileURL: url),
                             settings: SettingsStore(defaults: defaults))
        return (model, link)
    }

    @MainActor private func change(_ state: LinkState, _ model: AppModel, _ link: MockLink) {
        link.state = state
        model.linkDidChangeState(state)
    }

    @MainActor private func connect(_ model: AppModel, _ link: MockLink) {
        change(.ready, model, link)
        model.linkDidReadInfo("SensorGlove fw=2.0.0 proto=1 wifi=0")
    }

    /// One event from yesterday, a finished emergency and two recent messages.
    @MainActor private func feedHistory(_ model: AppModel) {
        let events: [(code: UInt8, replay: Bool, ageMs: UInt32)] = [
            (3, true, 93_600_000),
            (4, true, 3_600_000),
            (5, true, 3_570_000),
            (2, false, 660_000),
            (1, false, 130_000)
        ]
        for (index, event) in events.enumerated() {
            model.linkDidReceiveEvent(Payload.event(code: event.code, seq: UInt32(index + 1),
                                                    bootId: Self.boot, replay: event.replay,
                                                    ageMs: event.ageMs))
        }
    }

    private func data(_ hex: String) -> Data {
        var bytes: [UInt8] = []
        var index = hex.startIndex
        while index < hex.endIndex {
            let next = hex.index(index, offsetBy: 2)
            bytes.append(UInt8(hex[index..<next], radix: 16) ?? 0)
            index = next
        }
        return Data(bytes)
    }

    // MARK: - Rendering

    @MainActor private func render<Screen: View>(_ name: String, _ screen: Screen, _ folder: URL) throws {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = try XCTUnwrap(scenes.first)
        let styles: [(suffix: String, style: UIUserInterfaceStyle)] = [("light", .light), ("dark", .dark)]

        for appearance in styles {
            let window = UIWindow(windowScene: scene)
            window.frame = scene.coordinateSpace.bounds
            window.windowLevel = UIWindow.Level(rawValue: UIWindow.Level.normal.rawValue + 1)
            window.overrideUserInterfaceStyle = appearance.style
            window.rootViewController = UIHostingController(rootView: screen)
            window.makeKeyAndVisible()
            RunLoop.current.run(until: Date().addingTimeInterval(1.0))

            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            let renderer = UIGraphicsImageRenderer(bounds: window.bounds, format: format)
            let image = renderer.image { _ in
                _ = window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
            }
            window.isHidden = true

            let jpeg = try XCTUnwrap(image.jpegData(compressionQuality: 0.6))
            let file = folder.appendingPathComponent("\(name)-\(appearance.suffix).jpg")
            try jpeg.write(to: file)
            let written = try Data(contentsOf: file)
            XCTAssertFalse(written.isEmpty, "\(file.lastPathComponent) is empty")
        }
    }
}
