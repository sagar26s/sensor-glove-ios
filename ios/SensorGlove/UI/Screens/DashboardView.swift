import SwiftUI
import UIKit

struct DashboardView: View {
  @EnvironmentObject var model: AppModel
  @Binding var calibration: CalibrationMode?

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: Space.l) {
        linkPill
        bluetoothBanner
        statusCard
        fingersCard
        lastMessageCard
        actions
      }
      .padding(Space.l)
    }
    .background(Palette.background.ignoresSafeArea())
    .navigationTitle("Glove")
  }

  private var isReady: Bool {
    model.linkState == .ready
  }

  // MARK: Link

  private var linkPill: some View {
    StatusPill(text: model.linkState.label, color: linkColor, systemImage: linkSymbol)
  }

  private var linkColor: Color {
    switch model.linkState {
    case .ready: return Palette.success
    case .scanning, .connecting, .disconnected: return Palette.warning
    case .unsupported, .unauthorized, .poweredOff: return Palette.danger
    case .idle: return Color.secondary
    }
  }

  private var linkSymbol: String {
    switch model.linkState {
    case .ready: return "checkmark.circle.fill"
    case .scanning, .connecting, .disconnected: return "arrow.triangle.2.circlepath"
    case .unsupported, .unauthorized, .poweredOff: return "exclamationmark.circle.fill"
    case .idle: return "circle.dashed"
    }
  }

  @ViewBuilder private var bluetoothBanner: some View {
    if model.linkState == .poweredOff {
      banner(title: "Bluetooth is off",
             detail: "Turn Bluetooth on in Settings or Control Centre. Messages cannot arrive until then.",
             showSettings: false)
    } else if model.linkState == .unauthorized {
      banner(title: "Bluetooth permission needed",
             detail: "Allow Bluetooth for SensorGlove so it can receive messages from the glove.",
             showSettings: true)
    }
  }

  private func banner(title: String, detail: String, showSettings: Bool) -> some View {
    Card {
      VStack(alignment: .leading, spacing: Space.s) {
        Label(title, systemImage: "exclamationmark.triangle.fill")
          .font(Typo.headline)
          .foregroundColor(Palette.danger)
        Text(detail)
          .font(Typo.body)
        if showSettings {
          Button("Open Settings", action: openAppSettings)
            .buttonStyle(SecondaryButtonStyle())
        }
      }
    }
  }

  private func openAppSettings() {
    if let url = URL(string: UIApplication.openSettingsURLString) {
      UIApplication.shared.open(url)
    }
  }

  // MARK: Gesture status

  /// Gesture data is only shown while connected, so a stale gesture never looks live.
  private var liveState: GloveState? {
    isReady ? model.glove : nil
  }

  private var currentGesture: GestureCandidate {
    liveState?.gesture ?? GestureCandidate.none
  }

  private var holdProgress: Double {
    liveState?.holdFraction ?? 0
  }

  private var statusCard: some View {
    Card {
      VStack(spacing: Space.m) {
        holdRing
        Text(statusTitle)
          .font(Typo.title)
          .multilineTextAlignment(.center)
        statusHint
      }
      .frame(maxWidth: .infinity)
    }
  }

  private var holdRing: some View {
    HoldRing(progress: holdProgress, tint: ringTint, marker: currentGesture == .both ? 0.375 : nil)
      .overlay(
        Image(systemName: gestureSymbol(currentGesture))
          .font(.system(size: 40))
          .foregroundColor(currentGesture == GestureCandidate.none ? Color.secondary : ringTint)
      )
      .accessibilityElement(children: .ignore)
      .accessibilityLabel("Gesture hold progress")
      .accessibilityValue("\(Int((holdProgress * 100).rounded())) percent")
  }

  private var ringTint: Color {
    let towardEmergency = currentGesture == .both && holdProgress >= 0.375
    return (towardEmergency || currentGesture == .emergency) ? Palette.danger : Palette.brand
  }

  private var statusTitle: String {
    if !isReady { return "Waiting for glove" }
    if liveState == nil { return "Waiting for data" }
    return gestureName(currentGesture)
  }

  @ViewBuilder private var statusHint: some View {
    if let state = liveState {
      if !state.isCalibrated {
        hint("Not calibrated — tap Calibrate", color: Palette.warning)
      }
      if state.gesture == .both {
        hint("Both fingers: release for Pain, keep holding for Emergency", color: Palette.danger)
      }
    } else if !isReady {
      hint("Keep the glove powered and close to this phone.", color: Color.secondary)
    }
  }

  private func hint(_ text: String, color: Color) -> some View {
    Text(text)
      .font(Font.subheadline.weight(.medium))
      .foregroundColor(color)
      .multilineTextAlignment(.center)
  }

  // MARK: Fingers

  private var fingersCard: some View {
    Card {
      VStack(alignment: .leading, spacing: Space.l) {
        SectionHeader(title: "Fingers")
        fingerContent
      }
    }
  }

  @ViewBuilder private var fingerContent: some View {
    if let state = model.glove {
      VStack(alignment: .leading, spacing: Space.l) {
        FingerBar(name: "Thumb", score: state.thumbScore, bent: state.thumbBent,
                  weak: state.thumbWeak, noSignal: state.thumbOhms == nil, ohms: state.thumbOhms)
        FingerBar(name: "Index", score: state.indexScore, bent: state.indexBent,
                  weak: state.indexWeak, noSignal: state.indexOhms == nil, ohms: state.indexOhms)
      }
      .opacity(isReady ? 1.0 : 0.45)
      if !isReady {
        Text("Last known values — not live")
          .font(Typo.caption)
          .foregroundColor(.secondary)
      }
    } else {
      Text("Sensor readings appear here once the glove connects.")
        .font(Typo.body)
        .foregroundColor(.secondary)
    }
  }

  // MARK: Last message

  private var lastMessageCard: some View {
    Card {
      VStack(alignment: .leading, spacing: Space.m) {
        SectionHeader(title: "Last message")
        if let entry = model.lastMessage {
          lastMessageRow(entry)
        } else {
          Text("No messages yet")
            .font(Typo.body)
            .foregroundColor(.secondary)
        }
      }
    }
  }

  private func lastMessageRow(_ entry: LogEntry) -> some View {
    HStack(alignment: .top, spacing: Space.m) {
      Image(systemName: eventSymbol(for: entry))
        .font(.title2)
        .foregroundColor(eventTint(for: entry))
        .accessibilityHidden(true)
      VStack(alignment: .leading, spacing: Space.xs) {
        Text(entry.text)
          .font(Typo.title)
        (Text(entry.date, style: .relative) + Text(" ago"))
          .font(Typo.caption)
          .foregroundColor(.secondary)
      }
    }
    .accessibilityElement(children: .combine)
  }

  // MARK: Actions

  private var actions: some View {
    VStack(spacing: Space.m) {
      Button {
        calibration = .full
      } label: {
        Label("Calibrate", systemImage: "slider.horizontal.3")
      }
      .buttonStyle(PrimaryButtonStyle())
      .disabled(model.linkState != .ready)

      Button {
        calibration = .reZero
      } label: {
        Label("Re-zero", systemImage: "arrow.counterclockwise")
      }
      .buttonStyle(SecondaryButtonStyle())
      .disabled(model.linkState != .ready)
    }
  }
}
