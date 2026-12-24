import SwiftUI
import UIKit
import UserNotifications

struct DashboardView: View {
  @EnvironmentObject var model: AppModel
  @Binding var calibration: CalibrationMode?
  @Environment(\.colorScheme) private var colorScheme
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @State private var notificationProblem: NotificationProblem?

  private enum NotificationProblem {
    case denied, silent
  }

  init(calibration: Binding<CalibrationMode?>) {
    _calibration = calibration
  }

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: Space.m) {
        linkPill
        bluetoothBanner
        notificationBanner
        statusCard
        lastMessageCard
        fingersCard
        actions
      }
      .padding(.horizontal, Space.l)
      .padding(.vertical, Space.m)
    }
    .background(Palette.background.ignoresSafeArea())
    .navigationTitle("Glove")
    .onAppear(perform: refreshNotificationSettings)
    .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
      refreshNotificationSettings()
    }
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

  @ViewBuilder private var notificationBanner: some View {
    if notificationProblem == .denied {
      banner(title: "Notifications are off",
             detail: "You will not be alerted to messages or emergencies while the app is closed or the phone is locked.",
             showSettings: true)
    } else if notificationProblem == .silent {
      banner(title: "Notification sound is off",
             detail: "Alerts will arrive silently. Turn sounds on for SensorGlove.",
             showSettings: true)
    }
  }

  private func refreshNotificationSettings() {
    UNUserNotificationCenter.current().getNotificationSettings { settings in
      let denied = settings.authorizationStatus == .denied
      let silent = settings.soundSetting == .disabled
      DispatchQueue.main.async {
        notificationProblem = denied ? .denied : (silent ? .silent : nil)
      }
    }
  }

  private func banner(title: String, detail: String, showSettings: Bool) -> some View {
    Card {
      VStack(alignment: .leading, spacing: Space.s) {
        Label {
          Text(title)
        } icon: {
          Image(systemName: "exclamationmark.triangle.fill")
            .foregroundColor(Palette.warning)
        }
        .font(Typo.headline)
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

  /// Holding both fingers past the Pain mark heads towards an emergency.
  private var isEscalating: Bool {
    currentGesture == .emergency || (currentGesture == .both && holdProgress >= 0.375)
  }

  /// The hero: a gradient card while connected, a plain card otherwise.
  private var statusCard: some View {
    Group {
      if isReady {
        statusContent
          .padding(Space.l)
          .background(heroBackground)
      } else {
        Card { statusContent }
      }
    }
    .animation(.easeInOut(duration: 0.25), value: isEscalating)
  }

  private var heroBackground: some View {
    let shape = RoundedRectangle(cornerRadius: Space.cardRadius, style: .continuous)
    return ZStack {
      shape.fill(gradient(Palette.brandFill, Palette.heroEnd))
      shape.fill(gradient(Palette.alertStart, Palette.emergency))
        .opacity(isEscalating ? 1 : 0)
    }
    .shadow(color: heroShadow, radius: 12, x: 0, y: 6)
  }

  private var heroShadow: Color {
    guard colorScheme == .light else { return Color.clear }
    return (isEscalating ? Palette.alertStart : Palette.brandFill).opacity(0.25)
  }

  private func gradient(_ start: Color, _ end: Color) -> LinearGradient {
    LinearGradient(colors: [start, end], startPoint: .topLeading, endPoint: .bottomTrailing)
  }

  /// Ring beside the text; stacked only at accessibility text sizes, where
  /// the column next to the ring would be too narrow.
  private var statusContent: some View {
    let layout = dynamicTypeSize.isAccessibilitySize
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: Space.m))
      : AnyLayout(HStackLayout(spacing: Space.m))
    return layout {
      holdRing
      VStack(alignment: .leading, spacing: Space.s) {
        statusTitleText
        statusHint
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
  }

  /// A single word shrinks rather than breaking mid-word; phrases may wrap.
  private var statusTitleText: some View {
    Text(statusTitle)
      .font(Typo.display)
      .foregroundColor(isReady ? Color.white : Color.primary)
      .lineLimit(statusTitle.contains(" ") ? 2 : 1)
      .minimumScaleFactor(0.6)
      .fixedSize(horizontal: false, vertical: true)
  }

  private var holdRing: some View {
    HoldRing(progress: holdProgress,
             tint: isReady ? Color.white : Palette.brand,
             marker: currentGesture == .both ? 0.375 : nil,
             size: 104,
             lineWidth: 11,
             trackColor: isReady ? Color.white.opacity(0.25) : Palette.track,
             tickColor: .white)
      .overlay(
        Image(systemName: gestureSymbol(currentGesture))
          .font(.system(size: 38))
          .foregroundColor(isReady ? Color.white : Color.secondary)
      )
      .accessibilityElement(children: .ignore)
      .accessibilityLabel("Gesture hold progress")
      .accessibilityValue("\(Int((holdProgress * 100).rounded())) percent")
  }

  private var statusTitle: String {
    if !isReady { return "Waiting for glove" }
    if liveState == nil { return "Waiting for data" }
    return gestureName(currentGesture)
  }

  @ViewBuilder private var statusHint: some View {
    if let state = liveState {
      if !state.isCalibrated {
        heroHint("Not calibrated — tap Calibrate")
      }
      if state.gesture == .both {
        heroHint("Release: Pain. Keep holding: Emergency")
      }
    } else if !isReady {
      Text("Keep the glove powered and close to this phone.")
        .font(Font.subheadline)
        .foregroundColor(.secondary)
        .multilineTextAlignment(.leading)
        .fixedSize(horizontal: false, vertical: true)
    }
  }

  private func heroHint(_ text: String) -> some View {
    Text(text)
      .font(Font.subheadline.weight(.semibold))
      .foregroundColor(.white)
      .multilineTextAlignment(.leading)
      .fixedSize(horizontal: false, vertical: true)
      .padding(.horizontal, Space.m)
      .padding(.vertical, Space.s)
      .background(
        RoundedRectangle(cornerRadius: Space.buttonRadius, style: .continuous)
          .fill(Color.black.opacity(0.2))
      )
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
        TimelineView(.periodic(from: .now, by: 30)) { context in
          Text(relativeTime(entry.date, now: context.date))
            .font(Typo.caption)
            .foregroundColor(.secondary)
        }
      }
      Spacer(minLength: 0)
    }
    .accessibilityElement(children: .combine)
  }

  private static let relativeFormatter: RelativeDateTimeFormatter = {
    let formatter = RelativeDateTimeFormatter()
    formatter.locale = Locale(identifier: "en_US")
    formatter.unitsStyle = .short
    return formatter
  }()

  private func relativeTime(_ date: Date, now: Date) -> String {
    if now.timeIntervalSince(date) < 60 { return "Just now" }
    return Self.relativeFormatter.localizedString(for: date, relativeTo: now)
  }

  // MARK: Actions

  private var actions: some View {
    ViewThatFits(in: .horizontal) {
      HStack(spacing: Space.m) {
        calibrateButton
        reZeroButton
      }
      VStack(spacing: Space.m) {
        calibrateButton
        reZeroButton
      }
    }
  }

  private var calibrateButton: some View {
    Button {
      calibration = .full
    } label: {
      Label("Calibrate", systemImage: "slider.horizontal.3")
        .lineLimit(1)
    }
    .buttonStyle(PrimaryButtonStyle())
    .disabled(model.linkState != .ready)
  }

  private var reZeroButton: some View {
    Button {
      calibration = .reZero
    } label: {
      Label("Re-zero", systemImage: "arrow.counterclockwise")
        .lineLimit(1)
    }
    .buttonStyle(SecondaryButtonStyle())
    .disabled(model.linkState != .ready)
  }
}
